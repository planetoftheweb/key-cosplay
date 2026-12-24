# What Key Cosplay can see

Use a sample you’d be comfortable showing on camera. Key Cosplay reads the text you copy and the **entire plain text of the destination field**, including anything already there. A destination can save or sync a draft before you press Send.

## When you start

- **Type Clipboard** checks the clipboard change count, the focused app, window and field, and the field’s text and selection. It requests the clipboard’s plain text once for the run. If the clipboard changes during that read, the run stops. There’s no background clipboard watcher.
- A run uses that snapshot. Copying something else later won’t change the text being typed. Key Cosplay doesn’t write to the general clipboard or erase it when you’re done.
- **Try it** in Typing Settings uses a built-in sentence. It doesn’t read the clipboard or edit another app.

## While a run is active

The app keeps the snapshot, expected field text, edit checkpoints and selection in memory. It reads the destination again during typing, pauses and presenter waits. It checks the original app, window, field, text and selection before editing. In browsers it compares visible characters, not whitespace. Rewind verifies the part of the current take that belongs to the run.

If a check fails, typing stops. macOS performs the check and the write in separate calls. An editor can report stale state or change in that interval. An in-flight edit, including a rewind, can still take effect. Check the text and selection after a stop.

The app releases its session when you finish, cancel or stop. A pause keeps the session alive. Releasing memory doesn’t guarantee secure erasure. Cancelling leaves the text already inserted in the destination.

## macOS access

You control **Accessibility** in System Settings → Privacy & Security. That permission is broad enough to inspect and change other apps’ interfaces. Only grant it to a copy you trust. Key Cosplay checks the existing permission. You can revoke it in the same pane.

The app registers specific global shortcuts and observes app deactivation, space changes, sleep and session interruptions. It doesn’t record ordinary keystrokes or request Input Monitoring. It refuses fields that Accessibility reports as secure or protected. A custom field may omit that information. Don’t use passwords, access keys or confidential drafts.

While Brave is in front, Key Cosplay can ask it to expose its web accessibility tree, including before you choose Type Clipboard. This temporary request affects the whole browser process. It can stay active between runs. Preparation checks only the browser’s accessibility flag. It doesn’t inspect fields, read the clipboard or queue typing.

If Key Cosplay enabled the flag, it tries to restore it when Brave loses focus, you change spaces, the Mac sleeps, the session becomes inactive or you quit. A crash or browser refusal can prevent cleanup. An already enabled flag is left alone.

## Storage, logs and network

Key Cosplay saves typing speed, timing variation, word pause and Presenter Mode in local user preferences. The app displays progress and error messages without quoting the draft. Its code doesn’t keep clipboard history, save or log draft text, send analytics or make network requests. It has no account or update service.

**Open Offline Rehearsal** opens a bundled local file in your browser. The page displays the text and its whitespace in the tab. It has no submission route, remote assets or storage calls. **Reset both** clears the page’s fields, previews and counters. The browser may retain history or restore tab contents, and extensions may have access.

The app inserts literal text. It doesn’t press Return, Option-Return or Tab. In browsers and Electron apps, it posts keyboard text events to the verified process, and Rewind posts one Backspace. The destination, browser extensions, macOS services, diagnostic tools and screen recorders have their own behavior. Use harmless text and avoid destinations that act on input changes alone.
