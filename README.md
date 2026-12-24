# Key Cosplay

Copy your demo text, click where it should go, and press **⌃⌥⌘V**. Key Cosplay types one visible character at a time. When the menu bar says **Done**, take a look at the draft. **You decide when to send it.**

This first version is a silent, local macOS menu bar app. It has no network client, clipboard history, login item, or third-party dependencies.

## Set it up

1. If you're starting from a fresh checkout, run `make build` in the project folder first. Open `build/Key Cosplay.app` and look for the keyboard icon in the menu bar. There's no Dock window. The build also creates `build/Key Cosplay.zip` with the same app. Pick one copy to run.
2. **You need to enable Accessibility yourself.** Open System Settings → Privacy & Security → Accessibility. Add the copy of Key Cosplay you're running with the plus button and enable it. Quit and reopen the app if macOS hasn't picked up the change. The app only checks its existing access. It doesn't change permissions, require Input Monitoring, or need access for Terminal.
3. Click the keyboard icon to set the speed. The starting rate is **75 WPM**. The slider covers 25 to 180 WPM and works mid-run. Timing varies a little from character to character, with extra time for punctuation and line breaks. WPM is approximate.
4. Try the [offline rehearsal](Tests/Fixtures/chat.html) before recording. It's also available from **Open Offline Rehearsal** in the menu.

The build targets your Mac's processor and macOS 13 or later. It's signed locally, without a Developer ID or notarization. Moving or rebuilding it can mean you need to reselect the app in Accessibility. Speed and Presenter Mode are the only app preferences saved.

## Controls

Hold **Control + Option + Command** and tap one letter. The shortcuts work while your editor or composer has focus.

| Key | Menu command | What happens |
| --- | --- | --- |
| **V** | Type Clipboard | Capture the current text and destination. Pressing it again during a run does nothing. |
| **P** | Pause / Resume | Stop at the current position or resume a manual pause. |
| **N** | Next Sentence | Continue from a Presenter Mode wait. An early press doesn't carry over. |
| **X** | Cancel | End the run. Text already inserted stays put. |

These are physical US key positions. **Option + Command + T** stays available for the existing Keyboard Maestro macro. If a shortcut is already registered, the app reports the conflict and leaves the menu controls available. Resolve the conflict and reopen Key Cosplay for global shortcuts.

Turn on **Presenter Mode** before starting. The menu bar changes from a percentage to **Next** after a sentence. Explain what just happened, then press **⌃⌥⌘N**. A manual pause shows **Paused** instead. Switching the mode is disabled during a run.

## How it keeps the draft in place

- It reads the clipboard's plain text once and checks the clipboard version before and after reading. A change during startup stops the run. Later copies stay on your clipboard. Key Cosplay never clears, writes, pastes from, or restores the clipboard.
- It uses macOS Accessibility to edit the captured field directly. **It generates no keyboard events, including Return, Shift-Return, Tab, or a send shortcut.** Line endings CRLF and CR become LF. Blank lines, tabs, repeated spaces, code punctuation, and Unicode grapheme clusters are inserted literally. Multiline clips are refused in single-line fields.
- Where supported, the first edit replaces your current selection. If the field only supports setting its whole value, it must start empty. Each subsequent update in that mode writes only the verified draft plus the next character.
- It checks the app, window, focused field, full text, and selection before and after edits. It rechecks the caret just before writing and keeps checking during pauses. Clicking elsewhere **inside the same field**, selecting text, changing the text, or moving focus stops the run. A missing or ambiguous selection also stops it.
- A brief notice explains a stop. The reason stays in the menu. The app can wait briefly for an unchanged field to report the last edit, but never repeats an uncertain write. Check the partial draft before restarting. Starting again uses the full current clipboard.

## Rehearse without sending

