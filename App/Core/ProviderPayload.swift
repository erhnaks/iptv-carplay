import Foundation

struct ProviderRows {
    let rows: [[String: Any]]
    let warnings: Int
    var orders: [Int]? = nil
    var sourceKeys: [String]? = nil
    var complete: Bool { warnings == 0 }
}

enum ProviderPayload {
    static func object(_ data: Data) throws -> (row: [String: Any], path: [String]) {
        let data = try scannerData(data)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlaylistError.providerResponse
        }
        var row = root, path: [String] = []
        while !ProviderFields.candidates(row, ["user_info", "episodes", "episodes_by_season"])
            .contains(where: { ProviderFields.hasContents($0.1) }),
              let (name, nested) = ProviderFields.candidates(row, ["data", "result", "response"])
            .first(where: { ($0.1 as? [String: Any])?.isEmpty == false }) {
            row = nested as! [String: Any]; path.append(name)
        }
        return (row, path)
    }

    /// Recognized list envelopes tolerate malformed individual rows without
    /// treating an arbitrary error object as a successful empty catalogue.
    static func rows(_ data: Data, names: [String]) throws -> ProviderRows {
        let data = try scannerData(data)
        guard let root = try? JSONSerialization.jsonObject(with: data) else { throw PlaylistError.providerResponse }
        var value: Any = root, path: [String] = []
        while let object = value as? [String: Any], !object.isEmpty {
            if record(object) { break }
            if let (name, nested) = ProviderFields.collection(object, names: names + ["data", "results", "items"]) {
                value = nested; path.append(name)
            } else { break }
        }
        if let array = value as? [Any] { return rows(array) }
        if let object = value as? [String: Any], object.isEmpty { return ProviderRows(rows: [], warnings: 0) }
        if let object = value as? [String: Any], record(object) { return ProviderRows(rows: [object], warnings: 0) }
        // Some providers return an ID-keyed map. Keep wire encounter order;
        // map keys are not invented stream/category IDs.
        if let object = value as? [String: Any], object.values.contains(where: {
            guard let row = $0 as? [String: Any] else { return false }
            return ProviderFields.value(row, "stream_id", "series_id", "category_id", "id", "name", "title", "category_name", "direct_source") != nil
        }) {
            let members = try members(data, path: path)
            var result = rows(members.map(\.value))
            result.sourceKeys = result.orders?.map { members[$0].name }
            return result
        }
        throw PlaylistError.providerResponse
    }

    private static func record(_ row: [String: Any]) -> Bool {
        ProviderFields.value(row, "stream_id", "series_id", "category_id", "category_name", "id", "direct_source", "stream_url", "url") != nil
    }

    static func rows(_ values: [Any]) -> ProviderRows {
        var rows: [[String: Any]] = [], orders: [Int] = []
        for (order, value) in values.enumerated() {
            if let row = value as? [String: Any] { rows.append(row); orders.append(order) }
        }
        return ProviderRows(rows: rows, warnings: values.count - rows.count, orders: orders)
    }

    /// Foundation validates/decodes JSON values, but dictionaries discard source
    /// key order. This scanner only locates members in already validated JSON;
    /// it does not introduce a second JSON value decoder.
    static func members(_ data: Data, path: [String]) throws -> [(name: String, value: Any)] {
        let data = try scannerData(data)
        var scanner = MemberScanner(data: data)
        guard let members = scanner.members(path: ArraySlice(path)) else { throw PlaylistError.providerResponse }
        return try members.map { name, range in
            (name, try JSONSerialization.jsonObject(with: data.subdata(in: range), options: [.fragmentsAllowed]))
        }
    }

    /// Normalize JSON's Unicode encodings before decoding/scanning syntax bytes.
    /// Transcoding preserves decoded field/URL values and encounter order.
    private static func scannerData(_ data: Data) throws -> Data {
        let bytes = Array(data.prefix(4))
        guard bytes.count == 4 else { return data }
        let encoding: String.Encoding?
        if bytes == [255, 254, 0, 0] || (bytes[1] == 0 && bytes[2] == 0 && bytes[3] == 0) { encoding = .utf32LittleEndian }
        else if bytes == [0, 0, 254, 255] || (bytes[0] == 0 && bytes[1] == 0 && bytes[2] == 0) { encoding = .utf32BigEndian }
        else if bytes[0...1] == [255, 254] || (bytes[1] == 0 && bytes[3] == 0) { encoding = .utf16LittleEndian }
        else if bytes[0...1] == [254, 255] || (bytes[0] == 0 && bytes[2] == 0) { encoding = .utf16BigEndian }
        else { encoding = nil }
        guard let encoding else { return data }
        guard let text = String(data: data, encoding: encoding) else { throw PlaylistError.providerResponse }
        return Data(text.utf8)
    }

    private struct MemberScanner {
        let data: Data
        var offset = 0

        init(data: Data) {
            self.data = data
            if data.starts(with: [0xEF, 0xBB, 0xBF]) { offset = 3 }
        }

        mutating func whitespace() {
            while offset < data.count, [UInt8(9), 10, 13, 32].contains(data[offset]) { offset += 1 }
        }

        mutating func string() -> Range<Int>? {
            guard offset < data.count, data[offset] == 34 else { return nil }
            let start = offset
            offset += 1
            while offset < data.count {
                let byte = data[offset]; offset += 1
                if byte == 34 { return start..<offset }
                if byte == 92 { offset += 1 }
            }
            return nil
        }

        mutating func skipValue() -> Range<Int>? {
            whitespace()
            let start = offset
            guard offset < data.count else { return nil }
            if data[offset] == 34 { return string() }
            if data[offset] == 123 || data[offset] == 91 {
                var depth = 0
                repeat {
                    guard offset < data.count else { return nil }
                    switch data[offset] {
                    case 34: guard string() != nil else { return nil }; continue
                    case 123, 91: depth += 1
                    case 125, 93: depth -= 1
                    default: break
                    }
                    offset += 1
                } while depth > 0
            } else {
                while offset < data.count, ![UInt8(9), 10, 13, 32, 44, 93, 125].contains(data[offset]) { offset += 1 }
            }
            return start..<offset
        }

        mutating func members(path: ArraySlice<String>) -> [(String, Range<Int>)]? {
            whitespace()
            guard offset < data.count, data[offset] == 123 else { return nil }
            offset += 1
            var result: [(String, Range<Int>)] = []
            while offset < data.count {
                whitespace()
                if data[offset] == 125 { offset += 1; return path.isEmpty ? result : nil }
                guard let keyRange = string(),
                      let name = try? JSONSerialization.jsonObject(with: data.subdata(in: keyRange), options: [.fragmentsAllowed]) as? String else { return nil }
                whitespace()
                guard offset < data.count, data[offset] == 58 else { return nil }
                offset += 1; whitespace()
                if let target = path.first, name == target { return members(path: path.dropFirst()) }
                guard let valueRange = skipValue() else { return nil }
                result.append((name, valueRange))
                whitespace()
                guard offset < data.count else { return nil }
                if data[offset] == 44 { offset += 1 }
                else if data[offset] != 125 { return nil }
            }
            return nil
        }
    }
}
