# Key Cosplay

Copy your demo text, click where it should go and press **⌃⌥⌘V**. Key Cosplay types in small groups. For example, you’ll see “Ch” and then “Chat.” When the menu bar says **Done**, review the draft. **You decide when to send it.**

**Key Cosplay never presses Return, Option-Return, Tab or a send shortcut.** Native apps get text through Accessibility. Chromium browsers and Electron apps get it as keyboard text events that name no key. Rewind there uses one Backspace on the take it just selected and checked. You handle Send.

Use harmless demo text. Key Cosplay reads the whole destination field to check where each edit belongs. See [what the app can see and store](PRIVACY.md) before granting Accessibility access.

## Set it up

1. On macOS 13 or later, run `make build` with Apple's Command Line Tools installed. No package downloads are needed.
2. Open `build/Key Cosplay.app` and look for the keyboard in the menu bar. There's no Dock window. Run only one copy.
3. **Enable Accessibility yourself** in System Settings → Privacy & Security → Accessibility. Use **+** to add the copy you're running. Quit and reopen it if needed. The app doesn't grant permissions or require Input Monitoring.

The build targets your Mac's processor. It's signed locally without a Developer ID or notarization. This signature doesn't identify a publisher. Only grant access to a build you trust. Moving or rebuilding it may require reselecting the app in Accessibility.

If you already have Key Cosplay installed, run `Scripts/build --preview` to create a separately named copy in `~/Key Cosplay Builds/`. Each preview has a build tag, its own bundle ID and separate preferences. Quit the other copy first. Add the exact preview name in Accessibility, leaving the original entry alone. Open the keyboard menu and check for **Accessibility granted** before rehearsing. The menu checks the running copy without prompting or reading a field.

## Controls

Keep the caret in the target. Hold **Control + Option + Command** and tap a key, or use the menu.

| Key | Command | Action |
| --- | --- | --- |
| **V** | Type Clipboard | Capture the clipboard and field. Ignored during a run. |
| **P** | Pause / Resume | Pause typing or resume a manual pause. |
| **→** or **N** | Next Sentence / Replay Take | Continue from **Next** or **Replay**. Early presses don't carry over. |
| **←** | Rewind Take | Remove the verified part of the current sentence and wait for replay. |
| **X** | Cancel | End the run and leave the draft as it stands. |

Plain arrows still move the caret, which can stop typing. Letter shortcuts use physical US key positions. **⌥⌘T** stays available for Keyboard Maestro.

Each shortcut registers independently. If a shortcut is in use, use its menu command. For example, if Cancel is unavailable on the keyboard, choose **Cancel** from the menu.

If nothing happens, open the keyboard menu. **Accessibility granted** and **⌃⌥⌘V registered** are separate checks. The **received** count goes up once per distinct global Type press since launch, even if a field check stops the run. A held key can't start a second run. Menu clicks don't count. If the count stays unchanged, confirm the draft is unchanged and the app is idle, focus the intended field and choose **Type Clipboard** from the menu.

### Presenter Mode and retakes

Turn on **Presenter Mode** between runs. It's off by default. When **Next** appears after a sentence, explain what you just typed. Press **⌃⌥⌘→** when you're ready. The final sentence goes straight to **Done**.

Rewind works while typing, paused or waiting at **Next**. Even with Presenter Mode off, it only removes the current take, including leading whitespace. At **Replay**, press **⌃⌥⌘→** to repeat it. You can't rewind into earlier sentences or after a run ends.

Start with a single caret. Rewind stops if the take replaced a selection, has no verified text yet, still has a forward edit pending or can't be safely removed. If **Checking** appears, keep the caret in place. Only Cancel is available while Key Cosplay verifies the rewind. Wait for **Replay** before pressing **⌃⌥⌘→**. Early presses don't carry over.

Punctuation guides sentence breaks. Unusual abbreviations and code can fool the detector. A blank line alone won't pause a take. Tags such as `[[pause]]` are ordinary text in this version.

## Typing Settings

