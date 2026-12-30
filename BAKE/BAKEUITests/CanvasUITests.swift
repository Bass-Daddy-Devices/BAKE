import XCTest

final class CanvasUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Launches with one new, empty document window.
    @MainActor
    private func launchWithNewDocument() -> XCUIApplication {
        let app = XCUIApplication()
        // Don't reopen windows from earlier runs — their cards would match the queries below.
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        // Document apps may open with an Open panel; dismiss it, then make a new document.
        if app.dialogs.firstMatch.waitForExistence(timeout: 2) || app.sheets.firstMatch.exists {
            app.typeKey(.escape, modifierFlags: [])
        }
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        return app
    }

    /// Add Node is grouped into submenus (In & Out, Effects, …): open the group, then pick the node.
    @MainActor
    private func addNode(_ title: String, from group: String, in app: XCUIApplication) {
        app.menuButtons["addNode"].firstMatch.click()
        app.menuItems[group].firstMatch.hover()
        // Effects › Filters › Filters: a submenu can share the node's title. Open the first match,
        // then click the last, which is the node itself (the same item when the title is unique).
        let matches = app.menuItems.matching(identifier: title)
        XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 2), "\(title) is not in \(group)")
        matches.firstMatch.hover()
        matches.element(boundBy: matches.count - 1).click()
    }

    /// The Inspector's **+ Mod** menu for `parameter`, opened.
    @MainActor
    private func openAddModulation(_ parameter: String, in app: XCUIApplication) {
        let add = app.descendants(matching: .any)["inspector"].firstMatch.descendants(matching: .any)["addModulation.\(parameter)"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 2), "no + Mod for \(parameter)")
        add.click()
    }

    /// Selects a card by clicking its title, so the Inspector shows it.
    @MainActor
    private func select(_ card: XCUIElement, titled title: String) {
        card.staticTexts[title].firstMatch.click()
    }

    /// An item of the open **New Modulator** submenu (the Dock's or + Mod's), found by its title. On macOS 27
    /// a SwiftUI menu button's accessibility identifier doesn't reach its menu item (every item reports
    /// `menuAction:`), so items are found by title, scoped to the submenu so a hidden menu-bar item can't match.
    @MainActor
    private func newModulatorItem(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let submenu = app.menuItems["New Modulator"].firstMatch
        submenu.hover()
        return submenu.menuItems[title].firstMatch
    }

    /// V2: the Inspector's pin puts a control on the card, and undo takes it off again.
    @MainActor
    func testPinningAControlPutsItOnTheCard() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        XCTAssertFalse(card.sliders["Cutoff"].exists, "a new card shows no controls")
        select(card, titled: "Filters")
        let pin = app.descendants(matching: .any)["inspector"].firstMatch.buttons["pinToCard.cutoff"]
        XCTAssertTrue(pin.waitForExistence(timeout: 2), "the Inspector doesn't show Filters")
        pin.click()
        XCTAssertTrue(card.sliders["Cutoff"].waitForExistence(timeout: 2), "pinning didn't put Cutoff on the card")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card.sliders["Cutoff"].waitForNonExistence(timeout: 2), "undo didn't take Cutoff off the card")
    }

    /// V2: cards don't flip. No P1/P2 button, and Space on a selected card shows no Page 2.
    @MainActor
    func testCardsDoNotFlip() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        XCTAssertFalse(card.buttons["flip"].exists, "the card still has a flip button")
        select(card, titled: "Filters")
        app.typeKey(" ", modifierFlags: [])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(card.checkBoxes.count, 0, "Space showed Page 2's ticks on the card")
    }

    /// Pans the 100-node stress graph: a crash check for big graphs. Not a performance benchmark —
    /// XCTest walks every card's accessibility tree on each scroll and dominates the main thread;
    /// measure with the app's `-bakeBenchmark` launch argument instead (see WorkspaceView).
    @MainActor
    func testPanningTheStressGraph() {
        let app = launchWithNewDocument()
        app.menuBars.menuBarItems["View"].click()
        app.menuItems["Replace with Stress Graph (100 Nodes)"].click()
        XCTAssertTrue(app.descendants(matching: .any)["node.filters"].firstMatch.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(5)
        var direction: CGFloat = 1
        while Date() < deadline {
            for _ in 0..<10 { window.scroll(byDeltaX: 40 * direction, deltaY: 25 * direction) }
            direction = -direction
        }
    }

    @MainActor
    func testAddingANodeCanBeUndoneAndRedone() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card.waitForNonExistence(timeout: 2))

        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(card.waitForExistence(timeout: 2))
    }

    /// Product-owner report: clicking a Bake card's folder did nothing (a picker nested inside the
    /// toolbar's never opened). The card's folder line must open the open panel.
    @MainActor
    func testABakeCardsFolderOpensThePicker() {
        let app = launchWithNewDocument()
        addNode("Bake", from: "In & Out", in: app)
        let folder = app.descendants(matching: .any)["bakeFolder"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 2))

        folder.click()

        let panel = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 3) || app.sheets.firstMatch.waitForExistence(timeout: 1), "no open panel appeared")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testTickingAParameterSpawnsAPinAndUndoRemovesIt() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        openAddModulation("cutoff", in: app)
        app.menuItems["Wire on Canvas"].firstMatch.click()

        let pin = app.descendants(matching: .any)["pin.mod.cutoff"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 2))

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(pin.waitForNonExistence(timeout: 2))
    }

    /// Product-owner request: Add Node is grouped (In & Out, Effects, Spectral, Routing, Modulation).
    @MainActor
    func testAddNodeIsGroupedIntoSubmenus() {
        let app = launchWithNewDocument()
        app.menuButtons["addNode"].firstMatch.click()
        for group in ["In & Out", "Effects", "Time", "Spectral", "Routing", "Modulation"] {
            XCTAssertTrue(app.menuItems[group].firstMatch.waitForExistence(timeout: 2), "no \(group) group")
        }
        XCTAssertFalse(app.menuItems["Clock"].firstMatch.isHittable, "nodes should sit inside groups, not at the top level")
        app.typeKey(.escape, modifierFlags: [])

        addNode("Clock", from: "Modulation", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["node.clock"].firstMatch.waitForExistence(timeout: 2))
    }

    /// Controls a setting makes irrelevant are hidden: FIR Length only shows for Linear phase.
    @MainActor
    func testFIRLengthAppearsOnlyForLinearPhase() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let phase = inspector.descendants(matching: .any)["row.phase"]
        let firLength = inspector.descendants(matching: .any)["row.firTaps"]
        XCTAssertTrue(phase.waitForExistence(timeout: 2))
        XCTAssertFalse(firLength.exists, "FIR Length shown for minimum phase")
        phase.popUpButtons.firstMatch.click()
        app.menuItems["Linear (FIR)"].firstMatch.click()
        XCTAssertTrue(firLength.waitForExistence(timeout: 2), "FIR Length missing for linear phase")
    }

    /// Step FX's cells edit the pattern: a click moves a cell to the next effect, and undo puts it back.
    @MainActor
    func testClickingAStepCellCyclesItsEffect() {
        let app = launchWithNewDocument()
        addNode("Step FX", from: "Time", in: app)
        let card = app.descendants(matching: .any)["node.stepFX"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        let first = card.buttons["step.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 2))
        XCTAssertEqual(first.value as? String, "Pass")
        first.click()
        XCTAssertTrue(waitForValue("Stutter", of: first), "the click didn't change the step")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForValue("Pass", of: first), "undo didn't restore the step")
    }

    /// Owner request: exact values can be typed. Click a value, type, press Return; whole-number
    /// settings round what is typed.
    @MainActor
    func testTypingAnExactValue() {
        let app = launchWithNewDocument()
        addNode("Clock", from: "Modulation", in: app)
        let clock = app.descendants(matching: .any)["node.clock"].firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 2))
        select(clock, titled: "Clock")
        let bpm = app.descendants(matching: .any)["inspector"].firstMatch.textFields["value.bpm"]
        XCTAssertTrue(bpm.waitForExistence(timeout: 2))
        bpm.click()
        bpm.typeKey("a", modifierFlags: .command)
        bpm.typeText("140.5\r")
        XCTAssertTrue(waitForValue("140.5", of: bpm), "BPM didn't take the typed value")

        addNode("Step FX", from: "Time", in: app)
        let stepFX = app.descendants(matching: .any)["node.stepFX"].firstMatch
        XCTAssertTrue(stepFX.waitForExistence(timeout: 2))
        select(stepFX, titled: "Step FX")
        let steps = app.descendants(matching: .any)["inspector"].firstMatch.textFields["value.steps"]
        XCTAssertTrue(steps.waitForExistence(timeout: 2))
        steps.click()
        steps.typeKey("a", modifierFlags: .command)
        steps.typeText("7.6\r")
        XCTAssertTrue(waitForValue("8", of: steps), "Steps didn't round the typed value")
    }

    /// Roadmap #28: BAKE › Settings opens with ⌘, and its switches work. (The UI test shares the app's
    /// real settings, so it puts the switch back.)
    @MainActor
    func testSettingsOpenAndTheirSwitchesFlip() {
        let app = launchWithNewDocument()
        app.typeKey(",", modifierFlags: .command)
        let animate = app.descendants(matching: .any)["settings.animateCards"].firstMatch
        XCTAssertTrue(animate.waitForExistence(timeout: 3), "Settings didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["settings.embedWorkflow"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["settings.outputDevice"].firstMatch.exists)
        let before = animate.value as? Int
        animate.click()
        let deadline = Date().addingTimeInterval(2)
        while (animate.value as? Int) == before, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertNotEqual(animate.value as? Int, before, "the switch didn't flip")
        animate.click()
    }

    /// Owner report: modulation gave no feedback. Ticking a parameter (+ Mod ▸ Wire on Canvas) puts a lane under its
    /// control, before any bake, showing where the modulation can take it.
    @MainActor
    func testTickingAParameterShowsItsModulationLane() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        XCTAssertFalse(card.descendants(matching: .any)["modulation.cutoff"].exists)
        select(card, titled: "Filters")
        openAddModulation("cutoff", in: app)
        app.menuItems["Wire on Canvas"].firstMatch.click()
        let lane = app.descendants(matching: .any)["inspector"].firstMatch.descendants(matching: .any)["modulation.cutoff"]
        XCTAssertTrue(lane.waitForExistence(timeout: 2), "no modulation lane under Cutoff")
        XCTAssertTrue(lane.label.contains("can reach"), "lane says \(lane.label)")
    }

    private func waitForValue(_ value: String, of element: XCUIElement) -> Bool {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if element.value as? String == value { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    /// Product-owner report: settings on Page 2 of every node did nothing (now in the Inspector).
    @MainActor
    func testSettingsChangeInTheInspector() {
        let app = launchWithNewDocument()
        addNode("Flanger", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.flanger"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Flanger")
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let polarity = inspector.descendants(matching: .any)["row.feedbackPolarity"].popUpButtons.firstMatch
        XCTAssertTrue(polarity.waitForExistence(timeout: 2))
        polarity.click()
        app.menuItems["Negative"].firstMatch.click()
        XCTAssertEqual(polarity.value as? String, "Negative", "picker did not change")

        let damping = inspector.sliders["HF Damping"].firstMatch
        XCTAssertLessThan(damping.normalizedSliderPosition, 0.5)
        damping.adjust(toNormalizedSliderPosition: 0.9)
        XCTAssertGreaterThan(damping.normalizedSliderPosition, 0.8, "slider did not change")
    }

    /// V2 (2c): modulate from the Inspector with no wire. New LFO, Trim, its own Rate, unlink, undo.
    @MainActor
    func testModulatingFromTheInspector() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        openAddModulation("cutoff", in: app)
        let lfo = newModulatorItem("LFO", in: app)
        XCTAssertTrue(lfo.waitForExistence(timeout: 2), "no LFO under New Modulator")
        lfo.click()

        let source = inspector.descendants(matching: .any)["modulator.cutoff"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 2), "Cutoff doesn't name its modulator")
        XCTAssertEqual(source.label, "LFO 1")
        XCTAssertTrue(inspector.sliders["trim.cutoff"].exists, "no Trim slider")
        XCTAssertFalse(app.descendants(matching: .any)["pin.mod.cutoff"].exists, "a modulator-driven pin showed on the card")

        source.click()
        let name = inspector.textFields["modulatorName"]
        XCTAssertTrue(name.waitForExistence(timeout: 2), "the modulator view didn't open")
        XCTAssertEqual(name.value as? String, "LFO 1")
        let rate = inspector.sliders["Rate"].firstMatch
        XCTAssertTrue(rate.exists, "the LFO's Rate isn't in the modulator view")
        let before = rate.normalizedSliderPosition
        rate.adjust(toNormalizedSliderPosition: before < 0.5 ? 0.9 : 0.1)
        XCTAssertNotEqual(rate.normalizedSliderPosition, before, accuracy: 0.05, "Rate didn't change")
        XCTAssertTrue(inspector.descendants(matching: .any)["target.cutoff"].exists, "Targets doesn't list Cutoff")
        inspector.buttons["inspectorBack"].click()

        XCTAssertTrue(source.waitForExistence(timeout: 2), "Back didn't return to Filters")
        inspector.buttons["unlink.cutoff"].click()
        XCTAssertTrue(source.waitForNonExistence(timeout: 2), "unlink left the modulator on Cutoff")
        XCTAssertFalse(app.descendants(matching: .any)["pin.mod.cutoff"].exists, "unlink left an empty pin")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(source.waitForExistence(timeout: 2), "undo didn't restore the modulator")
    }

    /// V2 (2d): + in the Dock adds an unassigned modulator and inspects it; clicking its diamond comes back to it.
    @MainActor
    func testTheDockAddsAndInspectsModulators() {
        let app = launchWithNewDocument()
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 2), "no Dock")
        dock.descendants(matching: .any)["addModulator"].firstMatch.click()
        let lfo = newModulatorItem("LFO", in: app)
        XCTAssertTrue(lfo.waitForExistence(timeout: 2))
        lfo.click()

        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let name = inspector.textFields["modulatorName"]
        XCTAssertTrue(name.waitForExistence(timeout: 2), "the new modulator isn't inspected")
        XCTAssertEqual(name.value as? String, "LFO 1")
        let diamond = dock.buttons["LFO 1"].firstMatch
        XCTAssertTrue(diamond.exists, "no LFO 1 diamond")

        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        XCTAssertTrue(name.waitForNonExistence(timeout: 2), "selecting a card should leave the modulator view")
        diamond.click()
        XCTAssertTrue(name.waitForExistence(timeout: 2), "clicking the diamond didn't inspect it")
    }

    /// V2 (2d): drag a diamond onto Cutoff's Inspector row to assign it.
    @MainActor
    func testDraggingADiamondOntoARowAssignsIt() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        dock.descendants(matching: .any)["addModulator"].firstMatch.click()
        let random = newModulatorItem("Random", in: app)
        XCTAssertTrue(random.waitForExistence(timeout: 2))
        random.click()
        select(card, titled: "Filters")

        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let row = inspector.descendants(matching: .any)["row.cutoff"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        dock.buttons["Random 1"].firstMatch.press(forDuration: 0.5, thenDragTo: row)
        let source = inspector.descendants(matching: .any)["modulator.cutoff"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 3), "the drop didn't assign Random 1 to Cutoff")
        XCTAssertEqual(source.label, "Random 1")
    }

    /// V2 (2d): modulators belong to the patch; the Dock hides inside a custom node.
    @MainActor
    func testTheDockHidesInsideACustomNode() {
        let app = launchWithNewDocument()
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 2))
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        app.typeKey("g", modifierFlags: [.command])
        let custom = app.descendants(matching: .any)["node.custom"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 2), "grouping didn't make a custom node")
        custom.staticTexts.firstMatch.doubleClick()
        XCTAssertTrue(dock.waitForNonExistence(timeout: 2), "the Dock shows inside a custom node")
    }

    /// 2e-2: a follower added with Filters selected taps Filters; dragging it onto Filters' Cutoff would loop and
    /// is refused, until the tap is moved to Audio.
    @MainActor
    func testATapRefusesALoopUntilItIsMoved() {
        let app = launchWithNewDocument()
        addNode("Audio", from: "In & Out", in: app)
        let audio = app.descendants(matching: .any)["node.audio"].firstMatch
        XCTAssertTrue(audio.waitForExistence(timeout: 2))
        addNode("Filters", from: "Effects", in: app)
        let filters = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 2))
        let from = audio.descendants(matching: .any)["pin.out"].firstMatch
        let into = filters.descendants(matching: .any)["pin.in"].firstMatch
        XCTAssertTrue(from.waitForExistence(timeout: 2) && into.exists, "no pins to wire")
        from.press(forDuration: 0.3, thenDragTo: into)

        // 1. New Modulator ▸ Envelope Follower with Filters selected taps Filters.
        select(filters, titled: "Filters")
        let diamond = addModulator("Envelope Follower", named: "Envelope Follower 1", in: app)
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let tap = inspector.descendants(matching: .any)["tap.in1"].firstMatch
        XCTAssertTrue(tap.waitForExistence(timeout: 2), "the follower has no Tap row")
        XCTAssertTrue(waitForValue("Filters", of: tap), "the tap isn't the selected card")

        // 2. Driving Filters' Cutoff from it would loop: the drop is refused.
        select(filters, titled: "Filters")
        let row = inspector.descendants(matching: .any)["row.cutoff"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        diamond.press(forDuration: 0.5, thenDragTo: row)
        let source = inspector.descendants(matching: .any)["modulator.cutoff"].firstMatch
        XCTAssertFalse(source.waitForExistence(timeout: 2), "a looping drop was accepted")

        // 3. Tap Audio instead, and the same drop is taken.
        diamond.click()
        XCTAssertTrue(tap.waitForExistence(timeout: 2))
        tap.click()
        let audioChoice = app.menuItems["Audio"].firstMatch
        XCTAssertTrue(audioChoice.waitForExistence(timeout: 2), "Audio isn't offered as a tap")
        audioChoice.click()
        XCTAssertTrue(waitForValue("Audio", of: tap), "the tap didn't move to Audio")
        select(filters, titled: "Filters")
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        diamond.press(forDuration: 0.5, thenDragTo: row)
        XCTAssertTrue(source.waitForExistence(timeout: 3), "the drop wasn't taken once the loop was gone")
        XCTAssertEqual(source.label, "Envelope Follower 1")
    }

    /// Adds a quick modulator from the Dock's + ▸ New Modulator, and returns its diamond.
    @MainActor
    private func addModulator(_ title: String, named name: String, in app: XCUIApplication) -> XCUIElement {
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 2), "no Dock")
        dock.descendants(matching: .any)["addModulator"].firstMatch.click()
        let item = newModulatorItem(title, in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 2))
        item.click()
        let diamond = dock.buttons[name].firstMatch
        XCTAssertTrue(diamond.waitForExistence(timeout: 2), "no \(name) diamond")
        return diamond
    }

    /// 2e-1: double-clicking a diamond opens its rig in the Studio; Done comes back to the patch.
    @MainActor
    func testDoubleClickingADiamondOpensTheStudio() {
        let app = launchWithNewDocument()
        let diamond = addModulator("LFO", named: "LFO 1", in: app)
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        diamond.doubleClick()
        XCTAssertTrue(app.staticTexts["— Modulator"].waitForExistence(timeout: 2), "the Studio didn't open")
        XCTAssertTrue(dock.waitForNonExistence(timeout: 2), "the Dock shows in the Studio")
        XCTAssertTrue(app.descendants(matching: .any)["node.lfo"].firstMatch.exists, "the rig's LFO isn't on the canvas")
        app.buttons["studioDone"].firstMatch.click()
        XCTAssertTrue(dock.waitForExistence(timeout: 2), "Done didn't come back to the patch")
        XCTAssertFalse(app.descendants(matching: .any)["node.lfo"].firstMatch.exists)
    }

    /// 2e-1: wire a second output in the Studio, pick it on the diamond, and drag it onto a control.
    @MainActor
    func testASecondOutputCanBeChosenAndDragged() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let filters = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 2))
        let diamond = addModulator("LFO", named: "LFO 1", in: app)
        let editRig = app.descendants(matching: .any)["inspector"].firstMatch.buttons["editRig"]
        XCTAssertTrue(editRig.waitForExistence(timeout: 2), "no Edit Rig in the modulator view")
        editRig.click()
        XCTAssertTrue(app.staticTexts["— Modulator"].waitForExistence(timeout: 2), "the Studio didn't open")

        // Inside: add Math and wire it onto the Outputs card's spare pin, which makes a second output.
        addNode("Math", from: "Modulation", in: app)
        let math = app.descendants(matching: .any)["node.math"].firstMatch
        XCTAssertTrue(math.waitForExistence(timeout: 2))
        let outputs = app.descendants(matching: .any)["node.customOutput"].firstMatch
        let spare = outputs.descendants(matching: .any)["pin.out2"].firstMatch
        XCTAssertTrue(spare.waitForExistence(timeout: 2), "the Outputs card has no spare pin")
        math.descendants(matching: .any)["pin.out"].firstMatch.press(forDuration: 0.3, thenDragTo: spare)
        XCTAssertTrue(outputs.descendants(matching: .any)["pin.out3"].firstMatch.waitForExistence(timeout: 2),
                      "wiring the spare pin didn't add an output")
        app.buttons["studioDone"].firstMatch.click()

        // Pick the second output on the diamond, then drag it onto Filters' Cutoff row.
        XCTAssertTrue(diamond.waitForExistence(timeout: 2))
        diamond.click()
        let second = app.descendants(matching: .any)["modOutput.out2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 2), "no output labels popped up")
        second.click()
        XCTAssertTrue(second.waitForNonExistence(timeout: 2))
        select(filters, titled: "Filters")
        let row = app.descendants(matching: .any)["inspector"].firstMatch.descendants(matching: .any)["row.cutoff"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        diamond.press(forDuration: 0.5, thenDragTo: row)
        let link = app.descendants(matching: .any)["inspector"].firstMatch.descendants(matching: .any)["modulator.cutoff"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 3), "the drop didn't assign Cutoff")
        XCTAssertTrue(link.label.hasPrefix("LFO 1 › "), "the link doesn't name the output: \(link.label)")
        XCTAssertNotEqual(link.label, "LFO 1 › Out", "the drag carried the first output")
    }
}
