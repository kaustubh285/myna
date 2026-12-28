# Myna: troubleshooting

## Nothing happens when I hold the key

1. **Is Myna running?** Look for the icon in the menu bar. If it is missing, run `scripts/install.sh`. If it quits straight away, it is crashing: see "Crash reports" below.
2. **Open Settings (⌘,) and use Key test.** Hold your dictation key. The dot should turn green and say "Key detected".
   - Not green, and it says "Needs Accessibility permission": grant it in System Settings, Privacy & Security, Accessibility.
   - Not green but permission is granted: see "Accessibility looks granted but does not work".
3. **fn only:** set System Settings, Keyboard, "Press 🌐 key to" to **Do Nothing**. Also turn off the Dictation shortcut "Press 🌐 twice", because double-tap is hands-free in Myna.
4. **Microphone:** if the pill says "Microphone permission is needed", it opens the right pane. Enable Myna there.

## Crash reports

```sh
ls -lt ~/Library/Logs/DiagnosticReports | grep -i myna | head
/usr/bin/log show --last 20m --style compact --predicate 'process == "Myna"' | tail -40
```

The report names the failing code. Include the newest one when asking for help.

## Accessibility looks granted but does not work

The grant is tied to the app's signature. If you rebuilt without the signing certificate (`scripts/make-signing-identity.sh`), the signature changed and macOS treats it as a different app. Reset and grant again:

```sh
tccutil reset Accessibility dev.kd.myna
tccutil reset Microphone dev.kd.myna
```

Then relaunch and grant when asked.

## The text did not paste

The pill shows why, with a Copy button. The text is also in the menu under Recent.

- "Secure field": by design, Myna never pastes into password fields.
- "You switched away": focus changed while you were speaking, so it did not paste somewhere you were not looking.
- "No text field": the focused thing does not accept text.
- If an app that does accept text keeps getting "no text field", it probably hides its accessibility information. Note which app it is and report it.

## A word keeps coming out wrong

Add it to Settings, Vocabulary, one per line (applies to the next dictation). If it is still wrong, add a replacement (Settings, Replacements): "century" to "Sentry", for example. Replacements match whole words in any capitalization, so choose a "heard" word you would not otherwise say.

## Hands-free will not stop

Tap the dictation key once, or press Esc to cancel (nothing is pasted).

## First launch is slow

The first dictation in a language downloads Apple's speech model (about a minute). The welcome window can do it in advance.

## Reset everything

```sh
pkill -x Myna
rm -rf ~/Library/Application\ Support/Myna
defaults delete dev.kd.myna
tccutil reset Accessibility dev.kd.myna
tccutil reset Microphone dev.kd.myna
```

## Uninstall

Quit Myna, turn off Launch at login in Settings first, delete `~/Applications/Myna.app`, then run the reset commands above. The signing certificate lives in `~/Library/Keychains/myna-signing.keychain-db` and can be deleted too.
