# Key Cosplay releases

## [0.1.2](https://github.com/planetoftheweb/key-cosplay/releases/tag/v0.1.2)

- Added **Launch at Login** below Presenter mode in Typing Settings. It follows your macOS login preference and opens Login Items when approval is needed.
- Installing the update leaves automatic launch up to you. Check **Status** in the helmet menu after updating to verify Accessibility access.

## [0.1.1](https://github.com/planetoftheweb/key-cosplay/releases/tag/v0.1.1)

- Fixed the scrambled 16×16 and 32×32 app icons in macOS Accessibility and other small icon views. The menu bar keeps its monochrome samurai.
- The build now uses Apple’s icon packager and verifies all ten sizes after decoding.
- After updating, check **Status** in the helmet menu. If macOS shows the switch enabled but the app reports **Accessibility not granted**, remove the old entry and add the current app again.

## [0.1.0](https://github.com/planetoftheweb/key-cosplay/releases/tag/v0.1.0)

First GitHub release for Apple silicon Macs running macOS 13 or later.

- Start, pause and resume the same clipboard run with **⌥⌘T**. Presenter mode lets you stop between sentences, rewind a take and replay it.
- Open **Try it…** directly from the helmet menu to rehearse locally. It replaces the separate browser rehearsal page. Your draft stays in memory until you quit.
- Open **Typing Settings…** to pin your pace, variation and pauses independently. A fresh setup uses Speed 255, ±7% variation, no word pause and a 600 ms punctuation pause. Commas and semicolons get 462 ms. You can change both lists of marks.
- Find Accessibility and shortcut registration under **Status**. Playback commands appear when you can use them. After a stop, the samurai returns in six seconds and the menu keeps the reason.
- Saved shortcuts carry forward. New setups use **⌥⇧⌘→** for Next or Replay and **⌥⇧⌘←** for Rewind. The old alternate Next binding is ignored.

The app checks focus and the caret before typing. Some editors, including Sublime Text in our tests, don’t expose enough information. Use harmless demo text and inspect the draft before sending. Read the [privacy notes](PRIVACY.md) before enabling Accessibility.
