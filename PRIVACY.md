# What Key Cosplay can see

Use a sample you’d be comfortable showing on camera. Key Cosplay reads the text you copy and the **entire plain text of the destination field**, including anything already there. A destination can save or sync a draft before you press Send.

## When you start

- **Type Clipboard** checks the clipboard change count, the focused app, window and field, and the field’s text and selection. It requests the clipboard’s plain text once for the run. If the clipboard changes during that read, the run stops. There’s no background clipboard watcher.
- A run uses that snapshot. Copying something else later won’t change the text being typed. Typing and rewind leave the general clipboard alone.
- **Try it** uses the text you enter, paste or choose as a sample. It only reads clipboard text when you paste. Playback updates a local preview. While this window has focus, Type Clipboard starts, pauses or resumes that draft without reading the clipboard. Presenter mode uses the same saved setting as external typing. Closing the window stops playback and clears the preview. The draft stays in memory until you replace it, delete it or quit Key Cosplay. Copy and Cut use the system clipboard when you choose them.

## While a run is active

The app keeps the snapshot, expected field text, edit checkpoints and selection in memory. It reads the destination again during typing, pauses and presenter waits. It checks the original app, window, field, text and selection before editing. In browsers it compares visible characters, not whitespace. Rewind verifies the part of the current take that belongs to the run.

If a check fails, typing stops. macOS performs the check and the write in separate calls. An editor can report stale state or change in that interval. An in-flight edit, including a rewind, can still take effect. Check the text and selection after a stop.

The app releases its session when you finish, cancel or stop. A pause keeps the session alive. Releasing memory doesn’t guarantee secure erasure. Cancelling leaves the text already inserted in the destination.

## macOS access

You control **Accessibility** in System Settings → Privacy & Security. That permission is broad enough to inspect and change other apps’ interfaces. Only grant it to a copy you trust. Key Cosplay checks the existing permission. You can revoke it in the same pane.

The optional **Launch at Login** checkbox asks macOS to open Key Cosplay when you sign in. macOS manages this preference independently of Accessibility. If the main login service is unavailable, Key Cosplay checks the paths in your Open at Login list for its own app and changes only that entry when you click the checkbox. It does not save those paths. Signing in does not read the clipboard or start a typing run.

The app registers specific global shortcuts and observes app deactivation, space changes, sleep and session interruptions. The shortcut editor captures a combination only while you’re recording in that window. It doesn’t monitor ordinary keystrokes in other apps or request Input Monitoring. It refuses fields that Accessibility reports as secure or protected. A custom field may omit that information. Don’t use passwords, access keys or confidential drafts.

While Brave is in front, Key Cosplay can ask it to expose its web accessibility tree, including before you choose Type Clipboard. This temporary request affects the whole browser process. It can stay active between runs. Preparation checks only the browser’s accessibility flag. It doesn’t inspect fields, read the clipboard or queue typing.

If Key Cosplay enabled the flag, it tries to restore it when Brave loses focus, you change spaces, the Mac sleeps, the session becomes inactive or you quit. A crash or browser refusal can prevent cleanup. An already enabled flag is left alone.

## Storage, logs and network

Key Cosplay saves shortcut key codes and modifiers, typing speed, timing variation, word pause, punctuation pause, the pause reduction percentage, both lists of punctuation marks, Presenter Mode and any defaults you pin in local user preferences. The app displays progress and error messages without quoting the draft. Its code doesn’t keep clipboard history, save or log draft text, send analytics or make network requests. It has no account or update service.

The app inserts literal text. It doesn’t press Return, Option-Return or Tab. In browsers and Electron apps, it posts keyboard text events to the verified process, and Rewind posts one Backspace. The destination, browser extensions, macOS services, diagnostic tools and screen recorders have their own behavior. Use harmless text and avoid destinations that act on input changes alone.
