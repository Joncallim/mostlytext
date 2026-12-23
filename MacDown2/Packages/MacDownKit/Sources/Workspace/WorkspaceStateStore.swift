import CoreFoundation
import Foundation
import JSONSupport

private protocol ReadingHint: Codable {
    var valid: Bool { get }
}

/// A source location in an editor, used only with the same saved session
/// and exact text. The canonical session remains readable without it.
public struct EditorReadingPosition: Codable, Equatable, Sendable, ReadingHint {
    public let recoveryEpoch: UUID
    public let sourceSHA256: Data
    public let selection: NSRange
    public let scrollOffset: Double
    public let topUTF16: Int
    public let fragmentOffset: Double

    public init(
        recoveryEpoch: UUID, sourceSHA256: Data, selection: NSRange,
        scrollOffset: Double, topUTF16: Int, fragmentOffset: Double
    ) {
        self.recoveryEpoch = recoveryEpoch
        self.sourceSHA256 = sourceSHA256
        self.selection = selection
        self.scrollOffset = scrollOffset
        self.topUTF16 = topUTF16
        self.fragmentOffset = fragmentOffset
    }

    fileprivate var valid: Bool {
        sourceSHA256.count == 32 && selection.location >= 0 && selection.location < NSNotFound
            && selection.length >= 0 && selection.length <= Int.max - selection.location
            && scrollOffset.isFinite && scrollOffset > 0 && topUTF16 >= 0 && topUTF16 < NSNotFound
            && fragmentOffset.isFinite
    }
}

/// A best-effort location for a detached Markdown editor. It can only
/// be used after the active parser confirms the same source bytes.
public struct PreviewReadingPosition: Codable, Equatable, Sendable, ReadingHint {
    public let recoveryEpoch: UUID
    public let sourceSHA256: String
    public let line: Int

    public init(recoveryEpoch: UUID, sourceSHA256: String, line: Int) {
        self.recoveryEpoch = recoveryEpoch
        self.sourceSHA256 = sourceSHA256
        self.line = line
    }

    fileprivate var valid: Bool {
        line > 0 && sourceSHA256.utf8.count == 64 && sourceSHA256.utf8.allSatisfy {
            (48 ... 57).contains($0) || (97 ... 102).contains($0)
        }
    }
}

/// Persists window-level workspace UI state (sidebar visibility, section expansion).
///
/// This is intentionally separate from user preferences (`AppSettings`, E13):
/// sidebar visibility is window state, not a user setting.
///
/// All implementations are accessed from the `@MainActor`-isolated `WorkspaceModel`.
@MainActor
public protocol WorkspaceStateStoring {
    var sidebarVisible: Bool { get set }
    var sidebarSectionExpanded: [String: Bool] { get set }
    var sidebarSectionOrder: [String] { get set }
    var previewReadingPositions: [UUID: PreviewReadingPosition] { get nonmutating set }
    var editorReadingPositions: [UUID: EditorReadingPosition] { get nonmutating set }
}

/// UserDefaults-backed `WorkspaceStateStoring` implementation.
///
/// State is conceptually window-level, but because the backing store is a
/// shared `UserDefaults` suite it is shared across all windows in the same
/// process (last writer wins).
@MainActor
public struct WorkspaceStateStore: WorkspaceStateStoring {
    public static let defaultSuiteName = "com.joncallim.macdown2.workspace"

    private let defaults: UserDefaults
    private let readingDefaults: UserDefaults?

