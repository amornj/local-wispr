# Local Wispr

A native Mac dictation app. Apple Speech turns your voice into text **on this Mac**. Local Qwen models tidy up the transcript. The preview includes the inference engine and in-app model downloads. No account, API key, subscription, or remote AI service is required.

## Download the Mac preview

[**Download the Mac installer (DMG)**](https://github.com/amornj/local-wispr/releases/download/localwispr2-v1.3.0-preview/Local-Wispr-1.3.0-macOS-universal-preview.dmg) · [App ZIP](https://github.com/amornj/local-wispr/releases/download/localwispr2-v1.3.0-preview/Local-Wispr-1.3.0-macOS-universal-preview.zip) · [Release notes](https://github.com/amornj/local-wispr/releases/tag/localwispr2-v1.3.0-preview)

Requires macOS 14 or later. The download includes Apple silicon and Intel executables and the local Ollama engine. Users do not need Terminal, Homebrew, Command Line Tools, or a separate Ollama installation.

**Preview:** this app is locally signed, not Apple-notarized. macOS may require manual first-launch approval in Privacy & Security; follow [Apple’s instructions](https://support.apple.com/guide/mac-help/mh40616/mac). A Developer ID and notarization are still needed for a normal verified distribution. The app does not disable or change system security protections.

1. Download the DMG and drag **Local Wispr** into **Applications**. Open it.
2. Click **Download** beside **Qwen 2.5** or **Qwen 3.5** in the app. The engine is already included.
3. Allow Microphone and Speech Recognition. For Fn in other apps and automatic paste, enable Input Monitoring / Accessibility through Local Wispr Settings, and reopen if macOS requests it.
4. Put your cursor in another app. Hold **Fn / Globe (🌐)** while speaking, then release to finish. **Control + Option + Space** also toggles recording.

Existing local Qwen models are detected automatically. If only Qwen 2.5 is installed, it is selected. If both Qwen 2.5 and Qwen 3.5 are installed, both appear in Settings. Your existing valid model choice is preserved; a fresh setup prefers Qwen 3.5 when it is available. New models downloaded externally are detected without restarting.

The small floating recorder keeps your current app focused. Click its stop button to finish, or × to cancel. Closing the main window leaves Local Wispr running in the menu bar; quit with Command + Q. Fn only ends recordings it started. Release during microphone or permission setup cancels that start.

If Fn also opens emoji or Apple Dictation, set **System Settings → Keyboard → Press 🌐 key to → Do Nothing**.

### Troubleshooting Fn permissions

Fn works in the Local Wispr window without global keyboard access. For other apps, open **Settings → Enable Fn in other apps**, enable **Input Monitoring**, and use **Quit & Reopen** if macOS asks. **Accessibility** can also authorize global Fn and enables automatic paste. The Capture page only prompts for missing microphone and speech permissions.

Use **Reconnect Fn listener** after granting access. If a local rebuild leaves an enabled Accessibility entry that no longer matches this version, remove its old entry, add the installed app shown by **Show the installed app in Finder**, and switch it on again. Preview builds are ad hoc signed, so a rebuilt executable can require a fresh grant. See [Apple’s explanation of signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).

If needed, macOS’s supported `tccutil reset Accessibility com.geoecho.localwispr` clears only this app’s stale Accessibility decision. Quit the app first and grant access again after reopening; it does not reset microphone, speech, or other apps’ permissions.

## Preferences

- **Verbatim:** Apple’s transcript plus your explicit dictionary replacements, with no Qwen request.
- **Clean:** Remove fillers and false starts; fix punctuation while keeping your wording. This is the default.
- **Polished:** Improve grammar and wording while retaining your meaning.
- **Model:** Choose an installed local Qwen 2.5 or Qwen 3.5 text model. Only installed, local choices appear; cloud and remote models are excluded.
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
- The preview is ad hoc signed and not notarized. macOS first-launch approval and the normal microphone / speech / keyboard permissions are still required.

## Build and verify

For source builds: macOS 14+, Apple Command Line Tools, Python 3, and curl. The release build downloads the pinned Ollama Mac runtime and verifies its published SHA-256. The distributed app is compiled and self-contained; these build tools are not needed by users.

```sh
zsh scripts/build.sh             # Fast development build; uses an installed local engine
zsh scripts/test.sh
zsh scripts/test.sh --integration # Requires the two local Qwen fixtures
zsh scripts/build.sh --release   # Universal app + bundled runtime + DMG + ZIP
zsh scripts/verify-release.sh    # Checksums, signatures, architectures, isolated engine startup
```

The integration test sends a sample dictation to both installed Qwen models. Microphone capture and automatic insertion require the macOS permissions above and a manual recording test.

For permission troubleshooting, launch the installed app with `--shortcut-status-file /absolute/path/status.json` and `--show-settings` using `open ... --args`. This optional diagnostic contains only permission booleans, the app path and version, shortcut registration, capture phase, and local/global Fn press counts. No transcripts or typed keys are included. A registered monitor alone does not prove that real Fn events are being received; the global count must increase during a test from another app.

Sources use Swift, SwiftUI, AppKit, AVFoundation, Speech, and Carbon. `LocalRuntime` starts the bundled local-only Ollama engine if no compatible local service is running, and stops only the server it owns when the app quits. `scripts/build.sh --release` creates the Universal app, preserves runtime licenses, signs nested code and the app, and builds the DMG and ZIP. Build files stay in `.build` and `dist`.

The signing stage uses a temporary folder to avoid file-provider metadata in iCloud-backed Documents folders. The verified bundle is also packaged as `dist/Local Wispr.zip`. If macOS reports a signing error when opening the copy in Documents, use `scripts/install.sh` to copy it without that metadata to your user Applications folder.

References: [Apple on-device speech recognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition), [Ollama local chat API](https://docs.ollama.com/api/chat).

## Publishing from localwispr2

Commit the release source, run the release build and artifact checks, then `zsh scripts/release.sh`. This publishes a **prerelease** tagged `localwispr2-v1.3.0-preview`, targeting the exact current commit on this branch, with DMG, ZIP, checksums, and a source/runtime manifest. Release builds must come from a clean commit. Downloads belong to the GitHub Release; large binaries and model weights are not committed to Git.

`LOCAL_WISPR_SIGN_IDENTITY` optionally selects an installed signing identity instead of ad hoc signing. A stable verified distribution additionally needs Apple Developer ID signing and notarization; this preview pipeline deliberately does not claim notarization. See [Apple’s distribution guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution).
