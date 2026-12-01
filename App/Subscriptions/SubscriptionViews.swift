import RevenueCatUI
import SwiftUI

struct SubscriptionPaywallScreen: View {
    @ObservedObject private var store = SubscriptionStore.shared
    let onClose: () -> Void
    @State private var prepared = false

    var body: some View {
        Group {
            if !prepared || store.loading {
                VStack(spacing: 20) {
                    ProgressView(subscriptionText("Loading plans…"))
                    closeButton
                }
            } else if let offering = store.offering {
                PaywallView(offering: offering, displayCloseButton: true)
                    .onPurchaseCompleted { info in
                        store.apply(info)
                        if store.canPlay { onClose() }
                    }
                    .onRestoreCompleted { info in
                        store.apply(info)
                        if store.canPlay { onClose() }
                        else { store.notice = subscriptionText("No active subscription found.") }
                    }
                    .onRequestedDismissal { onClose() }
            } else {
                ContentUnavailableView {
                    Label(subscriptionText("Plans unavailable"), systemImage: "wifi.exclamationmark")
                } description: {
                    Text(subscriptionText("Please check your connection and try again. Your playlist stays saved."))
                } actions: {
                    Button(subscriptionText("Try again")) { Task { await store.prepare() } }
                        .accessibilityIdentifier("retrySubscriptionPlans")
                    Button(subscriptionText("Restore purchases")) { Task { await store.restore() } }
                        .disabled(store.restoring).accessibilityIdentifier("restorePurchases")
                    closeButton
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HarborStyle.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.prepare()
            prepared = true
            if store.canPlay { onClose() }
        }
        .onChange(of: store.hasPro) { _, active in if active { onClose() } }
        .alert(subscriptionText("Subscription"), isPresented: Binding(
            get: { store.notice != nil },
            set: { if !$0 { Task { @MainActor in store.notice = nil } } }
        )) { Button("OK", role: .cancel) { store.notice = nil } }
        message: { Text(verbatim: store.notice ?? "") }
    }

    private var closeButton: some View {
        Button(subscriptionText("Continue browsing"), action: onClose)
            .accessibilityIdentifier("dismissSubscriptionPaywall")
    }
}

struct SubscriptionSection: View {
    @ObservedObject private var store = SubscriptionStore.shared
    var body: some View {
        Section {
            LabeledContent("Easy IPTV Player Xtream & M3U", value: subscriptionText(store.hasPro ? "Active" : "Not subscribed"))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Easy IPTV Player Xtream & M3U")
                .accessibilityValue(subscriptionText(store.hasPro ? "Active" : "Not subscribed"))
                .accessibilityIdentifier("subscriptionStatus")
            if !store.hasPro {
                Button(subscriptionText("View plans"), systemImage: "sparkles") { store.paywallRequested = true }
                    .accessibilityIdentifier("viewSubscriptionPlans")
            }
            Button(subscriptionText("Restore purchases"), systemImage: "arrow.clockwise") { Task { await store.restore() } }
                .disabled(store.restoring).accessibilityIdentifier("restorePurchases")
            Button(subscriptionText("Manage subscription"), systemImage: "person.crop.circle") { Task { await store.manage() } }
                .accessibilityIdentifier("manageSubscription")
            #if DEBUG
            if RevenueCatConfiguration.usesTestStore { Text(subscriptionText("Test subscriptions use no real money.")).font(.footnote) }
            #endif
        } header: { Text(subscriptionText("Subscription")) }
        footer: { Text(subscriptionText("Pro is required for playback. You can browse your library without a subscription.")) }
    }
}

struct SubscriptionPresentation: ViewModifier {
    @ObservedObject var model: AppModel
    @ObservedObject private var store = SubscriptionStore.shared
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $store.paywallRequested) {
                SubscriptionPaywallScreen { store.paywallRequested = false }
            }
            .task { await store.refreshAccess() }
            .onChange(of: model.needsPlaylistSetup) { old, needsSetup in
                if old && !needsSetup && model.importProgress.stage == .complete && !store.canPlay {
                    store.paywallRequested = true
                }
            }
            .alert(subscriptionText("Subscription"), isPresented: Binding(
                get: { store.notice != nil && !store.paywallRequested },
                set: { if !$0 { Task { @MainActor in store.notice = nil } } }
            )) { Button("OK", role: .cancel) { store.notice = nil } }
            message: { Text(verbatim: store.notice ?? "") }
            .onChange(of: phase) { _, phase in
                if phase == .active { Task { await store.refreshAccess() } }
            }
    }
}
