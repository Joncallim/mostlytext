import Foundation
import Testing
@testable import Workspace

@MainActor
@Suite("WorkspaceStateStore")
struct WorkspaceStateStoreTests {
    @Test func readingPositionsAreOptionalAndCannotBlockAdmission() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let key = "previewReadingPositionsV1"
        let store = WorkspaceStateStore(defaults: defaults, readingDefaults: defaults)
        let first = UUID()
        let second = UUID()
        let epoch = UUID()
        let digest = String(repeating: "0f", count: 32)
        let hint = PreviewReadingPosition(recoveryEpoch: epoch, sourceSHA256: digest, line: 42)
        #expect(store.previewReadingPositions.isEmpty)
        #expect(defaults.object(forKey: key) == nil)
        store.previewReadingPositions = [first: hint, second: hint]
        let reopened = WorkspaceStateStore(defaults: defaults, readingDefaults: defaults)
        #expect(reopened.previewReadingPositions == [first: hint, second: hint])
        store.previewReadingPositions = [second: hint]
        #expect(store.previewReadingPositions == [second: hint])
        let encoded = try #require(defaults.data(forKey: key))
        let json = try #require(String(data: encoded, encoding: .utf8))
        let pair = json.dropFirst().dropLast()
        for invalid in [
            "[]", "{\(pair),\(pair)}", String(repeating: " ", count: 1_048_576) + json,
            json.replacingOccurrences(of: second.uuidString, with: "foreign"),
            json.replacingOccurrences(of: digest, with: String(repeating: "z", count: 64)),
            json.replacingOccurrences(of: "\"line\":42", with: "\"line\":0"),
        ] {
            let data = Data(invalid.utf8)
            defaults.set(data, forKey: key)
            #expect(store.previewReadingPositions.isEmpty)
            #expect(WorkspaceStateStore.admitsInstallationPreferences([key: data]))
            #expect(defaults.data(forKey: key) == data)
        }
        let unavailable = WorkspaceStateStore(defaults: defaults)
        unavailable.previewReadingPositions = [first: hint]
        #expect(unavailable.previewReadingPositions.isEmpty)
        store.previewReadingPositions = [:]
        #expect(defaults.object(forKey: key) == nil)
    }

    @Test func stateStoreDefaultsToSidebarVisible() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }

        let store = WorkspaceStateStore(defaults: defaults)
        #expect(store.sidebarVisible == true)
    }

    @Test func stateStoreDefaultsToVisibleForNonBooleanValue() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }
        defaults.set("not a bool", forKey: "sidebarVisible")

        let store = WorkspaceStateStore(defaults: defaults)
        #expect(store.sidebarVisible == true)
    }

    @Test func stateStorePersistsSidebarVisibility() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }

        var store = WorkspaceStateStore(defaults: defaults)
        store.sidebarVisible = false

        let reloaded = WorkspaceStateStore(defaults: defaults)
        #expect(reloaded.sidebarVisible == false)
    }

    @Test func stateStorePersistsSectionExpansion() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }

        var store = WorkspaceStateStore(defaults: defaults)
        store.sidebarSectionExpanded = ["folder": true, "outline": false]

        let reloaded = WorkspaceStateStore(defaults: defaults)
        #expect(reloaded.sidebarSectionExpanded["folder"] == true)
        #expect(reloaded.sidebarSectionExpanded["outline"] == false)
    }

    @Test func stateStoreReturnsEmptySectionsByDefault() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }

        let store = WorkspaceStateStore(defaults: defaults)
        #expect(store.sidebarSectionExpanded.isEmpty)
    }

    @Test func stateStoreReturnsEmptyOrderByDefault() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }

        let store = WorkspaceStateStore(defaults: defaults)
        #expect(store.sidebarSectionOrder.isEmpty)
    }

    @Test func stateStorePersistsSectionOrder() {
        let suiteName = UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Could not create test UserDefaults suite")
            return
        }
        defer { UserDefaults.standard.removeSuite(named: suiteName) }

        var store = WorkspaceStateStore(defaults: defaults)
        store.sidebarSectionOrder = ["outline", "folder"]

        let reloaded = WorkspaceStateStore(defaults: defaults)
        #expect(reloaded.sidebarSectionOrder == ["outline", "folder"])
    }
}