Use [Demo.swift](Tests/Fixtures/Demo.swift) as a harmless sample. Open it as plain text in TextEdit and copy all of it. It contains two spaces after “First”, two sentences, a blank line, a real tab before `print`, an accented character, an emoji, a dollar sign, and a final line break.

### Native editor

1. In TextEdit, open a new document and choose **Format → Make Plain Text** if needed. Turn on Presenter Mode and start with **⌃⌥⌘V**.
2. Expect a wait after the first period. Press **⌃⌥⌘N** for the question, then again for the code. Check the blank line, tab, double spaces and final newline. Paste normally into a separate scratch document after **Done** to compare.
3. Try again at 25 WPM with Presenter Mode off. Pause with **⌃⌥⌘P**, wait, resume with the same shortcut, then cancel with **⌃⌥⌘X**. The prefix should remain and no more text should appear.
4. Start in an empty document. After a few characters, click earlier in the same line. Expect **Stopped** with no remainder at the new caret. Repeat with a selection, then switch to another window or app mid-run. The new destination should stay untouched.

### Offline composer, then a chatbot draft

1. Open the offline rehearsal from the menu. Start in the empty **Text area**. Check the visible whitespace, including two consecutive line breaks and a tab. **Would send** and **Tab keys** should both stay at zero. The page has no submission route.
2. Clear both fields, start again, then click **Contenteditable** partway through. Confirm the second field stays empty. Try a separate run in that field. A visible refusal means the browser didn't provide the required editing or verification support.
3. For an actual chatbot, use an empty, unsent draft and the same harmless sample. Keep the send button and Return untouched. Check that the draft stays in the composer, inspect the line breaks, then clear the draft manually. If the app stops, inspect the partial draft and clear it before retrying. Some sites sync drafts while you type.

## Limits worth knowing

Support depends on what each app exposes through Accessibility. A standard text area is the best starting point. Password fields, multiple selections, unreadable carets, custom code editors, canvas controls, and some browser composers may be refused. A web app may expose text visually without updating its internal draft model. If a field rewrites whitespace, autocorrects, normalizes Unicode, moves the caret, or rejects an edit, the run can stop partway through.

The checks and the write are separate macOS calls. A change in that small interval can affect one in-flight character. The app always writes to the original field and stops on a mismatch. It can't prevent another app from acting on text changes itself. Avoid destinations that run commands or send on content changes alone.

Presenter boundaries are punctuation heuristics. They handle common abbreviations, decimals, closing quotes, and several writing systems. Unusual abbreviations or code can still cause an extra or missed pause. A bare line break doesn't request a presenter pause.

The app reads the target's full plain text in memory for verification. Clips over 256 KiB, target text over 1 MiB, and unsupported control characters are refused. Large documents or slow Accessibility responses reduce the effective speed. No clip or draft is logged or saved by Key Cosplay.

## Build and test locally

From this folder, use the installed Apple Command Line Tools. No package downloads or Xcode project are needed.

```sh
make build
make test
make test-pasteboard
```

- `make build` compiles Swift with AppKit, ApplicationServices and Carbon, draws the icon locally, checks the staged signature, and writes the app and ZIP under `build/`. The staging directory is temporary. Synced folders can add Finder metadata that affects strict signature verification, so the ZIP is created before the app is copied here.
- `make run` opens the existing build, building it first if absent. Quit the running copy before rebuilding.
- `make test` runs the in-process suite. It uses real AppKit text views and an in-memory pasteboard item with two formats. A composer counts Return as a send attempt and Tab as navigation. Tests verify both counters work, then require zero attempts and exact output from both literal insertion methods. No global shortcuts or cross-app permissions are used.
- `make test-pasteboard` separately checks a unique private macOS pasteboard, including mixed formats and a later copy. It never uses your general clipboard. It requires a working pasteboard service and reports setup failures. `make check` runs both suites.

These automated checks do not establish compatibility with a particular editor, browser, or chatbot. Run the rehearsal above on the Mac and in the app you'll record.
