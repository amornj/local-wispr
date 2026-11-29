# Local Wispr

A native Apple silicon Mac dictation app. Apple Speech turns your voice into text **on this Mac**. Your existing Qwen models in Ollama tidy up the transcript. No account, API key, subscription, or remote AI service is required.

## Start

Open **Local Wispr.app** in your user Applications folder, or install and launch it with:

```sh
zsh scripts/run.sh
```

1. Keep Ollama running. The app automatically detects `qwen3.5:0.8b` and `qwen2.5:0.5b`.
2. Click **Enable voice** and allow macOS Microphone and Speech Recognition access.
3. For Fn in other apps, open Local Wispr Settings → **Enable Fn in other apps**, then enable **Local Wispr** under macOS **Input Monitoring**. Use **Quit & Reopen** if macOS requests it. For automatic paste, use **Open Accessibility Settings** and enable **Local Wispr** there too. Fn works inside Local Wispr without these permissions, and Control + Option + Space remains available globally. The Capture page only prompts for missing microphone and speech permissions.
4. Put the cursor in another app. Either press **Control + Option + Space** to start, speak, then press it again to finish; or **hold Fn / Globe (🌐)** while speaking and **release it to finish**. Local Wispr cleans up the text and pastes it at your cursor.

Fn only ends recordings that it started. Pressing and releasing Fn during a recording started with the toggle shortcut or button will not stop that recording. Releasing Fn while permissions or microphone setup are pending cancels that start. If macOS also opens its emoji picker or its own dictation, set **System Settings → Keyboard → Press 🌐 key to → Do Nothing**.

### Accessibility is on but Fn does nothing

Global Fn now supports **Input Monitoring** independently of Accessibility. Enable that permission first using **Enable Fn in other apps**. Accessibility remains useful for automatic paste. The app observes only Fn modifier transitions, and never saves other typed keys. Local Wispr Settings reports the two permissions separately.

1. Open Local Wispr → Settings → **Open Accessibility Settings**.
2. Remove the existing Local Wispr entry using **−**. Add **`~/Applications/Local Wispr.app`** using **+**, then switch it on. Use **Show the installed app in Finder** to find the correct copy; avoid adding the development copy in `dist`.
3. Back in Local Wispr, click **Reconnect Fn listener**. If macOS still has an old permission cached, quit and reopen Local Wispr.
4. Hold Fn in the Local Wispr window. **Fn press detected** should appear in Settings. Then test from another app.

The Accessibility indicator reports what macOS actually grants to the running app. This app is ad hoc signed; every rebuilt executable has a new identity, so an enabled entry for an older build may need to be removed and added again. No macOS privacy database is edited by the app. See [Apple’s explanation of signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).

If removing and adding the entry does not help, macOS’s supported `tccutil reset Accessibility com.geoecho.localwispr` command can clear only this app’s stale Accessibility decision. Quit the app first, then reopen it, request Accessibility from its Settings, and grant access again. This does not reset microphone, speech, or other apps’ permissions.

The small floating recorder does not take focus away from your current app. Click its stop button to finish, or its × button to cancel. Closing the main window leaves Local Wispr running in the menu bar. Quit through the menu bar or with Command + Q.

For a normal app installation in your user Applications folder:

```sh
zsh scripts/install.sh
```

## Preferences

- **Verbatim:** Apple’s transcript plus your explicit dictionary replacements, with no Qwen request.
- **Clean:** Remove fillers and false starts; fix punctuation while keeping your wording. This is the default.
- **Polished:** Improve grammar and wording while retaining your meaning.
- **Model:** Choose an installed Ollama model. Qwen 3.5 is selected by default. Qwen 2.5 is also supported.
- **Language:** English, Thai, Mandarin, Japanese, Korean, Spanish, French, German, Italian, Portuguese, Vietnamese, or Hindi. Availability depends on macOS’s installed on-device speech assets. Choose one language per recording.
- **Dictionary:** Add spelling hints, or exact abbreviation replacements as shown below.
- **Automatic paste:** Turn off to copy the completed dictation instead.
- **History:** Off by default. Dictations remain in memory for the current session. When enabled, up to 100 entries are saved locally. Disabling the setting removes saved history from disk. “Clear all” removes both current and saved history.

### Exact dictionary replacements

In **Settings → Your Dictionary**, put one rule on each line:

```text
CAD: coronary artery disease
HCM: hypertrophic cardiomyopathy
```

