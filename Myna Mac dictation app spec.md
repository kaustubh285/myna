# Myna: Mac dictation app spec

Dec 23, 2026 · @KD

## Goal and scope

Build a private, native menu bar app: hold a key, speak, release, and the text appears where the cursor is. Audio and transcripts never leave the Mac.

**Target:** macOS 26 or later, Swift 6, SwiftUI with AppKit where needed. The app is called Myna.

**In version 1**

- Hold-to-talk and hands-free dictation in any app
- Floating pill with live text
- Paste at the cursor, with copy as the fallback
- Custom vocabulary and word replacements
- Short history of recent transcripts

**Not in version 1:** LLM cleanup, voice commands, meeting or file transcription, sync, accounts, analytics, Intel-specific work and App Store release.

## How it behaves

1. Hold **Right Option**. A pill appears at the top centre, just below the notch, and recording starts.
2. Speak. The pill shows a level meter and the live transcript, with unconfirmed words dimmed.
3. Release. The final text is pasted into the app that had focus when recording started.
4. The pill shows a tick and fades after about a second.

| Situation | Behaviour |
| --- | --- |
| Double-tap Right Option | Hands-free mode until the key is tapped again |
| Esc while recording | Cancel, paste nothing |
| Press under 300 ms | Ignore as accidental |
| Right Option used with another key | Cancel, let the shortcut work normally |
| Focus moved, no text field, or secure field | Do not paste. Show the text with a Copy button |
| Nothing heard | Show “Didn’t catch that”, paste nothing |
| Permission missing | Explain which one and open the right System Settings pane |
| Language model not installed | Show download progress on first run |

The pill never takes keyboard focus.

**Menu bar:** start or stop, last 20 transcripts (click to copy), Settings, Quit.

**Settings:** hotkey, language (default en-GB), microphone, vocabulary list, replacements (for example “type script” to “TypeScript”), keep history on disk (off by default), launch at login.

## Technical design

Keep all logic in a Swift package that also compiles for iOS, so the iPhone app and the existing notch launcher can reuse it. The Mac app is a thin shell.

| Module | Responsibility | Platform |
| --- | --- | --- |
| `DictationCore` | State machine, `TranscriptionEngine` protocol, replacements, history | macOS, iOS |
| `AppleSpeechEngine` | `SpeechAnalyzer`, model install via `AssetInventory`, vocabulary | macOS, iOS |
| `AudioCapture` | `AVAudioEngine` tap, conversion to the analyser’s preferred format | macOS, iOS |
| `MacIntegration` | Global hotkey, focus tracking, paste, permissions | macOS |
| `MynaApp` | `MenuBarExtra`, non-activating `NSPanel` pill, Settings | macOS |

**States:** idle → preparing → recording → finalising → delivering → idle. Cancel and error return to idle from any state.

**Transcriber choice:** Apple offers `SpeechTranscriber` and `DictationTranscriber`. Only `DictationTranscriber` currently [uses custom vocabulary](https://developer.apple.com/forums/thread/811083). Start with it, and compare both on real speech in milestone 1.

**Hotkey:** watch modifier changes with a `CGEvent` tap, because standard shortcut APIs do not handle a lone Right Option well.

**Paste:** save the clipboard, write the transcript, send Cmd+V, then restore the clipboard after a short delay. Skip the restore if something else changed the clipboard.

**Permissions:** Microphone and Accessibility, plus Input Monitoring or Speech Recognition only if macOS asks. Include the usage description strings.

**Build:** not sandboxed. Sign with the same development identity every time, so granted permissions survive rebuilds.

**Privacy rules:** no networking code and no third-party SDKs. The only download is Apple’s speech model. Never log audio or transcript text.

## Milestones and acceptance tests

Build in order, and stop after each one for a manual check.

| Milestone | Delivers | Done when |
| --- | --- | --- |
| 1. Speech spike | Command-line or bare window: mic to text, both transcribers | A 1-minute sample with tech terms is compared and one is chosen |
| 2. Core package | State machine, engine protocol, replacements, unit tests | Tests pass using a fake engine |
| 3. Hotkey and paste | Menu bar app, permissions, paste | Dictation lands correctly in Notes, VS Code, Terminal and a browser field |
| 4. Pill | Floating panel with live text and states | Focus never leaves the target app, including full screen |
| 5. Settings and history | Everything listed under Settings | Choices survive a restart |
| 6. Polish | Errors, first-run flow, launch at login | Every row of the behaviour table passes |

**Final checks**

- [ ] With Wi-Fi off and the model installed, dictation works
- [ ] Final text appears within 1 second of release for a 15-second sentence
- [ ] Clipboard contents are unchanged after a paste, including images
- [ ] Password fields never receive a paste
- [ ] Switching microphone or plugging in AirPods does not crash it

## Later: iPhone

Pressing the Action button starts dictation, and the Dynamic Island shows the recording, then the transcript with a Copy button. This is not part of the Mac build.

- It uses an `AudioRecordingIntent`, which [requires a Live Activity](https://developer.apple.com/documentation/appintents/audiorecordingintent) while recording.
- **Risk:** developers report that [starting from the background can fail](https://developer.apple.com/forums/thread/815725). The fallback is to open the app briefly to start recording.
- Test this, and copying from the Live Activity, on a real phone before designing further.

## Instructions for Claude Code

- Read this whole spec, then propose a plan for milestone 1 before writing code.
- Check Speech and ActivityKit APIs against current Apple documentation or the installed SDK. Do not rely on memory.
- Ask before adding any dependency.
- Commit after each milestone and list what needs testing by hand.