Open **Typing Settings…** from the menu bar. Click **Try it** to preview a built-in sample without reading your clipboard. Adjust timing mid-run without taking focus from your editor. **Reset timing** restores all three defaults.

| Setting | Range | Default |
| --- | --- | --- |
| Typing speed | 25 to 180 WPM | 75 WPM |
| Timing variation | 0 to ±60% | ±24% |
| Word pause | 0 to 600 ms in 5 ms steps | 0 ms |

WPM assumes five characters per word. Each group contains up to two characters. A group ends early at a sentence break, before a gap between words or at the end of the clip. At 142 WPM, two ordinary letters get about 169 ms together. With ±24% variation, that ranges from 128 to 210 ms and averages the same 169 ms. Punctuation and line breaks get extra time. Word pause adds time once before each stretch of whitespace.

Key Cosplay counts verification time toward each group’s delay. It leaves at least 10 ms before the next group and doesn’t carry a missed deadline into later steps. If the editor takes a while to show one group and displays the next right away, they can appear close together. Slow fields can still lower the rate. The 200 ms startup delay matters more on a short clip.

Settings and the offline rehearsal follow the Mac's light or dark appearance. They share the app's [Jade 09b artwork](Resources/Jade.png). Hubot Sans, Mona Sans and Source Code Pro load from the app without system-wide installation. See [font licenses](Resources/Fonts/).

## Rehearse without sending

Copy all of [Demo.swift](Tests/Fixtures/Demo.swift) as plain text.

### TextEdit

1. Open a new plain text document. Enable Presenter Mode and press **⌃⌥⌘V**. Expect **Next** after the first period.
2. Press **⌃⌥⌘→** for the question, then **⌃⌥⌘←**. Only the question and its leading space should disappear. At **Replay**, press **⌃⌥⌘→** to repeat it. Press again at **Next** for the code. Check the double spaces, blank line, tab, emoji and final newline. A browser run leaves the final newline off.
3. Turn Presenter Mode off. Put the caret between two words in a new document and start a slow run. Press **⌃⌥⌘←** partway through the first sentence. Both original words should remain intact. Replay with **⌃⌥⌘→**, pause and resume with **⌃⌥⌘P**, then cancel with **⌃⌥⌘X**. The typed prefix should remain.
4. On separate runs, move the caret, select text or switch apps. Expect **Stopped** and no remaining text at the new location.

### Browser and chatbot

1. Choose **Open Offline Rehearsal…** or open [chat.html](Tests/Fixtures/chat.html). Start in **Text area**. Check **Visible whitespace**. **Would send** and **Tab keys** should stay at zero.
2. **In Brave**, focus an empty field and choose **Type Clipboard** once. Key Cosplay requests Brave’s accessibility tree when Brave comes to the front. Only your command captures a field. If Brave still can’t identify the field, the command stops with an error. Moving the caret later won’t start typing.
3. Click **Reset both**, start again and switch to **Contenteditable** mid-run. The second field should stay empty. Try it separately.
4. In a chatbot, use an empty draft and harmless text. Leave Return, Option-Return and Send untouched. Check the line breaks, then clear the draft manually. Sites may sync drafts. Avoid destinations that act on text changes alone.

## Privacy and limits

Key Cosplay runs locally and silently. It saves timing and Presenter Mode preferences. It snapshots plain text once per run and never writes to your clipboard. Later copies stay intact. It reads the target's full text in memory for verification. It doesn't log, save or transmit clips or drafts.

CRLF and CR become LF. Tabs, blank lines, spaces and punctuation stay literal. The first edit can replace a selection. Native fields that only accept whole-value updates must start empty.

### Chromium browsers and Electron apps

Brave, Chrome and Electron composers don't work with Accessibility writes. Chromium accepts a selected-text write without inserting anything. A whole-value write to a contenteditable puts the caret back at the start and sends the page no input event. Key Cosplay types into these fields with keyboard text events instead.

