# Myna: notes for working on this repo

Private on-device Mac dictation. Brief: `Myna Mac dictation app spec.md`. Design and decisions: `docs/DESIGN.md`. Problems: `docs/TROUBLESHOOTING.md`.

## Commands

- Tests: `scripts/test.sh` (not plain `swift test`: Command Line Tools need the Testing framework paths)
- Build and sign an app: `scripts/bundle.sh [debug|release]`. Install and launch: `scripts/install.sh`
- Privacy audit: `scripts/audit-privacy.sh` (must say OK)
- Icon: `scripts/make-icon.sh` after editing `scripts/icon/generate-svg.py`
- No Xcode is installed. Do not assume `xcodebuild`, asset catalogs or `.icon` files are available

## Rules that must hold

- No networking code, no third-party packages, no logging of audio or transcript text. Ask before adding any dependency
- `DictationCore` must stay free of AppKit and builds for iOS too
- Never paste into a secure field or somewhere other than where recording started
- Every window gets a fixed size with `NSHostingController.sizingOptions = []`. Auto-sizing caused a launch crash
- The app is signed with the local identity so permission grants survive rebuilds. Do not change the bundle id (`dev.kd.myna`) casually: it resets all grants

## Before saying something works

- Unit tests do not cover the real UI, real apps or hardware. Launch the built app (`open build/Myna.app`), check it stays alive, and look in `~/Library/Logs/DiagnosticReports` for new Myna crash reports
- `pkill -x Myna` stops any copy, including the user's installed one. Stop only a copy you started
- UI that cannot be screenshotted here is checked with preview renders (see how `PillView` was previewed) and then by the user

## Conventions

- American English spelling, no italics, no em dashes in text shown to the user or written into docs
- Commit after each piece of work, with the Co-Authored-By trailer
