# Myna: design notes

How Myna is built, and why. For setup see the README. For problems see `TROUBLESHOOTING.md`. The original brief is `Myna Mac dictation app spec.md`.

## Shape of the code

```
MynaApp          menu bar, pill window, Settings, welcome window       (macOS, thin shell)
  MacIntegration   fn/modifier hotkey tap, focus inspection, paste,    (macOS)
                   permissions, launch at login
  AppleSpeechEngine  SpeechAnalyzer + DictationTranscriber             (macOS, iOS)
  AudioCapture     mic tap, format conversion, level, device choice    (macOS, iOS)
  DictationCore    state machine, engine protocol, pill logic,         (macOS, iOS, no AppKit)
                   settings, replacements, history
```

All logic that can be portable lives in `DictationCore`, so the iPhone app and the notch launcher can reuse it. The Mac app only wires real things (keyboard, microphone, pasteboard, windows) into it. Everything in the core is tested with fakes (`FakeEngine`, `FakeDelivery`, a fake clock), so behavior is checked without a microphone, permissions or a screen.

## The dictation state machine (`DictationController`)

`idle → preparing → recording → finalising → delivering → idle`. Cancel and error return to idle from any state, except while delivering (a paste in flight cannot be recalled, so Esc does nothing then).

| Input | Result |
|---|---|
| Hold the key 300 ms or more, release | Finalise, then deliver |
| Press shorter than 300 ms | Ignored. It arms a double-tap |
| Second press within 0.4 s of a short tap | Hands-free until the key is tapped again |
| Esc, or the key used with another key or a mouse click | Cancel, paste nothing (a shortcut like fn+arrow still works) |
| Release before the engine is ready | Remembered, and finalises as soon as recording starts |
| Engine silent for 10 s after release | Give up and cancel the session (`finaliseTimeout`) |

A generation counter makes stale async work harmless: anything that finishes after a cancel or a new run is dropped.

## Delivering text

1. When recording starts, the focused element is captured through the Accessibility API (`FocusInspector`).
2. On release, focus is read again. Paste happens only if it is the same app and element, and it is not a secure field.
3. Otherwise the text is not pasted. The pill shows why, with a Copy button, and the text goes to history.
4. A paste saves the clipboard (every item and type, so images survive), writes the text marked transient and concealed, sends Cmd+V, waits 0.4 s, then restores the clipboard only if nothing else changed it.

Policy for apps that hide their focus (some Electron and custom editors): paste, unless macOS secure event input is on, which macOS turns on for password fields. This favors working in unusual apps over refusing. Chromium and Electron apps only expose their accessibility tree when asked, so `AXManualAccessibility` is set on the frontmost app.

## Key decisions and why

| Decision | Why |
|---|---|
| Paste on release, and the pill shows live words | Typing as you speak means deleting and retyping words the engine revises, which breaks undo and is unreliable in Terminal and VS Code. It would also borrow the clipboard on every update. A streaming mode could be added later for confirmed words only |
| `DictationTranscriber` with custom vocabulary | Milestone 1, one real 93 s recording: with vocabulary, `DictationTranscriber` went from 2 to 9 of 15 tech terms. `SpeechTranscriber` had the lower error rate on plain speech (13.6% against 16.7%) but ignores vocabulary. The engine sits behind `TranscriptionEngine`, so it is a one-line switch (`AppleSpeechEngine.Transcriber`) |
| Vocabulary has limits | Some words stay wrong even with vocabulary (for example "Sentry" heard as "century"). Use a replacement for those |
| en-US default (the spec said en-GB) | The product is US-only. Language is a setting |
| fn is the default key (the spec said Right Option) | The owner is used to it. Right Option, Command and Control remain in Settings. fn needs "Press 🌐 key to" set to Do Nothing, and the app detects and warns if not |
| An active event tap, not a listen-only one | It has to swallow Esc while dictating. This needs Accessibility, which paste needs anyway |
| Not sandboxed | Posting key events, reading other apps' focus and a global event tap are not possible in the sandbox |
| Fixed-size windows | Letting AppKit resize a window to fit changing SwiftUI content caused a layout loop and a launch crash. Every window here has a fixed size and `sizingOptions = []` |
| Local self-signed certificate | Keeps permission grants across rebuilds without a paid Apple developer account. See Signing |
| No networking, no logging, no packages | The privacy promise. `scripts/audit-privacy.sh` enforces it |

## Performance

Measured with `SpeechSpike file ... --realtime --max-seconds 15` (your own voice, played at live pace): final text arrives about 0.25 s after the audio ends, against a 1 s target. The 0.4 s clipboard restore happens after the text has landed.

## Signing and permissions

`scripts/make-signing-identity.sh` creates a self-signed certificate, `Myna Local Signing`, in its own keychain (`~/Library/Keychains/myna-signing.keychain-db`, empty password, private key not exportable). The designated requirement is the bundle id plus that certificate, so macOS keeps Accessibility and Microphone grants across rebuilds. An ad-hoc signature would lose them every build. The app uses hardened runtime and exactly one entitlement, `com.apple.security.device.audio-input`, because hardened runtime blocks the microphone without it. A self-signed app proves nothing to other people: sharing it would need a Developer ID and notarization.

Permissions: Accessibility (hotkey tap, focus checks, paste) and Microphone. Speech Recognition and Input Monitoring only if macOS asks, and it has not.

## Data on disk

| Path | What |
|---|---|
| `~/Library/Application Support/Myna/settings.json` | All Settings, owner-only |
| `~/Library/Application Support/Myna/history.json` | Only if "keep history on disk" is on, and deleted when it is turned off |
| UserDefaults `dev.kd.myna`, `onboardingCompleted` | Whether the welcome window has been completed |
| Apple's speech model | Managed by macOS, shared with other apps |

Audio is never written anywhere. Transcripts exist in memory (last 20) and in `history.json` only if enabled.

## Testing

`scripts/test.sh` (100+ tests: core behavior, settings, replacements, paste and clipboard safety, hotkey logic with synthetic key events). The script passes the Swift Testing paths that Command Line Tools need. What tests cannot cover: real accessibility behavior in other apps, real microphones and AirPods, and how the windows look. Those are the by-hand checks in the README.

## Status

| Milestone | Commit | Notes |
|---|---|---|
| 1 Speech spike | `ee0a51d` | Compared both transcribers, chose `DictationTranscriber` |
| 2 Core package | `a5c5081` | State machine, replacements, history |
| 3 Hotkey and paste | `e79ed0a` | Menu bar app, permissions, signing |
| 4 Pill | `4963b8f` | Redesigned in `a08ee5f` |
| 5 Settings and history | `7172a2b` | |
| 6 Polish | `fcc47ba` | Welcome window, hang timeout, privacy audit |
| After | `a08ee5f`, `16cd491`, `ace8ae6` | fn key, launch-crash fix, logo |
| Docs and release | see `git log` | Design notes, troubleshooting, license, public release |

## Not built (by design, see the spec)

LLM cleanup, voice commands, meeting or file transcription, sync, accounts, analytics, Intel-specific work, App Store release. The iPhone Action-button idea is in the spec's "Later" section and has not been started.