    public init(defaults: UserDefaults? = nil, readingDefaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: Self.defaultSuiteName) ?? UserDefaults.standard
        self.readingDefaults = readingDefaults
    }

    /// Even an optional key in the installation domain would count against
    /// its whole-domain migration budget. Keep these hints separate. Loss of
    /// the secondary suite must not make the main store unavailable.
    public init?(workspaceDomain: String) {
        guard let primary = UserDefaults(suiteName: workspaceDomain) else { return nil }
        self.init(defaults: primary, readingDefaults: UserDefaults(suiteName: workspaceDomain + ".reading"))
    }

    public static func admitsInstallationPreferences(_ domain: [String: Any]) -> Bool {
        if let raw = domain[Keys.sidebarVisible] {
            guard let value = raw as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return false }
        }
        for key in [Keys.sidebarSectionExpanded, Keys.sidebarSectionOrder] {
            guard let raw = domain[key] else { continue }
            guard let data = raw as? Data, data.count <= 1_048_576,
                  let text = String(data: data, encoding: .utf8),
                  case .valid = JSONParser.parse(text) else { return false }
            if key == Keys.sidebarSectionExpanded {
                guard (try? JSONDecoder().decode([String: Bool].self, from: data)) != nil else { return false }
            } else {
                guard (try? JSONDecoder().decode([String].self, from: data)) != nil else { return false }
            }
        }
        return true
    }

    public var sidebarVisible: Bool {
        get {
            // Default to visible on first launch, and also if a non-boolean
            // value somehow got stored (`bool(forKey:)` would silently coerce
            // that to `false` and hide the sidebar).
            if let value = defaults.object(forKey: Keys.sidebarVisible) as? Bool {
                return value
            }
            return true
        }
        set {
            defaults.set(newValue, forKey: Keys.sidebarVisible)
        }
    }

    public var sidebarSectionExpanded: [String: Bool] {
        get {
            guard let data = defaults.data(forKey: Keys.sidebarSectionExpanded),
                  let decoded = try? JSONDecoder().decode([String: Bool].self, from: data)
            else {
                return [:]
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.sidebarSectionExpanded)
            }
        }
    }

    public var sidebarSectionOrder: [String] {
        get {
            guard let data = defaults.data(forKey: Keys.sidebarSectionOrder),
                  let decoded = try? JSONDecoder().decode([String].self, from: data)
            else {
                return []
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.sidebarSectionOrder)
            }
        }
    }

    /// Optional presentation data has no part in installation or session
    /// admission. Even a damaged value must leave the workspace usable.
    public var previewReadingPositions: [UUID: PreviewReadingPosition] {
        get { readHints(Keys.previewReadingPositions) }
        nonmutating set { writeHints(newValue, key: Keys.previewReadingPositions) }
    }

    public var editorReadingPositions: [UUID: EditorReadingPosition] {
        get { readHints(Keys.editorReadingPositions) }
        nonmutating set { writeHints(newValue, key: Keys.editorReadingPositions) }
    }

    private func readHints<Hint: ReadingHint>(_ key: String) -> [UUID: Hint] {
        guard let data = readingDefaults?.data(forKey: key),
              data.count <= 1_048_576, let text = String(data: data, encoding: .utf8),
              case .valid = JSONParser.parse(text),
              let decoded = try? JSONDecoder().decode([String: Hint].self, from: data)
        else { return [:] }
        var positions: [UUID: Hint] = [:]
        for (key, value) in decoded {
            guard let id = UUID(uuidString: key), id.uuidString == key, value.valid else { return [:] }
            positions[id] = value
        }
        return positions
    }

    private func writeHints(_ hints: [UUID: some ReadingHint], key: String) {
        guard let readingDefaults else { return }
        let positions = Dictionary(uniqueKeysWithValues: hints.map { ($0.key.uuidString, $0.value) })
        guard !hints.isEmpty, positions.values.allSatisfy(\.valid),
              let data = try? JSONEncoder().encode(positions), data.count <= 1_048_576 else {
            readingDefaults.removeObject(forKey: key)
            return
        }
        readingDefaults.set(data, forKey: key)
    }

    private enum Keys {
        static let editorReadingPositions = "editorReadingPositionsV1"
        static let previewReadingPositions = "previewReadingPositionsV1"
        static let sidebarVisible = "sidebarVisible"
        static let sidebarSectionExpanded = "sidebarSectionExpanded"
        static let sidebarSectionOrder = "sidebarSectionOrder"
    }
}