Saying **CAD** outputs exactly **coronary artery disease**. It does not ask Qwen to define CAD. Standalone replacements skip the model entirely, so they also work when Ollama is unavailable. Spoken acronyms recognized as `C A D` or `C.A.D.` are supported.

Rules are case-insensitive, match whole terms, and preserve the replacement text as you entered it. They work in Verbatim, Clean, and Polished modes. In longer dictations, matched terms are protected during AI cleanup and then restored as literal replacements. If the model changes or drops a protected term, the app keeps the original sentence with dictionary replacements instead. Replacements are not recursive.

The separators `:`, `->`, `→`, and `=` are accepted. Names and spelling hints without a separator can still be entered with commas. For example:

```text
CAD: coronary artery disease
HCM: hypertrophic cardiomyopathy
Alex, OpenAI
```

## Privacy and behavior

- Speech requests always set `requiresOnDeviceRecognition = true`; there is no remote speech fallback.
- Qwen receives only transcript text through the loopback address `http://127.0.0.1:11434`. The app does not expose a web server or accept remote model endpoints.
- Audio buffers are used in memory and are never written to disk.
- Dictations retain completed utterances across pauses. Recognition metadata and audio timing distinguish a new sentence from a revision to the current one. Empty final callbacks preserve prior text, and a finalized speech request can be renewed while recording continues.
- Saved transcripts, if enabled, are unencrypted JSON in `~/Library/Application Support/LocalWispr/history.json`; protect them with your normal Mac account and disk security.
- Model errors, timeouts, malformed JSON, empty results, severe truncation, and output token limits fall back to the original transcript. Original text remains available beside the edited result.
- Automatic paste uses Command + V and restores the previous clipboard after a short delay. It does not overwrite the clipboard if another app changes it during that delay. Copy-only mode intentionally leaves your transcript on the clipboard.
- If you switch to a different app during cleanup, the result is copied instead of pasted into the new app. Starting with the main window’s button copies the result; use the global shortcut from your destination app for automatic paste.
- Input Monitoring enables a passive global Fn listener; Accessibility can also authorize it and allows sending paste keystrokes. The app handles only Fn modifier changes and never blocks system keyboard events or records typed keys. macOS does not confirm that the destination accepted pasted text. The completed text is always available to copy in Local Wispr.

## Current limits

- Recordings finish automatically at **55 seconds**, within the legacy Apple Speech session limit. Start another dictation to continue.
- One selected speech language per recording; mixed-language accuracy depends on Apple Speech.
- Small local models can alter meaning. Use Verbatim for exact wording, and review Clean or Polished output where precision matters.
- Apple may need to download speech assets initially. If a language is unavailable, enable it under **System Settings → Keyboard → Dictation**, allow the download to finish, then reopen Local Wispr.
- The toggle shortcut is fixed to Control + Option + Space. If another app owns it, free the shortcut and restart Local Wispr. Holding Fn in other apps is a separate shortcut using Input Monitoring or Accessibility. Reconnect the listener or reopen the app after granting permission. The record button remains usable.
- This build is locally ad hoc signed, for this Mac; it is not a notarized distribution for other users.

## Build and verify

Requirements: Apple silicon, macOS 14 or later, Apple Command Line Tools, and Ollama for text cleanup. There are no third-party app dependencies and no package downloads.

```sh
zsh scripts/build.sh
zsh scripts/test.sh
zsh scripts/test.sh --integration
```

The integration test sends a sample dictation to both installed Qwen models. Microphone capture and automatic insertion require the macOS permissions above and a manual recording test.

For permission troubleshooting, launch the installed app with `--shortcut-status-file /absolute/path/status.json` and `--show-settings` using `open ... --args`. This optional diagnostic contains only permission booleans, the app path and version, shortcut registration, capture phase, and local/global Fn press counts. No transcripts or typed keys are included. A registered monitor alone does not prove that real Fn events are being received; the global count must increase during a test from another app.

Sources use Swift, SwiftUI, AppKit, AVFoundation, Speech, and Carbon. `scripts/build.sh` creates the app bundle, generates its native vector-derived icon, and signs and verifies the bundle. All build files stay in `.build` and `dist`.

The signing stage uses a temporary folder to avoid file-provider metadata in iCloud-backed Documents folders. The verified bundle is also packaged as `dist/Local Wispr.zip`. If macOS reports a signing error when opening the copy in Documents, use `scripts/install.sh` to copy it without that metadata to your user Applications folder.

References: [Apple on-device speech recognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition), [Ollama local chat API](https://docs.ollama.com/api/chat).
