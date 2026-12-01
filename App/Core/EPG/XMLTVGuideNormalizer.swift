// Adapted from native NextGen reference 42660213c7981c93ecef52dba120e9f42d560482.
import Foundation

/// One canonical graph must feed both matching and persistence. Literal IDs stay
/// distinct; a missing programme reference may use only a unique case-only alias.
public enum XMLTVGuideNormalizer {
    public static func normalize(_ input: XMLTVParseResult) -> XMLTVParseResult {
        var warnings = input.warnings
        func warn(_ reason: XMLTVParseWarningReason, _ id: String) {
            if warnings.count < 256 {
                warnings.append(.init(line: 0, reason: reason, context: String(id.prefix(128))))
            }
        }

        // Merge aliases of duplicate literal IDs before the matcher sees them,
        // instead of letting a later SQLite upsert discard matching evidence.
        var channels: [XMLTVChannel] = []
        var indexByID: [String: Int] = [:]
        var namesByID: [String: Set<String>] = [:]
        for channel in input.channels {
            if let index = indexByID[channel.id] {
                warn(.duplicateChannelID, channel.id)
                for name in channel.displayNames where namesByID[channel.id, default: []].insert(name).inserted {
                    channels[index].displayNames.append(name)
                }
            } else {
                indexByID[channel.id] = channels.count
                var seen = Set<String>()
                channels.append(.init(id: channel.id, displayNames: channel.displayNames.filter { seen.insert($0).inserted }))
                namesByID[channel.id] = seen
            }
        }
        let idsByFoldedID = Dictionary(grouping: channels.map(\.id), by: { $0.lowercased() })

        // A literal reference always wins, including case-distinct channel IDs.
        // Never assign an orphan to one of several case-folded candidates.
        var programmes: [XMLTVProgramme] = []
        programmes.reserveCapacity(input.programmes.count)
        var programmeIndex: [String: Int] = [:]
        var conflictingIndices = Set<Int>()
        for original in input.programmes {
            guard original.endsAt > original.startsAt else {
                warn(.invalidProgrammeInterval, original.channelID)
                continue
            }
            var programme = original
            if indexByID[programme.channelID] == nil {
                let candidates = idsByFoldedID[programme.channelID.lowercased()] ?? []
                guard candidates.count == 1 else {
                    warn(candidates.isEmpty ? .unknownProgrammeChannelID : .ambiguousProgrammeChannelID, programme.channelID)
                    continue
                }
                warn(.normalizedProgrammeChannelID, programme.channelID)
                programme.channelID = candidates[0]
                programme.id = "\(programme.channelID):\(programme.rawStart):\(programme.rawStop)"
            }
            if let index = programmeIndex[programme.id] {
                if programmes[index] != programme {
                    warn(.conflictingProgrammeIdentity, programme.channelID)
                    conflictingIndices.insert(index)
                }
            } else {
                programmeIndex[programme.id] = programmes.count
                programmes.append(programme)
            }
        }
        if !conflictingIndices.isEmpty {
            programmes = programmes.enumerated().compactMap { conflictingIndices.contains($0.offset) ? nil : $0.element }
        }
        return XMLTVParseResult(channels: channels, programmes: programmes, warnings: warnings)
    }
}
