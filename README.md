# Myna

Private, on-device dictation for the Mac. Hold fn (or another key, in Settings), speak, release, and the text appears at the cursor. Spec: `Myna Mac dictation app spec.md`.

Docs: [`docs/DESIGN.md`](docs/DESIGN.md) (architecture, decisions and why, status) and [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) (nothing happens, crashes, permissions, reset, uninstall).

## Using it

- **Hold** the key, speak, release: the text is pasted where you were typing. The floating pill shows your words as you speak.
- **Double-tap** for hands-free. Tap again to finish.
- **Esc** cancels and pastes nothing. A quick tap under 0.3 s is ignored. Using the key with another key (fn plus an arrow) is a normal shortcut.
- If it cannot paste safely (password field, you switched apps, no text field), the pill says why and offers **Copy**. The menu bar keeps your last 20 transcripts, click one to copy.

## Requirements

macOS 26 or later on Apple silicon, and Xcode's Command Line Tools (Swift 6). Full Xcode is not needed. Intel Macs and the App Store are out of scope.

## Build and run (Command Line Tools is enough, no Xcode)

```sh
scripts/make-signing-identity.sh   # once: local certificate so permission grants survive rebuilds
scripts/install.sh                 # release build into ~/Applications/Myna.app, then launch it
scripts/run.sh                     # debug build from build/, for quick iteration
scripts/test.sh                    # unit tests
```

Settings (menu bar, Settings…, or ⌘,): dictation key, language, microphone, launch at login, vocabulary, replacements and history on disk. They are saved in `~/Library/Application Support/Myna/settings.json` (owner-only).

The default key is fn (Globe). In System Settings, Keyboard, set "Press 🌐 key to" to Do Nothing, or macOS reacts to the key as well. Settings and the welcome window warn if it is not.

Grant permissions once, to the installed copy: Accessibility (hotkey, focus checks, paste) and Microphone (asked on first dictation).

## Logo

"Mic Planet": the microphone capsule is a ringed planet, with a mint moon for the recording light. The artwork is code: edit `scripts/icon/generate-svg.py`, then run `scripts/make-icon.sh` to regenerate `Resources/AppIcon.icns` (a simplified variant is used at 16 and 32 px). The menu bar glyph is drawn in `Sources/MynaApp/MenuBarGlyph.swift` as a template image, in three states: idle (outline), recording (filled), working (banded).

## Layout

| Module | Role |
|---|---|
| `DictationCore` | State machine, engine protocol, pill logic, settings, replacements, history. No AppKit. Unit tested |
| `AudioCapture` | Microphone tap, format conversion, level, survives route changes |
| `AppleSpeechEngine` | `SpeechAnalyzer` with `DictationTranscriber` (custom vocabulary) |
| `MacIntegration` | Hotkey event tap (fn, Right Option, Command or Control), focus inspection, paste with clipboard restore, permissions, launch at login |
| `MynaApp` | Menu bar shell |
| `SpeechSpike` | Milestone 1 comparison tool: `swift run SpeechSpike compare file.m4a --ref Sample/passage.txt --vocab Sample/vocab.txt` |

## Privacy

No networking code and no third-party packages. Audio and transcripts are never logged. The only download is Apple's speech model. Signed with hardened runtime and one entitlement (microphone). Not sandboxed.

## Release checks

Automated (`scripts/test.sh`, `scripts/audit-privacy.sh`):

- [x] Clipboard is unchanged after a paste, including images and several items (`MacTextDeliveryTests`)
- [x] Password fields never receive a paste, including when focus moves into one mid-dictation (`MacTextDeliveryTests`)
- [x] No networking code, logging, third-party packages or extra entitlements (`audit-privacy.sh`)
- [x] Final text about 0.25 s after the end of speech for a 15-second passage (`SpeechSpike file ... --realtime --max-seconds 15`)

By hand. Verified by the author:

- [x] Dictation lands in Notes and Terminal
- [x] The floating pill appears and looks right

Not yet verified (please run these before relying on them):

- [ ] Every control in the Settings window and the welcome window (they launch without crashing, but have not been clicked through)
- [ ] Dictation in VS Code and in a browser text field
- [ ] With Wi-Fi off and the model installed, dictation works (there is no networking code, but it has not been run offline)
- [ ] Switching microphone, or connecting AirPods, mid-session does not crash it
- [ ] Launch at login: turn it on from `~/Applications/Myna.app`, restart, and see whether Myna comes back
- [ ] Every row of the behaviour table (hands-free, Esc, short press, chord, copy fallback, nothing heard, missing permission, first-run download)

## Known limits

- Custom vocabulary helps but does not guarantee a word: some stay wrong ("Sentry" can come out as "century"). Use a replacement for those.
- Apps that hide their accessibility information are pasted into on a best-effort basis (see `docs/DESIGN.md`).
- The signing certificate is local and self-signed, so a downloaded build would need your own certificate (`scripts/make-signing-identity.sh`). Sharing a ready-made app would need a Developer ID and notarization.

## License

MIT, see `LICENSE`.
