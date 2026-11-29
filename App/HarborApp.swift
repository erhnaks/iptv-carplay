import SwiftUI

@main
struct HarborApp: App {
    @StateObject private var model = AppModel.shared
    var body: some Scene {
        WindowGroup {
            LibraryView(model: model)
                .tint(.teal)
                .task { model.start() }
        }
    }
}
