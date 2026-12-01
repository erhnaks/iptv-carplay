import SwiftUI

struct LicensesView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(verbatim: read("ThirdPartyNotices"))
                    Text(verbatim: read("VLCKit-LICENSE"))
                    Text(verbatim: read("RevenueCat-LICENSE"))
                }.font(.caption).textSelection(.enabled).padding()
            }
            .navigationTitle("Open-source licenses")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
    private func read(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}
