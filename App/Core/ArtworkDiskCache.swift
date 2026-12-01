import Foundation

/// Retention for disposable account artwork only. Active scopes and unrelated files are preserved.
enum ArtworkDiskCache {
    static func prune(directory: URL, protectedScopes: Set<String>, retainedCount: Int = 3) throws {
        let folders = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: .skipsHiddenFiles)
        let inactive = try folders.compactMap { url -> (url: URL, modified: Date)? in
            let name = url.lastPathComponent
            guard name.count == 64, name.allSatisfy({ "0123456789abcdef".contains($0) }),
                  !protectedScopes.contains(name) else { return nil }
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
            guard values.isDirectory == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }.sorted {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.url.lastPathComponent > $1.url.lastPathComponent
        }
        for folder in inactive.dropFirst(max(0, retainedCount - protectedScopes.count)) {
            try FileManager.default.removeItem(at: folder.url)
        }
    }
}
