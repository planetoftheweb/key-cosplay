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
        let composerTests: [(String, () throws -> Void)] = [
            ("Native Enter-to-submit fixture", AppKitTests().noSubmitOrNavigation),
            ("Native same-field caret movement and selection", AppKitTests().caretOrSelectionMovedInOriginalView),
            ("Clipboard snapshot, races and later copy", AppKitTests().clipboardSnapshotAndRaces),
            ("AppKit multiline replay with the Brave setter policy", AppKitTests().browserValueReplay),
            ("AppKit guarded take and replay", AppKitTests().rewindAppKit),
            ("Same-length edits at the AppKit write boundary", AppKitTests().sameLengthEditBeforeWrite)
        ]
        var tests: [(String, () throws -> Void)] = [
            ("Missing or ambiguous AX selection", AppKitTests().inaccessibleOrMultipleSelectionsAreRefused),
            ("Distinct shortcut defaults", AppKitTests().shortcutsAreDistinct),
            ("Brave tree request requires a new Start and restores its flag", BraveFocusTests().coldStart),
            ("Early Brave retries keep the original deadline", BraveFocusTests().earlyRetryKeepsOriginalDeadline),
            ("Preparation expiry preserves a late retry warning", BraveFocusTests().lateRetryWarning),
            ("Brave deadline survives a delayed timer", BraveFocusTests().deadlineSurvivesDelayedTimer),
            ("Expired or cancelled captures cannot start", BraveFocusTests().invalidatedCaptureCannotStart),
            ("Brave flag and deadline rechecked at handoff", BraveFocusTests().rechecksPreparedFlagBeforeStarting),
            ("Menu cancellation during preparation and rewind", BraveFocusTests().menuCancellation),
            ("Brave retries require the same confirmed process", BraveFocusTests().refusesUnconfirmedRetries),
            ("Unconfirmed and preexisting Brave state", BraveFocusTests().refusesUnsupportedAndExistingState),
            ("Empty Brave area with ineffective selected-text writes", session.braveEmptyArea),
            ("Brave value preference limited to empty multiline areas", session.braveScope),
            ("Delayed Brave readback without duplicate writes", session.braveDelayedReadback),
            ("Brave missing caret after insertion and strict follow-up", session.braveMissingCaret),
            ("Missing caret outside verified Brave text", session.missingCaretLimits),
            ("Unverified Brave edits never retry or switch setters", session.braveFailedReadback),
            ("Workspace interruptions", BraveFocusTests().interruptionPolicy),
            ("Rewind while typing or paused", RewindTests().partialSentence),
            ("Rewind a Unicode sentence at a presenter wait", RewindTests().secondSentence),
            ("Whole-value rewind", RewindTests().wholeValue),
            ("Protected original selection and finished runs", RewindTests().unavailable),
            ("Changed field, text or caret before rewind", RewindTests().externalChanges),
            ("Rewind range changed before deletion", RewindTests().selectionRaces),
            ("Rewind with uncertain edits", RewindTests().unverifiedEdits),
            ("Delayed selection, deletion and explicit replay", RewindTests().delayedRewindAndReplay),
            ("Interrupted rewind ignores late effects", RewindTests().interruptedRewind),
            ("Pending rewind checks focus, text and caret", RewindTests().pendingRewindGuards),
            ("Rewind refuses normalized text or a moved checkpoint caret", RewindTests().wrongCheckpointAfterRemoval),
            ("Uncertain AX reply after mutation", RewindTests().errorAfterMutation),
            ("Timing defaults and bounds", TimingTests().defaultsAndBounds),
            ("Timing preferences", TimingTests().preferences),
            ("Speed, variation and punctuation", TimingTests().cadence),
            ("Average interval at 142 WPM with ±24% variation", TimingTests().variationAverage),
            ("Verification counts toward cadence without catch-up", session.verificationTiming),
            ("Uneven editor latency can bunch two visible characters", session.unevenVisibility),
            ("Word pauses in prose and code", TimingTests().wordPauses),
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
            ("Pending pause, resume and early Next", session.pendingPauseAndPresenterBoundary),
            ("Late results after cancel, focus loss or timeout", session.pendingStopsIgnoreLateResults),
            ("Caret and selection changes during pending writes", session.pendingSelectionChanges),
            ("Equivalent Unicode with the same caret", session.sameLengthNormalizationStops),
            ("No retries after uncertain writes", session.stopsOnSilentDropRejectionOrNormalization),
            ("Invalid content and fields", session.preflightsBeforeWriting),
            ("Result size before the first edit", session.preflightsResultSize),
            ("Bundled fonts load without registration", {
                let fonts = URL(fileURLWithPath: "Resources/Fonts", isDirectory: true)
                expect(InterfaceType(directory: fonts).ready)
            }),
            ("Empty field restriction", session.wholeValueUpdatesOnlyStartInAnEmptyField),
            ("Variable rate", session.timingIsVariableAndBounded)
        ]
        if !CommandLine.arguments.contains("--synthetic") {
            if CommandLine.arguments.contains("--pasteboard") {
                tests = [("Private macOS pasteboard integration", AppKitTests().privatePasteboardIntegration)]
            } else {
                tests = composerTests + tests
            }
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
