import CoreFoundation
import FileCore
import Foundation
import JSONSupport

public enum FileTreeInstallationAdmission {
    /// A lexical name can be reused. Never remint access from that hint
    /// alone or prompt for access while evaluating an old installation.
    static func resolvedPath(_ bookmark: Data?, alias: URL?) -> URL? {
        guard let bookmark else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark,
                                 options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
            !stale, url.isFileURL, let object = PhysicalFileIdentity(url: url).fileObjectID
        else { return nil }
        guard let alias else { return url }
        guard alias.isFileURL, PhysicalFileIdentity(url: alias).fileObjectID == object else { return nil }
        return alias
    }

    public static func admits(_ domain: [String: Any]) -> Bool {
        if let raw = domain["fileTree.filter"] {
            guard let data = raw as? Data, let fields = fields(data),
                  Set(fields.keys) == ["showsHiddenFiles", "supportedFilesOnly", "foldersFirst"],
                  (try? JSONDecoder().decode(FileTreeFilter.self, from: data)) != nil else { return false }
        }
        if let raw = domain["fileTree.opensOnSingleClick"] {
            guard let value = raw as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return false }
        }
        for key in ["fileTree.recentRoots", "fileTree.recentFiles"] {
            guard let raw = domain[key] else { continue }
            guard let records = raw as? [Data], records.count <= 2048 else { return false }
            guard admitsRecords(records, documents: key == "fileTree.recentFiles") else { return false }
        }
        return true
    }

    private static func admitsRecords(_ records: [Data], documents: Bool) -> Bool {
        for data in records {
            guard data.count <= 1_048_576 else { return false }
            // Keep opaque legacy bookmarks intact. A structured record that
            // fails admission cannot fall back to this older storage format.
            guard looksStructured(data) else { continue }
            guard let object = fields(data) else { return false }
            if documents {
                guard Set(object.keys).isSubset(of: ["bookmark", "lexicalURL", "fingerprint"]),
                      RecentFileDocuments.admitsStructuredBookmark(data) else { return false }
                if let fingerprint = object["fingerprint"], case let .object(members) = fingerprint.value {
                    guard Set(members.map(\.key)).isSubset(of: ["inode", "created"]) else { return false }
                }
            } else {
                guard Set(object.keys) == ["bookmark", "lexicalURL"],
                      RecentFolderRoots.admitsStructuredBookmark(data) else { return false }
            }
        }
        return true
    }

    private static func looksStructured(_ data: Data) -> Bool {
        // The stores write UTF-8. Also refuse JSON-like data in encodings
        // the relocation decoder can detect but the admission scanner cannot.
        let markers: [[UInt8]] = [[0xEF, 0xBB, 0xBF], [0xFE, 0xFF], [0xFF, 0xFE], [0, 0, 0xFE, 0xFF]]
        let skip = markers.first { data.starts(with: $0) }?.count ?? 0
        let first = data.dropFirst(skip).first { ![0, 9, 10, 13, 32].contains($0) }
        return first == UInt8(ascii: "{") || first == UInt8(ascii: "[")
    }

    private static func fields(_ data: Data) -> [String: JSONNode]? {
        guard let text = String(data: data, encoding: .utf8), case let .valid(node) = JSONParser.parse(text),
              case let .object(members) = node.value else { return nil }
        var fields: [String: JSONNode] = [:]
        for member in members {
            guard fields.updateValue(member.value, forKey: member.key) == nil else { return nil }
        }
        return fields
    }
}
