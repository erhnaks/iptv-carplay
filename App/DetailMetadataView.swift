import SwiftUI

/// Shared Movie/Series metadata presentation. Short facts wrap naturally;
/// credits and technical descriptions retain complete provider text.
struct DetailMetadataView: View {
    let fields: [MediaMetadata.Field]
    let overview: String?
    @Environment(\.layoutDirection) private var direction
    private let summaryLabels: Set<String> = ["Release date", "Duration", "Genre", "Rating", "Country", "Language"]
    private let creditLabels: Set<String> = ["Cast", "Director"]
    private let technicalLabels: Set<String> = ["Video", "Audio"]

    var body: some View {
        let summary = fields.filter { summaryLabels.contains($0.label) }
        let credits = fields.filter { creditLabels.contains($0.label) }
        let technical = fields.filter { technicalLabels.contains($0.label) }
        let other = fields.filter { !summaryLabels.contains($0.label) && !creditLabels.contains($0.label) && !technicalLabels.contains($0.label) }
        VStack(alignment: .leading, spacing: 20) {
            if !summary.isEmpty {
                MetadataFlowLayout(direction: direction) {
                    ForEach(summary, id: \.label) { field in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: symbol(for: field.label)).foregroundStyle(.secondary).accessibilityHidden(true)
                            Text(verbatim: field.displayValue()).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text(LocalizedStringKey(field.label)))
                        .accessibilityValue(Text(verbatim: field.displayValue()))
                    }
                }
            }
            if let overview {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Overview").font(.headline).accessibilityAddTraits(.isHeader)
                    Text(verbatim: overview).textSelection(.enabled)
                }.accessibilityIdentifier("detailOverview")
            }
            if !credits.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Cast & crew").font(.headline).accessibilityAddTraits(.isHeader)
                    rows(credits)
                }
            }
            if !other.isEmpty { rows(other) }
            if !technical.isEmpty {
                DisclosureGroup {
                    rows(technical).padding(.top, 12)
                } label: {
                    Text("Technical details").frame(minHeight: 44, alignment: .leading)
                }.font(.subheadline)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ fields: [MediaMetadata.Field]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(fields.enumerated()), id: \.element.label) { index, field in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 5) {
                    Text(LocalizedStringKey(field.label)).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: field.displayValue()).font(.body)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }.accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(HarborStyle.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func symbol(for label: String) -> String {
        switch label {
        case "Release date": "calendar"
        case "Duration": "clock"
        case "Genre": "theatermasks"
        case "Rating": "star"
        case "Country": "globe"
        default: "character.bubble"
        }
    }
}

/// Six ordinary metadata facts need content-sized wrapping, including RTL and
/// large text. Every child can also wrap internally within a narrow window.
private struct MetadataFlowLayout: Layout {
    let direction: LayoutDirection
    private let spacing: CGFloat = 8
    private struct Item { let index: Int; let origin: CGPoint; let size: CGSize }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(width: bounds.width, subviews: subviews)
        for item in layout.items {
            let x = direction == .rightToLeft ? bounds.maxX - item.origin.x - item.size.width : bounds.minX + item.origin.x
            subviews[item.index].place(at: CGPoint(x: x, y: bounds.minY + item.origin.y), anchor: .topLeading,
                proposal: ProposedViewSize(item.size))
        }
    }

    private func arrange(width: CGFloat?, subviews: Subviews) -> (size: CGSize, items: [Item]) {
        let available = width.flatMap { $0.isFinite ? max(0, $0) : nil }
            ?? subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width + spacing }
        guard available > 0 else { return (.zero, []) }
        var items: [Item] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, contentWidth: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            let measured = view.sizeThatFits(ProposedViewSize(width: available, height: nil))
            let size = CGSize(width: min(measured.width, available), height: measured.height)
            if x > 0 && x + size.width > available {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            items.append(Item(index: index, origin: CGPoint(x: x, y: y), size: size))
            contentWidth = max(contentWidth, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width == nil ? contentWidth : available, height: y + rowHeight), items)
    }
}
