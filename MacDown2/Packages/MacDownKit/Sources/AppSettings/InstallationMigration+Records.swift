import Foundation

extension InstallationMigration {
    func loadOrCreateRecord(sourcePreferences: InstallationPreferences, currentPreferences: InstallationPreferences,
                            validateTheme: ThemeAdmission?) throws -> (InstallationMigrationRecord, resuming: Bool) {
        let tree = InstallationTree(storage: storage)
        let existing = try storage.read("installation-plan.json")
        let record: InstallationMigrationRecord
        if let existing {
            record = try InstallationMigrationRecord.decode(existing)
            guard record.sourcePaths == sources.map(\.path), record.destinationDomains == domains else {
                throw LegacyMigrationFailure.unboundDestination
            }
        } else {
            guard try storage.read("installation-complete.json") == nil,
                  try storage.read("installation-preferences.json") == nil
            else { throw LegacyMigrationFailure.invalidRecord }
            // A nonempty current tree always wins. Preserved inputs never supply active themes.
            let selected = InstallationTree(storage: storage, validateTheme: validateTheme)
            let current = try selected.snapshot(sources[2])
            let adopts = !currentPreferences.populated && current.entries.isEmpty
            let development = try InstallationTree(storage: storage, validateTheme: adopts ? validateTheme : nil,
                                                   fromDevelopment: true).snapshot(sources[0])
            let trees = try [development, tree.snapshot(sources[1]), current]
            record = try InstallationMigrationRecord(
                version: 1, id: UUID(), sourcePaths: sources.map(\.path), destinationDomains: domains, trees: trees,
                sourcePreferenceDigests: sourcePreferences.digests, beforePreferenceDigests: currentPreferences.digests,
                adoptsDevelopment: adopts, completedOriginalImport: adopts && sourcePreferences.application != nil
                    && originalImportIsComplete(snapshot: trees[1])
            )
            try storage.publish(record.encoded(), as: "installation-plan.json")
            try checkpoint?(.afterPlan)
        }
        return (record, existing != nil)
    }
}
