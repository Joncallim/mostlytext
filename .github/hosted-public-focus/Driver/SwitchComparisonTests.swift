import XCTest

@MainActor
extension PublicFocusTests {
    @objc func testLocalizedSwitchNamesAndOperations() throws {
        let control = XCUIApplication()
        control.launch()
        defer {
            control.terminate()
            XCTAssertTrue(control.wait(for: .notRunning, timeout: 5))
        }
        let button = control.buttons["showSwitchComparison"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.click()
        let panel = control.windows["Hosted switch accessibility comparison"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))

        let snapshot = XCTAttachment(string: String(control.debugDescription.prefix(131_072)))
        snapshot.name = "Hosted switch names before and after the explicit label"
        snapshot.lifetime = .keepAlways
        add(snapshot)

        let switches = panel.switches.allElementsBoundByIndex
        XCTAssertEqual(switches.count, 4)
        XCTAssertEqual(switches.map(\.label), [
            "", "", "Afficher les fichiers masqués", "Ouvrir les éléments d’un seul clic",
        ])
        for switchControl in switches.suffix(2) {
            XCTAssertTrue(switchControl.isHittable)
            XCTAssertEqual(switchControl.value as? String, "0")
            switchControl.click()
            XCTAssertEqual(switchControl.value as? String, "1")
        }
        XCTAssertEqual(switches.prefix(2).map { $0.value as? String }, ["0", "0"])
    }
}
