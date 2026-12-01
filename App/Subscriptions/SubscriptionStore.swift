import Combine
import Foundation
import RevenueCat

@MainActor
final class SubscriptionStore: ObservableObject {
    static let shared = SubscriptionStore()

    @Published private(set) var hasPro = false
    @Published private(set) var offering: Offering?
    @Published private(set) var loading = false
    @Published private(set) var restoring = false
    @Published var paywallRequested = false
    @Published var notice: String?
    private var access = PlaybackAccess()
    private var expirationTask: Task<Void, Never>?
    private var preparationTask: Task<Void, Never>?

    var canPlay: Bool { access.allowsPlayback() }

    private init() {
        // Deterministic UI tests never contact billing or grant real entitlements.
        if let state = RevenueCatConfiguration.uiTestState {
            access = PlaybackAccess(isEntitled: state == "active")
            hasPro = canPlay
            return
        }
        Purchases.logLevel = .warn
        // Keep development identities/receipts separate when switching to Apple billing.
        let domain = RevenueCatConfiguration.usesTestStore ? "com.erhan.harboriptv.revenuecat.test" : "com.erhan.harboriptv.revenuecat.apple"
        let defaults = UserDefaults(suiteName: domain) ?? .standard
        Purchases.configure(with: Configuration.Builder(withAPIKey: RevenueCatConfiguration.apiKey)
            .with(userDefaults: defaults).build())
        Task { [weak self] in
            for await info in Purchases.shared.customerInfoStream {
                self?.apply(info)
            }
        }
    }

    /// Idempotent and shared by onboarding, Settings and the playback paywall.
    func prepare() async {
        if let task = preparationTask { await task.value; return }
        let task = Task { [weak self] in
            guard let self else { return }
            loading = true
            defer { loading = false }
            guard RevenueCatConfiguration.uiTestState == nil else { return }
            await refreshAccess()
            do {
                let offerings = try await Purchases.shared.offerings()
                let selected = offerings.current ?? offerings.all[RevenueCatConfiguration.offeringID]
                // Do not present an unrelated/default SDK template if dashboard setup is missing.
                offering = selected?.hasPaywall == true && selected?.availablePackages.isEmpty == false ? selected : nil
            } catch {
                // Keep an already fetched offering when temporarily offline; never invent prices.
            }
        }
        preparationTask = task
        await task.value
        preparationTask = nil
    }

    func refreshAccess() async {
        guard RevenueCatConfiguration.uiTestState == nil else { return }
        do {
            apply(try await Purchases.shared.customerInfo(fetchPolicy: .fetchCurrent))
        } catch {
            // Existing paid access survives an outage only until its known expiry.
            hasPro = canPlay
        }
    }

    func apply(_ info: CustomerInfo) {
        let entitlement = info.entitlements[RevenueCatConfiguration.entitlementID]
        let subscription = entitlement.flatMap { info.subscriptionsByProductIdentifier[$0.productIdentifier] }
        let expiry = [entitlement?.expirationDate, subscription?.gracePeriodExpiresDate].compactMap { $0 }.max()
        let acceptedStore = RevenueCatConfiguration.usesTestStore || entitlement?.store != .testStore
        access = PlaybackAccess(isEntitled: entitlement?.isActive == true && acceptedStore,
                                expirationDate: expiry)
        hasPro = canPlay
        expirationTask?.cancel()
        if let expiry = access.expirationDate, expiry > Date(), hasPro {
            expirationTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) }
                catch { return }
                // Lock immediately at the cached expiry, then check for renewal/grace updates.
                self?.hasPro = self?.canPlay ?? false
                await self?.refreshAccess()
            }
        }
    }

    func restore() async {
        guard !restoring else { return }
        restoring = true
        defer { restoring = false }
        guard RevenueCatConfiguration.uiTestState == nil else {
            notice = subscriptionText("No active subscription found.")
            return
        }
        do {
            apply(try await Purchases.shared.restorePurchases())
            notice = subscriptionText(hasPro ? "Purchases restored." : "No active subscription found.")
        } catch {
            notice = subscriptionText("Couldn't restore purchases. Please try again.")
        }
    }

    func manage() async {
        guard !RevenueCatConfiguration.usesTestStore else {
            notice = subscriptionText("Test subscriptions use no real money.")
            return
        }
        do {
            try await Purchases.shared.showManageSubscriptions()
            await refreshAccess()
        } catch { notice = subscriptionText("Couldn't open subscriptions. Please try again.") }
    }
}
