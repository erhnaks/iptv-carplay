// Adapted from native NextGen reference 42660213c7981c93ecef52dba120e9f42d560482.
import Foundation
import Testing
@testable import HarborCore

@Test func parsesChannelsAndProgrammes() throws {
    let result = XMLTVParser.parse(
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <channel id="bbc.one">
            <display-name>BBC One</display-name>
            <display-name>BBC 1</display-name>
          </channel>
          <programme channel="bbc.one" start="20260703120000 +0000" stop="20260703130000 +0000">
            <title>News</title>
            <desc>Daily news</desc>
          </programme>
        </tv>
        """
    )

    #expect(result.warnings.isEmpty)
    #expect(result.channels == [
        XMLTVChannel(id: "bbc.one", displayNames: ["BBC One", "BBC 1"])
    ])

    let programme = try #require(result.programmes.first)
    let expectedStart = try #require(date("2026-07-03T12:00:00Z"))
    let expectedEnd = try #require(date("2026-07-03T13:00:00Z"))
    #expect(programme.id == "bbc.one:20260703120000 +0000:20260703130000 +0000")
    #expect(programme.channelID == "bbc.one")
    #expect(programme.title == "News")
    #expect(programme.description == "Daily news")
    #expect(programme.startsAt == expectedStart)
    #expect(programme.endsAt == expectedEnd)
}

@Test func parsesProgrammeTimezones() throws {
    let result = XMLTVParser.parse(
        """
        <tv>
          <programme channel="bbc.one" start="20260703120000 +0200" stop="20260703130000 +0200">
            <title>News</title>
          </programme>
        </tv>
        """
    )

    let programme = try #require(result.programmes.first)
    let expectedStart = try #require(date("2026-07-03T10:00:00Z"))
    let expectedEnd = try #require(date("2026-07-03T11:00:00Z"))
    #expect(programme.startsAt == expectedStart)
    #expect(programme.endsAt == expectedEnd)
}

@Test func parsesProgrammeWithoutTimezoneAsUTC() throws {
    let result = XMLTVParser.parse(
        """
        <tv>
          <programme channel="bbc.one" start="20260703120000" stop="20260703130000">
            <title>News</title>
          </programme>
        </tv>
        """
    )

    let programme = try #require(result.programmes.first)
    let expectedStart = try #require(date("2026-07-03T12:00:00Z"))
    let expectedEnd = try #require(date("2026-07-03T13:00:00Z"))
    #expect(programme.startsAt == expectedStart)
    #expect(programme.endsAt == expectedEnd)
}

@Test func skipsChannelWithoutIDAndRecordsWarning() {
    let result = XMLTVParser.parse(
        """
        <tv>
          <channel>
            <display-name>Broken</display-name>
          </channel>
        </tv>
        """
    )

    #expect(result.channels.isEmpty)
    #expect(result.warnings.map(\.reason) == [.missingChannelID])
}

@Test func skipsProgrammeWithoutChannelAndRecordsWarning() {
    let result = XMLTVParser.parse(
        """
        <tv>
          <programme start="20260703120000 +0000" stop="20260703130000 +0000">
            <title>News</title>
          </programme>
        </tv>
        """
    )

    #expect(result.programmes.isEmpty)
    #expect(result.warnings.map(\.reason) == [.missingProgrammeChannelID])
}

@Test func skipsProgrammeWithInvalidStartAndRecordsWarning() {
    let result = XMLTVParser.parse(
        """
        <tv>
          <programme channel="bbc.one" start="bad" stop="20260703130000 +0000">
            <title>News</title>
          </programme>
        </tv>
        """
    )

    #expect(result.programmes.isEmpty)
    #expect(result.warnings.map(\.reason) == [.invalidProgrammeStart])
    #expect(result.warnings.first?.context == "bbc.one")
}

@Test func skipsProgrammeWithMissingStopAndRecordsWarning() {
    let result = XMLTVParser.parse(
        """
        <tv>
          <programme channel="bbc.one" start="20260703120000 +0000">
            <title>News</title>
          </programme>
        </tv>
        """
    )

    #expect(result.programmes.isEmpty)
    #expect(result.warnings.map(\.reason) == [.missingProgrammeStop])
}

@Test func skipsNonpositiveProgrammeIntervalsWithBoundedWarnings() {
    let row = "<programme channel=\"station\" start=\"20260703120000 +0000\" stop=\"20260703120000 +0000\"/>"
    let result = XMLTVParser.parse("<tv>" + String(repeating: row, count: 1_000) + "</tv>")
    #expect(result.programmes.isEmpty)
    #expect(!result.warnings.isEmpty)
    #expect(result.warnings.count <= 256)
    let reversed = XMLTVParser.parse("<tv><programme channel=\"station\" start=\"20260703130000 +0000\" stop=\"20260703120000 +0000\"/></tv>")
    #expect(reversed.programmes.isEmpty)
}

@Test func malformedXMLReturnsParserWarning() {
    let result = XMLTVParser.parse(
        """
        <tv>
          <channel id="bbc.one">
        </tv>
        """
    )

    #expect(result.warnings.map(\.reason).contains(.parserError))
}

@Test func parsesLargeXMLTVSampleInInputOrder() {
    var xml = "<tv>\n"
    for index in 0..<500 {
        xml += "<channel id=\"channel-\(index)\"><display-name>Channel \(index)</display-name></channel>\n"
        xml += "<programme channel=\"channel-\(index)\" start=\"20260703120000 +0000\" stop=\"20260703130000 +0000\"><title>Programme \(index)</title></programme>\n"
    }
    xml += "</tv>"

    let result = XMLTVParser.parse(xml)

    #expect(result.channels.count == 500)
    #expect(result.programmes.count == 500)
    #expect(result.channels.first?.id == "channel-0")
    #expect(result.channels.last?.id == "channel-499")
    #expect(result.programmes.first?.title == "Programme 0")
    #expect(result.programmes.last?.title == "Programme 499")
    #expect(result.warnings.isEmpty)
}

@Test func fileParserMatchesDataParser() throws {
    let xml = """
    <tv>
      <channel id="bbc.one"><display-name>BBC One</display-name></channel>
      <programme channel="bbc.one" start="20260703120000 +0000" stop="20260703130000 +0000">
        <title>News</title><desc>Daily news</desc>
      </programme>
    </tv>
    """

    let fileResult = try withTemporaryXMLTVFile(Data(xml.utf8)) { url in
        XMLTVParser.parse(contentsOf: url)
    }

    #expect(fileResult == XMLTVParser.parse(Data(xml.utf8)))
}

@Test func fileParserBoundsOversizedCapturedElementText() throws {
    let oversizedDescription = String(repeating: "x", count: (256 * 1_024) + 1)
    let xml = """
    <tv>
      <programme channel="bbc.one" start="20260703120000 +0000" stop="20260703130000 +0000">
        <title>News</title><desc>\(oversizedDescription)</desc>
      </programme>
    </tv>
    """

    let result = try withTemporaryXMLTVFile(Data(xml.utf8)) { url in
        XMLTVParser.parse(contentsOf: url)
    }

    #expect(result.programmes.count == 1)
    #expect(result.programmes.first?.title == "News")
    #expect(result.programmes.first?.description == nil)
    #expect(result.warnings.contains { warning in
        warning.reason == .elementTextTooLarge && warning.context == "desc"
    })
}

private func date(_ iso8601: String) -> Date? {
    ISO8601DateFormatter().date(from: iso8601)
}

private func withTemporaryXMLTVFile<Result>(
    _ data: Data,
    operation: (URL) throws -> Result
) throws -> Result {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("nextgen-xmltv-\(UUID().uuidString)")
    try data.write(to: url, options: .atomic)
    defer {
        try? FileManager.default.removeItem(at: url)
    }
    return try operation(url)
}
