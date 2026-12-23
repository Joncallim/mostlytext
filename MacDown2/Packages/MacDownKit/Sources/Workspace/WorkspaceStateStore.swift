import CoreFoundation
import Foundation
import JSONSupport

/// A best-effort location for a detached Markdown editor. It can only
/// be used after the active parser confirms the same source bytes.
public struct PreviewReadingPosition: Codable, Equatable, Sendable {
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
        get {
            guard let data = readingDefaults?.data(forKey: Keys.previewReadingPositions),
                  data.count <= 1_048_576, let text = String(data: data, encoding: .utf8),
                  case .valid = JSONParser.parse(text),
                  let decoded = try? JSONDecoder().decode([String: PreviewReadingPosition].self, from: data)
            else { return [:] }
            var positions: [UUID: PreviewReadingPosition] = [:]
            for (key, value) in decoded {
                guard let id = UUID(uuidString: key), id.uuidString == key, value.valid else { return [:] }
                positions[id] = value
            }
            return positions
        }
        nonmutating set {
            guard let readingDefaults else { return }
            if newValue.isEmpty {
                readingDefaults.removeObject(forKey: Keys.previewReadingPositions)
                return
            }
            let positions = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value) })
            guard positions.values.allSatisfy(\.valid),
                  let data = try? JSONEncoder().encode(positions), data.count <= 1_048_576 else { return }
            readingDefaults.set(data, forKey: Keys.previewReadingPositions)
        }
    }

    private enum Keys {
        static let previewReadingPositions = "previewReadingPositionsV1"
        static let sidebarVisible = "sidebarVisible"
        static let sidebarSectionExpanded = "sidebarSectionExpanded"
        static let sidebarSectionOrder = "sidebarSectionOrder"
    }
}
