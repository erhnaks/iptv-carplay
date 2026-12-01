import Foundation

/// An in-memory snapshot from RevenueCat, never a locally persisted unlock flag.
struct PlaybackAccess: Equatable {
    var isEntitled = false
    var expirationDate: Date?

    func allowsPlayback(at date: Date = Date()) -> Bool {
        isEntitled && (expirationDate.map { $0 > date } ?? true)
    }
}
