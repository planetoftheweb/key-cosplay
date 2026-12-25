<img src="Resources/Jade.png" width="128" alt="Jade, the Key Cosplay samurai with a keyboard mask">

# Key Cosplay

[Try the interactive demo](https://raybo.org/key-cosplay/) · [Request a feature](https://github.com/planetoftheweb/key-cosplay/issues/new?title=Feature%20request%3A%20)

Recording a coding demo? Copy your script, click where it should go and press **⌥⌘T**. Key Cosplay types a few characters at a time. Press the same shortcut to pause while you explain a line, then press it again to keep going.

**[Download Key Cosplay 0.1.2](https://github.com/planetoftheweb/key-cosplay/releases/download/v0.1.2/Key-Cosplay-0.1.2-macOS-arm64.zip)** · Apple silicon · macOS 13 or later · [Release notes and checksum](https://github.com/planetoftheweb/key-cosplay/releases/tag/v0.1.2)

<p>
  <img src="docs/screenshots/typing-settings.png" width="35%" alt="Typing Settings with the five default timing values pinned in green">
  <img src="docs/screenshots/try-it.png" width="62%" alt="Try it in light mode with a local coding demo paused at the first sentence in Presenter mode">
</p>

Start in **Try it…** in the helmet menu. Choose **Use sample**, turn on **Presenter mode** and click **Play**. After the first sentence, click **Next Sentence** when you’re ready. You can try this without granting Accessibility access.

**Key Cosplay never presses Return, Option-Return, Tab or a send shortcut.** Native apps get text through Accessibility. Chromium browsers and Electron apps get it as keyboard text events that name no key. Rewind there uses one Backspace on the take it just selected and checked. You handle Send.

Use harmless demo text. Key Cosplay reads the whole destination field to check where each edit belongs. See [what the app can see and store](PRIVACY.md) before granting Accessibility access.

## Set it up

1. Download the ZIP above and expand it. Quit older copies, move **Key Cosplay.app** to Applications and open it. Look for the samurai helmet in the menu bar. There’s no Dock window.
2. For typing in other apps, open **System Settings → Privacy & Security → Accessibility**. Use **+** to add the copy in Applications and enable it. Key Cosplay doesn’t require Input Monitoring.
3. Open **Status** in the helmet menu and check for **Accessibility granted**. If it still says **Accessibility not granted** after an update, quit Key Cosplay, remove its old entry, add the current copy and reopen it. Leave other apps’ permissions alone.

The download is locally signed without a Developer ID or Apple notarization. macOS may block it. Only grant access to a build you trust. The [release](https://github.com/planetoftheweb/key-cosplay/releases/tag/v0.1.2) includes `SHA256SUMS.txt`. To check the ZIP, put both files in the same folder and run `shasum -a 256 -c SHA256SUMS.txt` there.

### Build from source

With Apple’s Command Line Tools installed, run `make build` on macOS 13 or later. This builds `build/Key Cosplay.app` and a ZIP for your Mac’s processor without downloading packages. Run only one copy at a time.

If you already have Key Cosplay installed, run `Scripts/build --preview` to create a separately named copy in `~/Key Cosplay Builds/`. Each preview has a build tag, its own bundle ID and separate preferences. Quit the other copy first. Add the exact preview name in Accessibility, leaving the original entry alone. Open **Status** in the Key Cosplay menu and check for **Accessibility granted** before rehearsing. The menu checks the running copy without prompting or reading a field.

## Controls

Keep the caret in the target. By default, press **Option + Command + T** to type. Press the same keys again to pause, then once more to resume. The helmet menu shows playback commands as they become available. Choose **Try it…** to rehearse or **Typing Settings…** to change your pace.

| Key | Command | Action |
| --- | --- | --- |
| **⌥⌘T** | Type Clipboard | Start, pause or resume the same run. Only Next advances a Presenter wait or Replay. |
| **⌃⌥⌘P** | Pause / Resume | Pause typing or resume a manual pause. |
| **⌥⇧⌘→** | Next Sentence / Replay Take | Continue from **Next** or **Replay**. Early presses don't carry over. |
| **⌥⇧⌘←** | Rewind Take | Remove the verified part of the current sentence and wait for replay. |
| **⌥⌘.** | Cancel | End the run and leave the draft as it stands. |

<img src="docs/screenshots/shortcuts.png" width="520" alt="Shortcut editor showing the five factory bindings and individual Restore buttons">

Open **Typing Settings → Shortcuts** between runs. Click any of the five shortcuts and press your combination. A valid shortcut saves immediately. If you see an error, the previous shortcut stays in place. Try another combination or use **Esc** or **Cancel** to stop recording. **Restore** returns that row to its default. Your saved primary Next shortcut also controls Replay. The old alternate is ignored. Saved arrows keep their modifiers. Choose **Restore** on each arrow row to use the new Shift defaults.

Use Control, Option or Command with a key, optionally adding Shift. F1 through F20 can also work alone. Labels follow physical US key positions. Plain arrows, Return, Enter, Tab, Escape and common editing commands like ⌘V are reserved. macOS or another app may intercept a shortcut before the recorder sees it. If registration fails, your old binding stays in place.

Each shortcut registers independently. A global binding can override an app’s menu command. Check for competing macros before using a typing shortcut. If a shortcut is in use, use its menu command. For example, if Cancel is unavailable on the keyboard, choose **Cancel** from the menu.

If a field check stops typing, a warning triangle replaces the samurai for six seconds. Open the menu to read the reason, even after the samurai returns. Check the draft and caret before starting again.

If nothing happens, open **Status** in the Key Cosplay menu. **Accessibility granted** and **⌥⌘T registered** are separate checks. The **received** count goes up once per distinct global Type press since launch or the last shortcut change, even if a field check stops the run. A held key can't start a second run. Menu clicks don't count. If the count stays unchanged, confirm the draft is unchanged and the app is idle, focus the intended field and choose **Type Clipboard** from the menu.

### Presenter Mode and retakes

Turn on **Presenter Mode** between runs. It starts pinned off on a fresh setup. When **Next** appears after a sentence, explain what you just typed. Press **⌥⇧⌘→** when you're ready. The final sentence goes straight to **Done**.

Rewind works while typing, paused or waiting at **Next**. Even with Presenter Mode off, it only removes the current take, including leading whitespace. At **Replay**, press **⌥⇧⌘→** to repeat it. You can't rewind into earlier sentences or after a run ends.

Start with a single caret. Rewind stops if the take replaced a selection, has no verified text yet, still has a forward edit pending or can't be safely removed. If **Checking** appears, keep the caret in place. Only Cancel is available while Key Cosplay verifies the rewind. Wait for **Replay** before pressing **⌥⇧⌘→**. Early presses don't carry over.

Punctuation guides sentence breaks. Unusual abbreviations and code can fool the detector. A blank line alone won't pause a take. Tags such as `[[pause]]` are ordinary text in this version.

## Typing Settings

Check **Launch at Login** below **Presenter mode** to open Key Cosplay in the menu bar when you sign in to your Mac. Clear the checkbox to stop automatic launches. Key Cosplay stays open for the current session. Signing in never starts a typing run.

If you see **Approve in Settings…**, click it and enable Key Cosplay in **System Settings → General → Login Items & Extensions**. The checkbox follows macOS. **Reset timing** leaves this choice alone.

Choose **Try it…** from the menu bar or click **Try it** in Typing Settings. Paste or type your own text, or pick **Use sample**. Click **Play** to see it appear in the preview. Adjust the sliders or drag a timing number while the preview plays. Drag right or up to increase it, left or down to decrease it. These changes also apply to your next run. Editing the text stops playback. Close and reopen the window to keep working on the same draft. It stays in memory until you quit. Stop and replay as often as you like. The preview uses the current timing without another app’s processing time. It never types into a field outside the preview.

Turn on **Presenter mode** in **Try it** to wait at each sentence break. Click **Next Sentence** to continue. **Rewind** removes the current take and waits for **Replay Take**. The last sentence finishes automatically. Turning Presenter off during a sentence wait continues playback. A manual pause or retake still waits for you. This setting also applies to your next external run.

While **Try it** has focus, the registered shortcuts control the preview. **Type Clipboard** plays your draft, pauses it and resumes it without reading the clipboard. Only **Next / Replay** advances a sentence wait or replays a take. Use the buttons if a shortcut is unavailable.

Close **Try it** or **Shortcuts** to resume external typing. The timing sliders stay available during a run without taking focus from your editor.

The first time you open **Try it** after launch, it loads your saved timing defaults. Any setting you haven’t pinned uses the factory value below. All five timing pins start green. Close and reopen **Try it** during the same session to keep experimenting where you left off.

Adjust any of the five timing controls in either window. Only the pin for that setting turns into a gray outline. Hover over it to see the previous default. Click it once to save the new value. A green pin means the value matches its default. Clicking a green timing pin leaves that default intact.

**Reset to default** in **Try it** and **Reset timing** in **Typing Settings** restore all five timing values. They leave both punctuation lists, text, Presenter mode and shortcuts alone. Presenter mode has a separate pin. Click its green pin to go back to remembering the last on or off setting.

| Setting | Range | Factory default |
| --- | --- | --- |
| Speed | 25 to 1,800 | 255 |
| Timing variation | 0 to ±100% | ±7% |
| Word pause | 0 to 5,000 ms | 0 ms |
| Punctuation pause | 0 to 5,000 ms | 600 ms |
| Shorter for | 0% to 100% shorter | 23% shorter |

**Word pause** moves in 5 ms steps through 600 ms, then 25 ms steps through 1,000 ms and 50 ms steps up to 5 seconds. **Timing variation** changes the base rhythm in 1% steps. At ±100% the base interval can reach twice its usual length. The minimum verification gap still applies, and the extra word and punctuation pauses stay fixed.

**Punctuation pause** adds a little time before the next word. By default, periods, exclamation marks and question marks at sentence breaks get 600 ms. Commas and semicolons get 462 ms. The slider moves in 10 ms steps through 1,000 ms, then in 50 ms steps through 5,000 ms. The pause adds to Word pause. A cluster like “Really?!” gets one extra pause, even with a closing quote. In Presenter mode the sentence wait takes its place.

In **Try it**, type the marks that should get a reduced pause in **Shorter for**. It starts with a comma and a semicolon. Only marks also in **Pause after** trigger a pause. Clear **Shorter for** to give every active mark the full pause. Each circular arrow restores just the list beside it. Drag the percentage or use its slider. For a 1,000 ms punctuation pause, 25% shorter gives you 750 ms. At 0% the full pause applies. At 100% only the usual typing rhythm and word pause remain. Hover over the slider to see the delay in milliseconds. Pin the percentage separately from the punctuation pause.

Edit **Pause after** in **Try it** to choose up to 32 distinct punctuation marks or symbols. Your list saves immediately. The circular arrow restores the original five marks without changing your timing. Clear the field or set the slider to zero to keep just the original rhythm. The extra pause skips punctuation inside words, numbers and URLs. The list doesn’t change where Presenter mode waits.

**Speed** controls the delay between groups of characters. The slider moves in steps of one through 180, then five through 900 and 25 through 1,800. Your previous setting keeps the same pace. For two ordinary letters with variation off, Speed 180 allows about 133 ms, Speed 900 about 27 ms and Speed 1,800 about 13 ms. Punctuation and line breaks get extra time. Word pause adds time once before each stretch of whitespace.

Verification counts toward each group’s delay. Key Cosplay leaves at least 10 ms after verification through Speed 180. At higher settings that minimum shrinks to 2 ms at Speed 900 and stays there through 1,800. It never skips verification to catch up. Browser checks still start after 20 ms, so an editor can limit the actual speed. The 200 ms startup delay matters more on a short clip.

Typing Settings and Try it follow the Mac's light or dark appearance. Typing Settings features the app's [Jade 09b artwork](Resources/Jade.png). Hubot Sans, Mona Sans and Source Code Pro load from the app without system-wide installation. See [font licenses](Resources/Fonts/).

## Rehearse without sending

Copy all of [Demo.swift](Tests/Fixtures/Demo.swift) as plain text.

### TextEdit

1. Open a new plain text document. Enable Presenter Mode and press **⌥⌘T**. Expect **Next** after the first period.
2. Press **⌥⇧⌘→** for the question, then **⌥⇧⌘←**. Only the question and its leading space should disappear. At **Replay**, press **⌥⇧⌘→** to repeat it. Press again at **Next** for the code. Check the double spaces, blank line, tab, emoji and final newline. A browser run leaves the final newline off.
3. Turn Presenter Mode off. Put the caret between two words in a new document and start a slow run. Press **⌥⇧⌘←** partway through the first sentence. Both original words should remain intact. Replay with **⌥⇧⌘→**, pause and resume with **⌃⌥⌘P**, then cancel with **⌥⌘.**. The typed prefix should remain.
4. On separate runs, move the caret, select text or switch apps. Expect **Stopped** and no remaining text at the new location.

### Browser and chatbot

Start with **Try it** to rehearse the timing locally. For a browser check, use a disposable draft and harmless text. Leave Return, Option-Return and Send untouched. Check line breaks and clear the draft manually. Sites may sync drafts. Avoid destinations that act on text changes alone.

In Brave, focus an empty field and choose **Type Clipboard** once. Key Cosplay requests Brave’s accessibility tree when Brave comes to the front. Only your command captures a field. If Brave still can’t identify the field, the command stops with an error. Moving the caret later won’t start typing.

## Privacy and limits

Key Cosplay runs locally and silently. It saves shortcuts, timing and Presenter Mode preferences. It snapshots plain text once per run. Typing and rewind leave your clipboard alone. Later copies stay intact. It reads the target's full text in memory for verification. It doesn't log, save or transmit clips or drafts.

CRLF and CR become LF. Tabs, blank lines, spaces and punctuation stay literal. The first edit can replace a selection. Native fields that only accept whole-value updates must start empty.

### Sublime Text

A blinking caret can still be invisible to Accessibility. In a blank editor, Sublime Text 4215 reported the window as focused, with no text field or selection to check. Key Cosplay stops before reading the clip in that case. You can rehearse in **Try it** or use a standard plain text document in TextEdit.

The Sublime Text plug-in API can edit a buffer, but the last active document can still appear active when Find, the console or the command palette has focus. A test command distinguished those inputs. It couldn't confirm sidebar focus, and the native window handle is only available on Windows. Key Cosplay doesn't fall back to sending keystrokes to the whole app. See [Sublime's API reference](https://www.sublimetext.com/docs/api_reference.html).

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

Editors may rewrite whitespace. The browser engine was tested inside a real Chromium 156 process with the [browser test fixture](Tests/Fixtures/chat.html), a plain contenteditable and ProseMirror. In Brave, a live run typed “Chat” into the offline contenteditable with zero send or Tab events. Longer clips, Rewind and real chatbots still need live checks. Rehearse in the actual destination with harmless text before recording.

See the [changelog](CHANGELOG.md) for release history.

## Local checks

- `make build` signs the app locally and verifies the staged copy strictly before creating `build/Key Cosplay.zip`. A synced folder may add Finder metadata to `build/Key Cosplay.app` that fails strict verification. The ZIP preserves the clean build. The build also decodes all ten icon sizes and checks their pixels against the Jade artwork. `make run` opens the existing build or builds it if absent.
- `Scripts/test --synthetic` runs the checks without creating a native composer or accessing a pasteboard. It includes a simulated browser field with late text, drifting carets and placeholders.
- `make test` checks sentence breaks, timing, focus, clipboard handling, Brave preparation, pause, cancel and rewind. An AppKit composer counts Return as a send attempt and Tab as navigation. Both insertion methods must preserve text with zero attempts. A regression replaces two letters while keeping the selection unchanged just before typing or rewinding. The replacement must survive and the run must stop.
- The same suite simulates a late selection or deletion, a communication error after a change, controls and focus loss during pending edits, and an interruption during Brave startup. It also checks that equivalent Unicode spellings with different bytes stop typing and rewind even when the caret stays put.
- `make test-pasteboard` needs a working macOS pasteboard service. It uses a unique private pasteboard and leaves the general clipboard alone. `make check` runs both suites.
- Use `make test-rehearsal` in a macOS desktop session. It stages the developer-only browser page under `.build/` and checks both fields in five offscreen WebKit windows and saves images in `build/Previews/`. Simulated Return and Option-Return events must be blocked and counted in this fixture. This test says nothing about shortcuts in a live chatbot.

The tests don't register global shortcuts or type into other apps.

## Artwork and licenses

[Jade 09b](Resources/Jade.png) is the master for the app icon and Typing Settings. To render a separate copy from the [drawing source](Scripts/draw-jade.swift), run `swift Scripts/draw-jade.swift` from the project root. It writes `build/Jade.png`.

Key Cosplay’s original code, documentation and artwork are available under the [MIT license](LICENSE). The bundled fonts retain their [separate licenses and notices](THIRD_PARTY_NOTICES.md).
