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
        let browser = BrowserTests()
        let composerTests: [(String, () throws -> Void)] = [
            ("Rehearsal first open, reopen, reset, select all and local paste", AppKitTests().rehearsalEditing),
            ("Native Enter-to-submit fixture", AppKitTests().noSubmitOrNavigation),
            ("Native same-field caret movement and selection", AppKitTests().caretOrSelectionMovedInOriginalView),
            ("Clipboard snapshot, races and later copy", AppKitTests().clipboardSnapshotAndRaces),
            ("AppKit multiline replay with whole-value updates", AppKitTests().wholeValueReplay),
            ("AppKit guarded take and replay", AppKitTests().rewindAppKit),
            ("Same-length edits at the AppKit write boundary", AppKitTests().sameLengthEditBeforeWrite)
        ]
        var tests: [(String, () throws -> Void)] = [
            ("Launch at Login follows system state", LoginItemTests().registration),
            ("Launch at Login approval and failure", LoginItemTests().approvalAndErrors),
            ("Missing or ambiguous AX selection", AppKitTests().inaccessibleOrMultipleSelectionsAreRefused),
            ("Sublime window refusal and standard text roles", AppKitTests().focusRoles),
            ("Type toggle, Presenter, Replay and focus", RewindTests().typeToggle),
            ("Saved primary shortcut, timing and in-memory draft", TimingTests().savedPrimaryAndDraft),
            ("Saved arrows and per-row Shift restore", TimingTests().savedArrowsAndRestore),
            ("Distinct shortcut defaults", AppKitTests().shortcutsAreDistinct),
            ("Start delivery, independent shortcut conflicts and held keys", AppKitTests().startDelivery),
            ("Foreground Brave request and one command", BraveFocusTests().foregroundRequest),
            ("Brave interruption during capture", BraveFocusTests().interruptedCapture),
            ("Foreground Brave request ownership", BraveFocusTests().foregroundOwnership),
            ("Grouped typing in a native field", session.groupedChat),
            ("Browser typing with drifting carets and whitespace", browser.types),
            ("Speed 900 and 1800 browser pacing, whitespace and focus loss", browser.fastTyping),
            ("Browser line breaks never travel alone", browser.lineBreaks),
            ("Browser placeholder, middle of text and selection", browser.insertionPoints),
            ("Browser stops without another keystroke", browser.stops),
            ("Browser rewind, in flight and in place", browser.rewind),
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
            ("Reviewed timing, punctuation lists and Presenter off pin", TimingTests().approvedDefaults),
            ("Timing defaults and bounds", TimingTests().defaultsAndBounds),
            ("Speed 25–1800 and original lower intervals", TimingTests().extendedSpeed),
            ("Maximum speed rehearsal, minimum gap, pin and reset", TimingTests().maximumSpeed),
            ("Immediate capture for all five shortcuts, conflicts, cancel, legacy and restore", TimingTests().shortcutPreferences),
            ("Fresh, saved and reset timing with Presenter preserved", TimingTests().savedTimingAndReset),
            ("Green timing pins, independent edits, replacement, reset and Presenter unpin", TimingTests().oneClickPins),
            ("Independent timing defaults, legacy values and relaunch", TimingTests().independentTimingPins),
            ("Pinned Presenter on and off survive experiments and timing reset", TimingTests().presenterPins),
            ("Invalid pins do not displace saved preferences or valid pins", TimingTests().invalidPins),
            ("Rehearsal Presenter waits, retakes and final whitespace", TimingTests().presenterRehearsal),
            ("Rehearsal Type toggle, live mode changes, Stop and reset", TimingTests().rehearsalToggles),
            ("Local rehearsal, current timing and literal whitespace", TimingTests().localRehearsal),
            ("Timing preferences", TimingTests().preferences),
            ("Speed, variation and punctuation", TimingTests().cadence),
            ("Average interval at Speed 142 with ±24% variation", TimingTests().variationAverage),
            ("Verification counts toward cadence without catch-up", session.verificationTiming),
            ("Uneven editor latency can bunch two visible characters", session.unevenVisibility),
            ("Extended variation, word pauses, verification gap and pinned limits", TimingTests().extendedRhythm),
            ("Word pauses in prose and code", TimingTests().wordPauses),
            ("Drag all five timing values in both directions, reverse and clamp", TimingTests().dragTimingValues),
            ("Punctuation pauses, groups, quoted clusters and custom marks", TimingTests().punctuationPauses),
            ("Punctuation slider, independent pin, reset and saved marks", TimingTests().punctuationSettings),
            ("Custom shorter pauses, mixed clusters and inactive marks", TimingTests().customShortMarks),
            ("Shorter marks persist independently of timing and active marks", TimingTests().shortMarkPreferences),
            ("Comma and semicolon reduction, bounds and selected marks", TimingTests().commaReduction),
            ("Saved long pauses, independent percentage pin and restore marks", TimingTests().commaPreferences),
            ("Verified typing rechecks focus after long punctuation pauses", session.longPunctuationDelay),
            ("Punctuation timing in local rehearsal and Presenter waits", TimingTests().punctuationRehearsal),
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
