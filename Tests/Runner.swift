import AppKit

// A tiny synchronous runner keeps AppKit on the main thread and needs only swiftc.
private var failures = 0

func expect(_ condition: Bool, file: StaticString = #fileID, line: UInt = #line) {
    if !condition {
        failures += 1
        print("  Failed at \(file):\(line)")
    }
}

func expect<T>(throws reason: StopReason, file: StaticString = #fileID, line: UInt = #line,
               _ body: () throws -> T) {
    do {
        _ = try body()
        expect(false, file: file, line: line)
    } catch {
        expect((error as? StopReason) == reason, file: file, line: line)
    }
}

@main struct TestRunner {
    static func main() {
        let plan = TypingPlanTests()
        let session = SessionTests()
        var tests: [(String, () throws -> Void)] = [
            ("Native Enter-to-submit fixture", AppKitTests().noSubmitOrNavigation),
            ("Native same-field caret movement and selection", AppKitTests().caretOrSelectionMovedInOriginalView),
            ("Missing or ambiguous AX selection", AppKitTests().inaccessibleOrMultipleSelectionsAreRefused),
            ("Clipboard snapshot, races and later copy", AppKitTests().clipboardSnapshotAndRaces),
            ("Distinct shortcut defaults", AppKitTests().shortcutsAreDistinct),
            ("Line endings and whitespace", plan.preservesWhitespaceAndNormalizesLineEndings),
            ("Rehearsal clip round trip", plan.manualRehearsalClip),
            ("Original Unicode scalars", plan.keepsGraphemesAndOriginalUnicodeScalars),
            ("Code and special characters", plan.preservesCodeAndSpecialCharacters),
            ("Sentence closers", plan.waitsAfterClosersAndKeepsEverySeparator),
            ("Decimals and abbreviations", plan.skipsCommonAbbreviationsAndDecimals),
            ("Multilingual punctuation", plan.recognizesMultilingualSentenceMarks),
            ("Snapshot and replacing a selection", session.snapshotIsIndependentOfLaterCopies),
            ("Explicit next sentence", session.noContinueIsBufferedOrConflatedWithResume),
            ("Pause, resume and cancel", session.pauseResumeAndCancelAreStable),
            ("Cancel during waits", session.cancelDuringPresenterWaitOrPause),
            ("App, window and field changes", session.changingAppWindowOrFieldStopsPermanently),
            ("Focus loss before and after insertion", session.checksFocusWhilePausedAndAfterInsertion),
            ("Focus notifications", session.focusLostNotificationBetweenTicksStopsImmediately),
            ("Caret and text changes", session.changingSelectionOrEditingStops),
            ("Caret movement at startup or a sentence break", session.caretMovedDuringStartupOrWait),
            ("Delayed readback", session.asyncReadbackDoesNotDuplicateAnEdit),
            ("No retries after uncertain writes", session.stopsOnSilentDropRejectionOrNormalization),
            ("Invalid content and fields", session.preflightsBeforeWriting),
            ("Empty field restriction", session.wholeValueUpdatesOnlyStartInAnEmptyField),
            ("Variable rate", session.timingIsVariableAndBounded)
        ]
        if CommandLine.arguments.contains("--pasteboard") {
            tests = [("Private macOS pasteboard integration", AppKitTests().privatePasteboardIntegration)]
        }
        for (name, test) in tests {
            let before = failures
            do { try test() } catch { failures += 1; print("  Unexpected error: \(error)") }
            print("\(before == failures ? "PASS" : "FAIL")  \(name)")
        }
        print("\(tests.count) tests, \(failures) failures")
        if failures > 0 { exit(1) }
    }
}
