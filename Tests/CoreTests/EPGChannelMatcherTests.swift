// Adapted from native NextGen reference 42660213c7981c93ecef52dba120e9f42d560482.
import Foundation
import Testing
@testable import HarborCore

@Test func matchesExactTvgIDBeforeNames() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        tvgID: "bbc.one",
        tvgName: "Wrong Name",
        title: "Wrong Title"
    )
    let channels = [
        EPGChannel(id: "other", displayNames: ["Wrong Name"]),
        EPGChannel(id: "bbc.one", displayNames: ["BBC One"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "bbc.one")
    #expect(match.strategy == .exactID)
    #expect(match.confidence == 1.0)
}

@Test func matchesExactDisplayNameWhenIDMissing() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        tvgName: "BBC One",
        title: "BBC 1"
    )
    let channels = [
        EPGChannel(id: "bbc-one", displayNames: ["BBC One"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "bbc-one")
    #expect(match.strategy == .exactName)
}

@Test func matchesNormalizedNameWithQualityTokenRemoved() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "BBC One FHD"
    )
    let channels = [
        EPGChannel(id: "bbc-one", displayNames: ["BBC One HD"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "bbc-one")
    #expect(match.strategy == .normalizedName)
}

@Test func matchesNormalizedIDWithDifferentSeparators() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        tvgID: "BBC.One.UK"
    )
    let channels = [
        EPGChannel(id: "bbc_one_uk", displayNames: ["BBC One"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "bbc_one_uk")
    #expect(match.strategy == .normalizedID)
    #expect(match.confidence == 0.99)
}

@Test func matchesProviderNameWithCountryPrefixAndQualitySuffix() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "UK | BBC One FHD"
    )
    let channels = [
        EPGChannel(id: "bbc-one", displayNames: ["BBC One HD"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "bbc-one")
    #expect(match.strategy == .normalizedName)
}

@Test func matchesChannelIDWhenDisplayNamesAreMissing() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "BBC One"
    )
    let channels = [
        EPGChannel(id: "bbc.one.uk")
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "bbc.one.uk")
    #expect(match.strategy == .normalizedName)
}

@Test func normalizedMatchFoldsDiacriticsAndTurkishCharacters() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "TR | İstanbul TV HD"
    )
    let channels = [
        EPGChannel(id: "istanbul-tv", displayNames: ["Istanbul"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "istanbul-tv")
    #expect(match.strategy == .normalizedName)
}

@Test func countryStrippedNameMatchStaysAmbiguousWhenMultipleChannelsFit() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "BBC One"
    )
    let channels = [
        EPGChannel(id: "bbc.one.uk"),
        EPGChannel(id: "bbc.one.us")
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .ambiguous(matches) = result else {
        Issue.record("Expected ambiguous, got \(result)")
        return
    }

    #expect(matches.map(\.channel.id) == ["bbc.one.uk", "bbc.one.us"])
    #expect(matches.allSatisfy { $0.strategy == .normalizedName })
}

@Test func fuzzyMatchesOnlyAboveThreshold() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "Discovery Channl"
    )
    let channels = [
        EPGChannel(id: "discovery-channel", displayNames: ["Discovery Channel"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .matched(match) = result else {
        Issue.record("Expected match, got \(result)")
        return
    }

    #expect(match.channel.id == "discovery-channel")
    #expect(match.strategy == .fuzzyName)
    #expect(match.confidence >= 0.88)
}

@Test func bulkImportPolicySkipsFuzzyMatching() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "Discovery Channl"
    )
    let channels = [
        EPGChannel(id: "discovery-channel", displayNames: ["Discovery Channel"])
    ]

    let result = EPGChannelMatcher.match(
        candidate: candidate,
        channels: channels,
        policy: .bulkImport
    )

    #expect(result == .unmatched(.belowFuzzyThreshold(bestScore: nil)))
}

