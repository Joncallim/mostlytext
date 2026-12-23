import Foundation

public struct FileRevision: Sendable, Equatable {
    public let url: URL
    public let modificationDate: Date?
    public let fileSize: Int
    public let fileObjectID: PhysicalFileIdentity.FileObjectID?
    public let sha256: String

    public init(
        url: URL,
        modificationDate: Date?,
        fileSize: Int,
        fileObjectID: PhysicalFileIdentity.FileObjectID?,
        sha256: String
    ) {
        self.url = url
        self.modificationDate = modificationDate
        self.fileSize = fileSize
        self.fileObjectID = fileObjectID
        self.sha256 = sha256
    }

    /// The same file content and identity, ignoring the URL it was reached through: a case-only spelling of
    /// the document's own file (or a hard-link / symlinked-directory spelling) is still that file, but the
    /// synthesized `==` includes `url` and never matched.
    public func isSameObjectAndContent(as other: FileRevision) -> Bool {
        modificationDate == other.modificationDate
            && fileSize == other.fileSize
            && fileObjectID == other.fileObjectID
            && sha256 == other.sha256
    }
}

/// An existing file replaced by a completed conditional write. Neither
/// an absent destination nor a successful no-op identifies a predecessor.
public struct FileRewrite: Sendable, Equatable {
    public let prior: FileRevision
    public let published: FileRevision

    public init?(prior: FileRevision?, published: FileRevision?) {
        guard let prior, let published, prior.fileObjectID != nil, published.fileObjectID != nil else { return nil }
        self.prior = prior
        self.published = published
    }
}

public struct FileSnapshot: Sendable, Equatable {
    public let text: String
    public let encodingRawValue: UInt
    public let bom: FileBOM
    public let revision: FileRevision

    public var encoding: String.Encoding {
        String.Encoding(rawValue: encodingRawValue)
    }

    /// The decoding metadata carried by this snapshot.
    public var encodingMetadata: FileEncodingMetadata {
        FileEncodingMetadata(encodingRawValue: encodingRawValue, bom: bom)
    }

    public init(text: String, encoding: String.Encoding, bom: FileBOM, revision: FileRevision) {
        self.text = text
        encodingRawValue = encoding.rawValue
        self.bom = bom
        self.revision = revision
    }

    /// Compatibility projection for callers that predate the BOM contract.
    /// Decodes without BOM knowledge; prefer `encodingMetadata` for round
    /// trips that must preserve the byte prefix.
    public init(text: String, encoding: String.Encoding, revision: FileRevision) {
        self.init(text: text, encoding: encoding, bom: .none, revision: revision)
    }
}

struct FileMetadata: Sendable, Equatable {
    let modificationDate: Date?
    let fileSize: Int
    let fileObjectID: PhysicalFileIdentity.FileObjectID?
    let isRegularFile: Bool
}
