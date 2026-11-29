import XCTest
@testable import HarborCore

final class ProviderIntegrityTests: XCTestCase {
    private func connection() throws -> PlaylistConnection {
        try XtreamURLBuilder.connection(server: "https://example.com/base", username: "fixture", password: "fixture")
    }

    private func catalog(_ rows: [[String: Any]], categories: [[String: Any]] = [], kind: ContentKind = .live) throws -> PlaylistImport {
        try XtreamService.catalog(streams: rows, categories: categories, connection: connection(), kind: kind, output: nil)
    }

    private var series: Channel { Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "1") }

    private func episodes(_ json: String) throws -> PlaylistImport {
        try XtreamService.decodeEpisodeSnapshot(Data(json.utf8), series: series, connection: connection())
    }

    func testLargeNumericAndZeroPrefixedStringIDsRemainExact() throws {
        let payload = try ProviderPayload.rows(Data(#"[{"stream_id":9007199254740993},{"stream_id":18446744073709551615},{"stream_id":"0007"}]"#.utf8), names: [])
        let result = try catalog(payload.rows)
        XCTAssertEqual(result.channels.compactMap { $0.provider?.id }, ["9007199254740993", "18446744073709551615", "0007"])
        XCTAssertEqual(result.channels.compactMap { $0.url?.lastPathComponent }, ["9007199254740993", "18446744073709551615", "0007"])
        XCTAssertNil(ProviderFields.scalar(true))
        XCTAssertNil(ProviderFields.scalar(false))
        XCTAssertEqual(ProviderFields.scalar(false, allowBoolean: true), "false")
    }

    func testSuppliedURLQueryEncodingFragmentAndContainerRemainUntouched() throws {
        let source = "https://cdn.example.com/MixedCase.original?b=2&a=%2f&token=fixture+value#part"
        let result = try catalog([["stream_id": "7", "direct_source": source, "container_extension": "MKV"]], kind: .movie)
        XCTAssertEqual(result.channels[0].url?.absoluteString, source)
        XCTAssertEqual(result.channels[0].provider?.originalURL, source)
        XCTAssertEqual(result.channels[0].provider?.container, "MKV")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: XCTUnwrap(result.channels[0].provider?.metadata)) as? [String: String],
                       ["stream_id": "7", "direct_source": source, "container_extension": "MKV"])
    }

    func testConstructedEndpointPreservesDeclaredExtensionAndNeverAddsDefault() throws {
        for ext in ["MKV", "TS", "webm", "m3u8", "avi", "mpeg-ts"] {
            let row = try catalog([["stream_id": "7", "container_extension": ext]], kind: .movie).channels[0]
            XCTAssertEqual(row.url?.lastPathComponent, "7." + ext)
            XCTAssertEqual(row.provider?.container, ext)
        }
        XCTAssertEqual(try catalog([["stream_id": "7"]], kind: .movie).channels[0].url?.lastPathComponent, "7")
        let invalid = try catalog([["stream_id": "7", "container_extension": "video/mp4"]], kind: .movie).channels[0]
        XCTAssertNil(invalid.url)
        XCTAssertEqual(invalid.provider?.container, "video/mp4")
    }

    func testDeclaredOutputUsesProviderOrderAndPreservesOriginalSelection() throws {
        let c = try connection()
        let auth: [String: Any] = ["user_info": ["allowed_output_formats": ["M3U8", "TS"]]]
        XCTAssertEqual(XtreamService.liveOutput(connection: c, auth: auth), "M3U8")
        XCTAssertTrue(XtreamService.advertisesHLS(connection: c, auth: auth))
        let pasted = try XtreamURLBuilder.connection(server: "https://example.com/get.php?username=fixture&password=fixture&output=TS", username: "", password: "")
        XCTAssertEqual(pasted.xtream?.output, "TS")
        XCTAssertEqual(XtreamService.liveOutput(connection: pasted, auth: auth), "TS")
        let explicit = try XtreamURLBuilder.connection(server: "https://example.com/get.php?output=MPEG-TS", username: "fixture", password: "fixture")
        XCTAssertEqual(XtreamService.liveOutput(connection: explicit, auth: auth), "MPEG-TS")
        let result = try XtreamService.catalog(streams: [["stream_id": "7"]], categories: [], connection: c, kind: .live,
                                              output: "TS", carPlayHLS: true, declaredHLS: "M3U8")
        XCTAssertEqual(result.channels[0].url?.lastPathComponent, "7.TS")
        XCTAssertEqual(result.channels[0].carPlayURL?.lastPathComponent, "7.M3U8")
    }

    func testEveryDuplicateStreamRecordSurvivesInSourceOrder() throws {
        let result = try catalog([
            ["stream_id": "7", "name": "Zulu", "direct_source": "https://example.com/one"],
            ["stream_id": "7", "name": "Alpha", "direct_source": "https://example.com/two"],
            ["stream_id": "7", "name": "Zulu", "direct_source": "https://example.com/one"]
        ])
        XCTAssertEqual(result.channels.map(\.name), ["Zulu", "Alpha", "Zulu"])
        XCTAssertEqual(result.channels.map(\.id), [0, 1, 2])
        XCTAssertEqual(result.channels.compactMap { $0.provider?.id }, ["7", "7", "7"])
        XCTAssertEqual(result.channels.compactMap { $0.provider?.order }, [0, 1, 2])
        XCTAssertTrue(result.complete)
    }

    func testMissingIDOrNameDoesNotRemoveOtherwiseValidSource() throws {
        let result = try catalog([
            ["name": "Without ID", "direct_source": "https://example.com/one"],
            ["stream_id": "7", "direct_source": "https://example.com/two"],
            ["stream_id": "8", "name": "Malformed optional fields", "stream_icon": ["bad"], "rating": NSNull()]
        ])
        XCTAssertEqual(result.channels.count, 3)
        XCTAssertNil(result.channels[0].provider?.id)
        XCTAssertEqual(result.channels[0].url?.absoluteString, "https://example.com/one")
        XCTAssertEqual(result.channels[1].name, "")
        XCTAssertNil(result.channels[2].artworkURL)
    }

    func testExplicitUnsupportedOrInvalidSourceNeverGetsRewritten() throws {
        for source in ["file:///private/local", "javascript:alert(1)", "not an absolute URL"] {
            let row = try catalog([["stream_id": "7", "direct_source": source, "container_extension": "mp4"]]).channels[0]
            XCTAssertNil(row.url)
            XCTAssertEqual(row.provider?.originalURL, source)
        }
        for source in ["rtsp://example.com/source", "udp://239.0.0.1:1234", "srt://example.com:9000"] {
            XCTAssertEqual(try catalog([["direct_source": source]]).channels[0].url?.absoluteString, source)
        }
    }

    func testAbsentSourceFlagsAndMalformedOptionalFieldsKeepProtocolPlayback() throws {
        for flag: Any in [false, 0, NSNull(), [], ["invalid": true]] {
            let row = try catalog([["stream_id": "7", "direct_source": flag, "name": NSNull(), "stream_icon": []]]).channels[0]
            XCTAssertEqual(row.url?.lastPathComponent, "7")
            XCTAssertNil(row.provider?.originalURL)
            XCTAssertNotNil(row.provider?.metadata)
        }
    }

    func testAlternativeNamesTypesAndNestedMetadataAreRetained() throws {
        let row: [String: Any] = ["STREAM-ID": 77, "TITLE": "Exact title", "CATEGORY-IDS": [2, "001"],
                                "STREAM-URL": "https://example.com/source", "ContainerExtension": "WEBM",
                                "vendor_detail": ["cast": ["One", "Two"], "plot": "Story", "rating": 8.5, "optional": NSNull()]]
        let channel = try catalog([row]).channels[0]
        XCTAssertEqual(channel.provider?.id, "77")
        XCTAssertEqual(channel.categoryIDs, ["provider:2", "provider:001"])
        XCTAssertEqual(channel.provider?.categoryIDs, ["2", "001"])
        XCTAssertEqual(channel.provider?.container, "WEBM")
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(channel.provider?.metadata)) as? NSDictionary)
        XCTAssertEqual(metadata, row as NSDictionary)
    }

    func testMalformedObjectAliasesCannotHideValidAuthenticationOrOutput() throws {
        let auth: [String: Any] = ["user_info": NSNull(), "userInfo": ["auth": false]]
        XCTAssertThrowsError(try XtreamService.validateAuthentication(auth))
        XCTAssertThrowsError(try XtreamService.validateAuthentication(["user_info": [:], "userInfo": ["auth": false]]))
        XCTAssertThrowsError(try XtreamService.validateAuthentication(["user_info": ["auth": [], "AUTH": false]]))
        let nested = try ProviderPayload.object(Data(#"{"user_info":null,"data":{"userInfo":{"auth":false}}}"#.utf8)).row
        XCTAssertThrowsError(try XtreamService.validateAuthentication(nested))
        let formats: [String: Any] = ["user_info": [], "userInfo": ["allowed_output_formats": ["MKV"]]]
        XCTAssertEqual(XtreamService.liveOutput(connection: try connection(), auth: formats), "MKV")
    }

    func testEmptyCollectionAliasesDoNotHideMeaningfulAlternatives() throws {
        let rows = try XtreamService.streamRows(Data(#"{"streams":[],"data":[{"stream_id":"7"}]}"#.utf8), kind: .live)
        XCTAssertEqual(rows.rows.count, 1)
        let result = try episodes(#"{"episodes":[],"episodes_by_season":{"z":[{"id":9,"title":"Present"}]}}"#)
        XCTAssertEqual(result.channels.map(\.name), ["Present"])
    }

    func testEmptyAndDuplicateCategoriesKeepOrderNamesAndMembership() throws {
        let result = try catalog([["stream_id": "1", "category_id": "7"]], categories: [
            ["category_id": "z", "category_name": "Empty first"],
            ["category_id": "7", "category_name": "Zulu"],
            ["category_id": "7", "category_name": "Alpha"],
            ["category_name": "No category ID"]
        ])
        XCTAssertEqual(result.categories.map(\.name), ["Empty first", "Zulu", "Alpha", "No category ID"])
        XCTAssertEqual(result.categories.map(\.count), [0, 1, 1, 0])
        XCTAssertEqual(Set(result.categories.map(\.id)).count, 4)
        XCTAssertEqual(result.categories.compactMap { $0.provider?.order }, [0, 1, 2, 3])
        XCTAssertNil(result.categories[3].provider?.id)
        let section = try LibrarySection(channels: result.channels, categories: result.categories)
        XCTAssertEqual(try section.matching(categoryID: result.categories[1].id, query: "").map(\.id), [0])
        XCTAssertEqual(try section.matching(categoryID: result.categories[2].id, query: "").map(\.id), [0])
    }

    func testMultipleCategoryMembershipDoesNotDuplicateContent() throws {
        let result = try catalog([["stream_id": "1", "category_ids": ["b", "a", "b"]]], categories: [
            ["category_id": "a", "category_name": "First"], ["category_id": "b", "category_name": "Second"]
        ])
        XCTAssertEqual(result.channels.count, 1)
        XCTAssertEqual(result.categories.map(\.count), [1, 1])
        let section = try LibrarySection(channels: result.channels, categories: result.categories)
        XCTAssertEqual(try section.matching(categoryID: "provider:b", query: "").count, 1)
    }

    func testListEnvelopesMixedRowsAndSourcePositions() throws {
        for key in ["data", "results", "items", "Streams", "live_streams", "vod_streams", "series"] {
            let data = try JSONSerialization.data(withJSONObject: [key: [["stream_id": "9"], NSNull(), ["stream_id": "1"]]])
            let rows = try ProviderPayload.rows(data, names: ["streams", "live_streams", "vod_streams", "series"])
            XCTAssertEqual(rows.rows.count, 2)
            XCTAssertEqual(rows.orders, [0, 2])
            XCTAssertEqual(rows.warnings, 1)
            XCTAssertFalse(rows.complete)
        }
        for json in [#"{"error":"authentication failed"}"#, #"{"data":null}"#, "<html>failure</html>"] {
            XCTAssertThrowsError(try ProviderPayload.rows(Data(json.utf8), names: ["streams"]))
        }
    }

    func testIDKeyedMapsKeepEncounterOrderWithoutInventingIDsFromKeys() throws {
        let rows = try ProviderPayload.rows(Data(#"{"data":{"90":{"name":"Zulu","url":"https://example.com/one"},"2":{"name":"Alpha","url":"https://example.com/two"}}}"#.utf8), names: [])
        let result = try XtreamService.catalog(streams: rows.rows, categories: [], connection: connection(), kind: .live, output: nil, streamKeys: rows.sourceKeys)
        XCTAssertEqual(result.channels.map(\.name), ["Zulu", "Alpha"])
        XCTAssertTrue(result.channels.allSatisfy { $0.provider?.id == nil })
        XCTAssertEqual(result.channels.compactMap { $0.provider?.sourceKey }, ["90", "2"])
    }

    func testSingleRecordObjectAndItsNestedMetadataAreNotMistakenForAnEnvelope() throws {
        let rows = try XtreamService.streamRows(Data(#"{"stream_id":"7","name":"Only","data":{"vendor":"keep"}}"#.utf8), kind: .live)
        XCTAssertEqual(rows.rows.count, 1)
        XCTAssertEqual(ProviderFields.value(rows.rows[0], "stream_id"), "7")
        XCTAssertEqual((rows.rows[0]["data"] as? [String: String])?["vendor"], "keep")
    }

    func testEpisodeURLsDuplicatesAndNumbersStayProviderOwned() throws {
        let result = try episodes(#"{"episodes":[{"id":"7","title":"Third","episode_num":3,"direct_source":"https://example.com/original.AVI?x=%2f","container_extension":"MKV"},{"id":"7","title":"First","episode_num":1},{"title":"No ID","url":"rtsp://example.com/episode"},{"id":"8"}]}"#)
        XCTAssertEqual(result.channels.map(\.name), ["Third", "First", "No ID", ""])
        XCTAssertEqual(result.channels[0].url?.absoluteString, "https://example.com/original.AVI?x=%2f")
        XCTAssertEqual(result.channels[0].provider?.container, "MKV")
        XCTAssertEqual(result.channels[0].provider?.episode, "3")
        XCTAssertNil(result.channels[0].provider?.season)
        XCTAssertNil(result.channels[3].provider?.episode)
        XCTAssertNil(result.channels[3].provider?.season)
        XCTAssertEqual(result.channels[2].url?.scheme, "rtsp")
    }

    func testExplicitSeasonArrayOrderWinsWithoutSortingEpisodes() throws {
        let result = try episodes(#"{"seasons":[{"season_number":10},{"season_number":2}],"episodes":{"2":[{"id":3,"title":"Third","episode_num":3},{"id":1,"title":"First","episode_num":1}],"10":[{"id":9,"title":"Ten"}],"specials":[{"id":8,"title":"Special"}]}}"#)
        XCTAssertEqual(result.channels.map(\.name), ["Ten", "Third", "First", "Special"])
        XCTAssertEqual(result.channels.compactMap { $0.provider?.season }, ["10", "2", "2", "specials"])
    }

    func testMalformedSeasonAndEpisodeRowsDoNotDiscardValidEpisodes() throws {
        let result = try episodes(#"{"episodes":{"z":[{"id":9,"title":"Valid first"},null,{"id":8,"title":"Valid second","info":{"duration":[],"movie_image":42}}],"bad":{"malformed":true},"a":[{"id":1,"title":"Valid last"}]}}"#)
        XCTAssertEqual(result.channels.map(\.name), ["Valid first", "Valid second", "Valid last"])
        XCTAssertEqual(result.warningCount, 2)
        XCTAssertFalse(result.complete)
        XCTAssertNil(result.channels[1].artworkURL)
    }

    func testEpisodeMetadataAndThumbnailSurviveWithoutFabrication() throws {
        let result = try episodes(#"{"episodes":[{"id":"7","info":{"plot":"Story","duration":"01:00:00","movie_image":"https://example.com/episode.jpg","vendor_audio":{"codec":"aac"}}}]}"#)
        let episode = result.channels[0]
        XCTAssertEqual(episode.name, "")
        XCTAssertNil(episode.provider?.season)
        XCTAssertNil(episode.provider?.episode)
        XCTAssertEqual(episode.artworkURL?.absoluteString, "https://example.com/episode.jpg")
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(episode.provider?.metadata)) as? [String: Any])
        XCTAssertEqual((metadata["info"] as? [String: Any])?["plot"] as? String, "Story")
    }

    func testEscapedUnicodeSeasonKeysAndNestedWrappedPayloadKeepOrder() throws {
        let result = try episodes(#"{"status":"ok","data":{"episodes":{"z\"\\\u00e9":[{"id":9,"title":"One"}],"a":[{"id":1,"title":"Two"}]}}}"#)
        XCTAssertEqual(result.channels.map(\.name), ["One", "Two"])
        XCTAssertEqual(result.channels.first?.provider?.season, "z\"\\é")
    }

    func testOrderedMemberScannerRetainsFoundationsBOMAndUnicodeEncodingSupport() throws {
        let json = " {\"episodes\":{\"z\":[{\"id\":9,\"title\":\"é 📺\"}],\"a\":[{\"id\":1,\"title\":\"Last\"}]}}"
        let encodings: [String.Encoding] = [.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .utf32, .utf32LittleEndian, .utf32BigEndian]
        var inputs = encodings.map { json.data(using: $0)! }
        inputs.append(Data([0xEF, 0xBB, 0xBF]) + Data(json.utf8))
        for data in inputs {
            let result = try XtreamService.decodeEpisodes(data, series: series, connection: connection())
            XCTAssertEqual(result.map(\.name), ["é 📺", "Last"])
        }
    }

    func testM3UGroupsIDsRawURLMetadataAndHeaderRemainDistinct() throws {
        let raw = "https://example.com/Original.TS?z=2&a=%2f"
        let text = "#EXTM3U x-tvg-url=\"https://example.com/guide.xml\"\n#EXTINF:123 tvg-id=\"0007\" group-title=\"News\" custom=\"keep\",Zulu\n" + raw + "\n#EXTINF:-1 group-title=\"news\",Alpha\n../relative.MKV\n#EXTINF:-1 group-title=\" News \",Third\nhttps://example.com/3\n"
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: URL(string: "https://example.com/list/playlist.m3u")!)
        XCTAssertEqual(result.channels.map(\.name), ["Zulu", "Alpha", "Third"])
        XCTAssertEqual(result.categories.map(\.name), ["News", "news", " News "])
        XCTAssertEqual(Set(result.categories.map(\.id)).count, 3)
        XCTAssertEqual(result.channels[0].provider?.id, "0007")
        XCTAssertEqual(result.channels[0].url?.absoluteString, raw)
        XCTAssertEqual(result.channels[1].provider?.originalURL, "../relative.MKV")
        XCTAssertEqual(result.headerAttributes["x-tvg-url"], "https://example.com/guide.xml")
        XCTAssertEqual(try LibraryCatalog.prepare(result, xtream: false)[.live]?.headerAttributes["x-tvg-url"], "https://example.com/guide.xml")
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(result.channels[0].provider?.metadata)) as? [String: Any])
        XCTAssertEqual(metadata["duration"] as? Int, 123)
        XCTAssertEqual((metadata["attributes"] as? [String: String])?["custom"], "keep")
    }

    func testPlainM3UAndMalformedOptionalMetadataDoNotHideAbsoluteStreams() throws {
        let text = "https://example.com/First.MKV?b=2&a=%2f\n#EXTINF:malformed\nhttps://example.com/second\n"
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: URL(string: "https://example.com/list.m3u")!)
        XCTAssertEqual(result.channels.map(\.name), ["", ""])
        XCTAssertTrue(result.complete)
        XCTAssertEqual(result.channels.compactMap { $0.url?.absoluteString }, ["https://example.com/First.MKV?b=2&a=%2f", "https://example.com/second"])
        let plain = try PlaylistService.parse(Data("https://example.com/one\nhttps://example.com/two".utf8), baseURL: URL(string: "https://example.com/list.m3u")!)
        XCTAssertTrue(plain.complete)
        XCTAssertNoThrow(try plain.validateReplacement(previousCount: 2, savingConnection: false))
    }

    func testNonfiniteOptionalDurationCannotDiscardOtherM3UMetadata() throws {
        let text = "#EXTM3U\n#EXTINF:NaN tvg-id=\"7\" custom=\"keep\",Valid\nhttps://example.com/source\n"
        let row = try PlaylistService.parse(Data(text.utf8), baseURL: URL(string: "https://example.com/list.m3u")!).channels[0]
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(row.provider?.metadata)) as? [String: Any])
        XCTAssertEqual((metadata["attributes"] as? [String: String])?["custom"], "keep")
        XCTAssertNil(metadata["duration"])
    }

    func testCategoryIdentityCannotCollapseDifferentUnicodeBytesOrEscapeSequences() {
        XCTAssertNotEqual(CategoryOrganizer.m3uID("é"), CategoryOrganizer.m3uID("e\u{301}"))
        XCTAssertNotEqual(CategoryOrganizer.providerID("a/b"), CategoryOrganizer.providerID("a%2Fb"))
    }

    func testContentKindChoosesItsOwnEnvelopeWithoutMixingOtherSections() throws {
        let data = Data(#"{"live_streams":[{"stream_id":"live"}],"vod_streams":[{"stream_id":"movie"}],"series":[{"series_id":"series"}]}"#.utf8)
        XCTAssertEqual(ProviderFields.value(try XtreamService.streamRows(data, kind: .live).rows[0], "stream_id"), "live")
        XCTAssertEqual(ProviderFields.value(try XtreamService.streamRows(data, kind: .movie).rows[0], "stream_id"), "movie")
        XCTAssertEqual(ProviderFields.value(try XtreamService.streamRows(data, kind: .series).rows[0], "series_id"), "series")
    }

    func testM3UExplicitTypeAliasesUseMeaningfulDeterministicValues() throws {
        let text = "#EXTM3U\n#EXTINF:-1 tvg-type=\"live\" TVG-TYPE=\"movie\",First\nhttps://example.com/movie/u/p/1\n#EXTINF:-1 tvg-type=\"\" tvg_type=\"movie\",Second\nhttps://example.com/live/u/p/2\n"
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: URL(string: "https://example.com/list.m3u")!)
        XCTAssertEqual(result.channels.map(\.kind), [.live, .movie])
    }

    func testIncompleteOrEmptyResponsesCannotReplaceValidSnapshots() throws {
        let channel = Channel(id: 0, name: "Valid", group: nil, url: URL(string: "https://example.com/source"))
        let partial = PlaylistImport(channels: [channel], warningCount: 1, complete: false)
        XCTAssertThrowsError(try partial.validateReplacement(previousCount: 2, savingConnection: false))
        XCTAssertNoThrow(try partial.validateReplacement(previousCount: 0, savingConnection: true))
        XCTAssertThrowsError(try partial.validateReplacement(previousCount: 0, savingConnection: true, replacingSavedConnection: true))
        let empty = PlaylistImport(channels: [], warningCount: 0)
        XCTAssertThrowsError(try empty.validateReplacement(previousCount: 2, savingConnection: false))
        XCTAssertThrowsError(try empty.validateReplacement(previousCount: 0, savingConnection: true))
        XCTAssertNoThrow(try empty.validateReplacement(previousCount: 0, savingConnection: false))
        XCTAssertNoThrow(try PlaylistImport(channels: [channel], warningCount: 2).validateReplacement(previousCount: 2, savingConnection: false))
    }

    func testAuthenticatedVODOnlyAccountCanImportWithoutEmptyingExistingSections() throws {
        var empty = PlaylistImport(channels: [], warningCount: 0)
        for flag: Any in [1, 1.0, "1.0", true] {
            empty.authenticatedAccount = XtreamService.authenticatedAccount(["user_info": ["auth": flag]])
            XCTAssertTrue(empty.authenticatedAccount)
            XCTAssertNoThrow(try empty.validateReplacement(previousCount: 0, savingConnection: true))
            XCTAssertThrowsError(try empty.validateReplacement(previousCount: 2, savingConnection: false))
        }
        XCTAssertFalse(XtreamService.authenticatedAccount([:]))
        XCTAssertFalse(XtreamService.authenticatedAccount(["user_info": ["auth": false, "status": "Active"]]))
        XCTAssertFalse(XtreamService.authenticatedAccount(["user_info": ["auth": true, "status": "Expired"]]))
        empty.complete = false
        XCTAssertThrowsError(try empty.validateReplacement(previousCount: 0, savingConnection: true))
    }

    func testDiagnosticsNeverDescribeRawProviderMetadata() throws {
        let record = ProviderRecord(id: "fixture-id", originalURL: "https://example.com/?token=fixture-sensitive", order: 0,
                                    metadata: Data(#"{"password":"fixture-sensitive"}"#.utf8))
        XCTAssertFalse(String(describing: record).contains("fixture-sensitive"))
        XCTAssertFalse(String(reflecting: record).contains("fixture-sensitive"))
    }

    func testLargeNonalphabeticalCatalogueKeepsAllRecordsAndEmptyCategories() throws {
        let rows: [[String: Any]] = (0..<100_000).map { ["stream_id": "\(100_000 - $0)", "name": "Title \($0)", "category_id": "\($0 % 5000)"] }
        let categories: [[String: Any]] = (0..<5001).reversed().map { ["category_id": "\($0)", "category_name": "Category \($0)"] }
        let result = try catalog(rows, categories: categories)
        XCTAssertEqual(result.channels.count, 100_000)
        XCTAssertEqual(result.channels.first?.provider?.id, "100000")
        XCTAssertEqual(result.channels.last?.provider?.id, "1")
        XCTAssertEqual(result.categories.count, 5001)
        XCTAssertEqual(result.categories.first?.provider?.id, "5000")
        XCTAssertEqual(result.categories.first?.count, 0)
        for row in [result.channels[0], result.channels[99_999]] {
            let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(row.provider?.metadata)) as? [String: Any])
            XCTAssertEqual(metadata["stream_id"] as? String, row.provider?.id)
        }
        let section = try LibrarySection(channels: result.channels, categories: result.categories)
        XCTAssertEqual(try section.matching(categoryID: "provider:4999", query: "").compactMap { $0.provider?.order }, Array(stride(from: 4999, to: 100_000, by: 5000)))
    }

    func testLargeSeasonMapAndEpisodesRemainInSourceOrder() throws {
        var expected: [String] = []
        let groups = (1...40).reversed().map { season -> String in
            let rows = (1...100).reversed().map { episode -> String in
                let id = "\(season)-\(episode)"
                expected.append(id)
                return "{\"id\":\"\(id)\",\"title\":\"\(id)\",\"episode_num\":\(episode)}"
            }.joined(separator: ",")
            return "\"\(season)\":[\(rows)]"
        }.joined(separator: ",")
        let result = try episodes("{\"episodes\":{\(groups)}}")
        XCTAssertEqual(result.channels.count, 4000)
        XCTAssertEqual(result.channels.compactMap { $0.provider?.id }, expected)
        XCTAssertEqual(result.channels.map(\.name), expected)
    }
}