@Test func weakFuzzyMatchReturnsUnmatched() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "BBC One"
    )
    let channels = [
        EPGChannel(id: "sky-sports", displayNames: ["Sky Sports"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case .unmatched = result else {
        Issue.record("Expected unmatched, got \(result)")
        return
    }
}

@Test func ambiguousExactNameReturnsAmbiguous() {
    let candidate = EPGPlaylistChannelCandidate(
        itemIndex: 0,
        title: "News"
    )
    let channels = [
        EPGChannel(id: "news-a", displayNames: ["News"]),
        EPGChannel(id: "news-b", displayNames: ["News"])
    ]

    let result = EPGChannelMatcher.match(candidate: candidate, channels: channels)

    guard case let .ambiguous(matches) = result else {
        Issue.record("Expected ambiguous, got \(result)")
        return
    }

    #expect(matches.map(\.channel.id) == ["news-a", "news-b"])
}

@Test func emptyCandidateReturnsUnmatched() {
    let result = EPGChannelMatcher.match(
        candidate: EPGPlaylistChannelCandidate(itemIndex: 0),
        channels: [EPGChannel(id: "bbc-one", displayNames: ["BBC One"])]
    )

    #expect(result == .unmatched(.emptyCandidate))
}

@Test func literalChannelIDsKeepCaseBeforeNormalizedLookup() {
    let channels = [EPGChannel(id: "SHOW TV.tr", displayNames: ["Show TV"]),
                    EPGChannel(id: "Show TV.tr", displayNames: ["Show Turk"])]
    for channel in channels {
        let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, tvgID: channel.id),
                                             channels: channels, policy: .bulkImport)
        guard case let .matched(match) = result else { Issue.record("Literal ID became ambiguous"); continue }
        #expect(match.channel.id == channel.id)
        #expect(match.strategy == .exactID)
    }
    guard case .ambiguous = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, tvgID: "show tv.tr"),
        channels: channels, policy: .bulkImport) else { Issue.record("Nonliteral case collision must stay ambiguous"); return }
}

@Test(arguments: ["SYFY FHD", "FR | SYFY HD", "Syfy Channl"])
func nameFallbackRejectsConflictingExplicitRegion(title: String) {
    let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, tvgID: "syfy.fr", title: title),
        channels: [.init(id: "syfy.de", displayNames: [title, "SYFY"] )])
    guard case .unmatched = result else { Issue.record("Wrong-region fallback accepted: \(result)"); return }
}

@Test func regionalNameVariantIsDeterministicAndSpecificBeforeStrippedVariant() {
    let channels = [EPGChannel(id: "TV4.se", displayNames: ["SE: TV4 HD"]),
                    EPGChannel(id: "TV4.tr", displayNames: ["TV4"]),
                    EPGChannel(id: "TV4.pl", displayNames: ["TV4"])]
    for _ in 0..<30 {
        for order in [channels, Array(channels.reversed())] {
            let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, title: "SE: TV4 FHD"),
                                                 channels: order, policy: .bulkImport)
            guard case let .matched(match) = result else { Issue.record("Specific region lost to broad ambiguity"); continue }
            #expect(match.channel.id == "TV4.se")
        }
    }
}

@Test func literalIDRemainsAuthoritativeAndUnknownRegionsDoNotInventConflicts() {
    let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, tvgID: "literal.de", title: "FR: Wrong name"),
        channels: [.init(id: "literal.de", displayNames: ["Station"] )], policy: .bulkImport)
    guard case let .matched(match) = result else { Issue.record("Literal ID must stay authoritative"); return }
    #expect(match.strategy == .exactID)
    let unknown = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, tvgID: "station.unknown", title: "Station"),
        channels: [.init(id: "station.de", displayNames: ["Station"])], policy: .bulkImport)
    guard case .matched = unknown else { Issue.record("Unknown suffix is not a region veto"); return }
}

@Test func specificRegionalNamePrecedesAmbiguousRegionlessAliases() {
    let channels = [EPGChannel(id: "specific", displayNames: ["UK | Station HD"]),
                    EPGChannel(id: "generic-a", displayNames: ["Station"]),
                    EPGChannel(id: "generic-b", displayNames: ["Station"])]
    for _ in 0..<30 {
        let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, title: "UK | Station FHD"),
                                             channels: channels, policy: .bulkImport)
        guard case let .matched(match) = result else { Issue.record("Broad key won over specific key"); continue }
        #expect(match.channel.id == "specific")
    }
}

@Test func fuzzyFallbackAlsoRejectsContradictoryRegions() {
    let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, tvgID: "missing.fr", title: "Discovery Channl"),
        channels: [.init(id: "discovery.de", displayNames: ["Discovery Channel"])])
    guard case .unmatched = result else { Issue.record("Fuzzy fallback crossed explicit region"); return }
}

@Test func usaAndUSRegionEvidenceDoNotConflict() {
    let result = EPGChannelMatcher.match(candidate: .init(itemIndex: 0, title: "USA | Station HD"),
        channels: [.init(id: "station.us", displayNames: ["Station"])], policy: .bulkImport)
    guard case let .matched(match) = result else { Issue.record("USA and US are the same region"); return }
    #expect(match.channel.id == "station.us")
}
