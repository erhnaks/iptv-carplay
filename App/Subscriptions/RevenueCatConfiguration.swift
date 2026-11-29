import Foundation

enum RevenueCatConfiguration {
    static let entitlementID = "pro"
    static let offeringID = "default"
    // Public, app-scoped SDK keys. Never put a RevenueCat secret API key here.
    static let appleAPIKey = "appl_OJOMznCsPeCLkFhTGNpuDmYwSQQ"

    static var apiKey: String {
        // SwiftPM compiles the SDK as Release for the custom CarPlay configuration.
        // Its production guard rejects Test Store keys even though this app defines DEBUG.
        #if DEBUG && !HARBOR_CARPLAY
        if ProcessInfo.processInfo.environment["HARBOR_REVENUECAT_STORE"] != "appstore" {
            return "test_DfNfOpbfibusHagcPeHvkungBPP"
        }
        #endif
        return appleAPIKey
    }

    static var usesTestStore: Bool { apiKey.hasPrefix("test_") }

    static var uiTestState: String? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["HARBOR_SUBSCRIPTIONS_TEST_STATE"]
        #else
        return nil
        #endif
    }
}

func subscriptionText(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "Subscriptions")
}
