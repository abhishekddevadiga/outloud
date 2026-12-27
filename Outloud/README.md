# Outloud

Hold **fn**, speak, let go. Your words appear at the cursor in any Mac app, with the "um"s removed.

## Install

You need macOS 13 or later and Apple's free command line tools (`xcode-select --install`).

```bash
bash build.sh --install
```

This builds the app on your Mac, copies it to `/Applications` and opens it. The Setup window then walks you through:

1. **Microphone:** System Settings → Privacy & Security → Microphone → turn on Outloud.
2. **Accessibility:** System Settings → Privacy & Security → Accessibility → turn on Outloud.
3. **fn key:** System Settings → Keyboard → "Press 🌐 key to" → **Do Nothing**. Otherwise fn also opens the emoji picker.
4. **API keys:** a free [Groq](https://console.groq.com/keys) key, or an [ElevenLabs](https://elevenlabs.io/app/settings/api-keys) one, plus [Gemini](https://aistudio.google.com/apikey) for cleanup. Groq can also do the cleanup, so one key is enough.

## Keys

| Do this | To |
| --- | --- |
| Hold fn | Dictate |
| Double-tap fn, later tap fn | Dictate hands-free, for up to 10 minutes |
| Select text, hold fn + Shift | Say how to change it: "make this shorter", "translate to Hindi" |
| Esc | Cancel the recording |

## Good to know

- Pressing any other key while holding fn cancels the recording. Hands-free, only Esc does.
- If transcription fails, the audio is kept in memory: menu bar icon → **Retry Failed Dictation**.
- Fastest setup: a Groq key (it then does both steps) and your language chosen in Settings.
- Add names and jargon under **Names and special words** so they are spelled right (Groq only).
- Groq counts its free limit per model. When one runs out, Outloud moves to a second one.
- **Styles and Shortcuts…** in the menu sets how text reads in each app, and phrases that type longer texts. Both are stored unencrypted in the app's preferences.
- **Performance…** shows average and longest wait, words spoken and estimated time saved.
- Each entry in History shows how long speech and cleanup took. Switch service or model in Settings if one is slow.
- If cleanup fails or has no key, the raw text is pasted and the indicator says why.
- API keys are in your login Keychain. History is an unencrypted file only your user account can read: `~/Library/Application Support/Outloud/history.jsonl`.
- The first install makes a signing certificate, "Outloud Local Signing", in your login Keychain, so macOS keeps the Accessibility permission when you update. If macOS asks about using it, or about your saved API keys, enter your Mac password and click **Always Allow**.
- The live words in the notch come from the recogniser built into macOS and are made on your Mac. If they don't appear, allow Outloud under Privacy & Security → Speech Recognition and turn on Dictation under Keyboard (set its shortcut to something other than fn).
- Voice editing sends the selected text to the cleanup model. In dictation, Outloud looks at the one character before the cursor to decide on a space, and sends it nowhere.

## Code

| Path | What |
| --- | --- |
| `Sources/OutloudCore` | API requests, the raw → cleaned pipeline, history file, hold-to-talk rules. No UI. |
| `Sources/Outloud` | The Mac app. `DictationController.swift` ties everything together. |
| `Tests` | `swift test` (needs full Xcode, not just the command line tools) |

Models are set in `Groq.swift`, `ElevenLabs.swift` (`scribe_v2`) and `CleanupModel.swift`.