- It checks the app, window, field, visible characters and caret before each group, posts the group once to that process, then waits up to about a second for it to appear. It never repeats a group or moves the caret.
- It compares visible characters in order. **It doesn't verify whitespace**, because browsers report nonbreaking spaces, collapsed blank lines and shifted caret positions for correct text.
- A line break always travels with the next visible character. In ProseMirror, the editor behind many chat composers, a break followed only by a space or tab triggers Enter, which can send. Clips are refused before anything is typed if a line is indented by more than one space or tab, an indented line follows a blank one, a line starts with an invisible character or there are two or more blank lines in a row. So is an emoji sequence longer than two UTF-16 units at the start of a line. A trailing line break is left off.
- Rewind works when the browser's reported range contains exactly the typed take. In a rich editor, that usually means the first line. Otherwise the run stops without deleting anything.
- Editors that rewrite text as you type, such as turning "- " into a bullet or swapping in smart quotes, can stop the run.

A browser may expose a rich editor as a text area. Only the reported plain text and selection can be verified.

In native apps, Key Cosplay verifies the original app, window, field, exact text and selection around edits and during pauses. Rewind checks the text again after selecting the take and immediately before deleting it. Even a replacement of the same length with the same selection will stop the run if the change is visible at that check.

macOS checks and writes are separate calls. A change after the final read or a stale reply from an editor can still affect one insertion or a whole rewind. A failed rewind can leave the take selected. **An edit can still arrive after a timeout, communication failure or cancellation.** Wait for the field to settle and inspect the draft and selection before restarting. A fresh Start types from the beginning of the current clipboard and can duplicate text.

The app stops if it can't read the text or verify a single caret or selection. It refuses fields marked secure or protected by Accessibility. Custom editors may omit that information. Never use real credentials. Unsupported controls, multiline clips in single-line fields, clips over 256 KiB and fields over 1 MiB before or after the planned edit are refused. Sizes are measured in UTF-8 bytes.

Editors may rewrite whitespace. The browser engine was tested inside a real Chromium 156 process with this rehearsal page, a plain contenteditable and ProseMirror. In Brave, a live run typed “Chat” into the offline contenteditable with zero send or Tab events. Longer clips, Rewind and real chatbots still need live checks. Rehearse in the actual destination with harmless text before recording.

## Local checks

- `make build` signs the app locally and verifies the staged copy strictly before creating `build/Key Cosplay.zip`. A synced folder may add Finder metadata to `build/Key Cosplay.app` that fails strict verification. The ZIP preserves the clean build. `make run` opens the existing build or builds it if absent.
- `Scripts/test --synthetic` runs the checks without creating a native composer or accessing a pasteboard. It includes a simulated browser field with late text, drifting carets and placeholders.
- `make test` checks sentence breaks, timing, focus, clipboard handling, Brave preparation, pause, cancel and rewind. An AppKit composer counts Return as a send attempt and Tab as navigation. Both insertion methods must preserve text with zero attempts. A regression replaces two letters while keeping the selection unchanged just before typing or rewinding. The replacement must survive and the run must stop.
- The same suite simulates a late selection or deletion, a communication error after a change, controls and focus loss during pending edits, and an interruption during Brave startup. It also checks that equivalent Unicode spellings with different bytes stop typing and rewind even when the caret stays put.
- `make test-pasteboard` needs a working macOS pasteboard service. It uses a unique private pasteboard and leaves the general clipboard alone. `make check` runs both suites.
- After building, use `make test-rehearsal` in a macOS desktop session. It checks both offline fields in five offscreen WebKit windows and saves images in `build/Previews/`. Simulated Return and Option-Return events must be blocked and counted in this fixture. This test says nothing about shortcuts in a live chatbot.

The tests don't register global shortcuts or type into other apps.

## Artwork and licenses

[Jade 09b](Resources/Jade.png) is the master for the app icon, settings and rehearsal. To render a separate copy from the [drawing source](Scripts/draw-jade.swift), run `swift Scripts/draw-jade.swift` from the project root. It writes `build/Jade.png`.

Key Cosplay’s original code, documentation and artwork are available under the [MIT license](LICENSE). The bundled fonts retain their [separate licenses and notices](THIRD_PARTY_NOTICES.md).
