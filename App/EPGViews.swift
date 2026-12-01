import SwiftUI

struct LiveEPGInfo: View {
    let channel: Channel
    let connection: PlaylistConnection?
    @ObservedObject var epg: EPGModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let current = epg.programmes[channel.id]?.current, let title = current.title {
                Text(verbatim: title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 4) {
                    Text(current.startsAt, style: .time)
                    Text(verbatim: "–")
                    Text(current.endsAt, style: .time)
                }.font(.caption2).foregroundStyle(.secondary)
            }
            if let next = epg.programmes[channel.id]?.next, let title = next.title {
                Text(String(format: String(localized: "Next: %@"), title))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .task(id: epg.revision) { epg.show(channel, connection: connection) }
        .onDisappear { epg.hide(channel) }
    }
}

struct EPGRefreshAction: View {
    @ObservedObject var epg: EPGModel
    var body: some View {
        Button("Refresh EPG", systemImage: "calendar.badge.clock") { epg.refresh() }
            .disabled(epg.refreshing || !epg.available)
            .accessibilityIdentifier("refreshEPG")
    }
}

struct EPGRefreshSection: View {
    @ObservedObject var epg: EPGModel
    var body: some View {
        Section {
            EPGRefreshAction(epg: epg)
            if epg.refreshing {
                HStack { ProgressView(); Text("Refreshing EPG…") }
            }
            if let savedAt = epg.savedAt {
                LabeledContent("Last EPG refresh") {
                    Text(savedAt, format: .dateTime.month().day().hour().minute())
                }.font(.footnote)
            }
            if epg.failed {
                Text(epg.savedAt == nil
                     ? "EPG couldn't be downloaded. Check your connection and provider access."
                     : "EPG couldn't be refreshed. Your saved guide is still available.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !epg.available {
                Text("No EPG source supplied by this playlist.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text("Programme guide") }
        footer: { Text("EPG refresh updates programme information. Playlist refresh updates channels and categories.") }
    }
}
