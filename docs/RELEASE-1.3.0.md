Download **Local-Wispr-1.3.0-macOS-universal-preview.dmg**, drag **Local Wispr** to **Applications**, and open it. Choose **Download** beside Qwen 2.5 or Qwen 3.5 in the app. The local inference engine is included; users do not need Terminal, Homebrew, Apple Command Line Tools, or a separate Ollama installation.

This is a **preview**, built from the `localwispr2` branch. It is locally signed, **not Apple-notarized**. macOS may require manual first-launch approval in Privacy & Security. Follow [Apple’s instructions](https://support.apple.com/guide/mac-help/mh40616/mac). A Developer ID and notarization are still needed for a standard verified release; this preview does not disable or alter Gatekeeper.

What’s included:

- Native Mac app for Apple silicon and Intel, requiring macOS 14 or later.
- Bundled Ollama v0.40.19 runtime, verified against its published SHA-256 and shipped with its licenses.
- One-click in-app downloads of `qwen2.5:0.5b` and `qwen3.5:0.8b`, with progress and retry support.
- Automatic discovery of existing local Qwen 2.5 and Qwen 3.5 models. If only 2.5 is installed, it is selected. If both are installed, both appear in Settings. An existing valid user selection is preserved.
- Hold Fn to dictate and release to finish, plus Control + Option + Space to toggle recording.
- On-device speech recognition, sentence preservation across pauses, and exact dictionary replacements such as `CAD: coronary artery disease`.

On first use, allow Microphone and Speech Recognition. For Fn in other apps and automatic paste, grant Input Monitoring and Accessibility in Settings. These are normal macOS user approvals; they cannot be pre-granted in an app download. Apple may also need to download on-device speech assets for the selected language. Recordings finish at 55 seconds.

Only local Qwen text models are offered; cloud and remote models are excluded. Models download from the registry once, after the user clicks Download. Audio is not saved, and dictation processing stays on the Mac. Existing Ollama services are reused; otherwise the app starts and owns its bundled local-only engine.

Both CPU architectures are included and statically verified. The bundled-engine startup is tested with an empty model directory on Apple silicon; Intel hardware recording has not been tested in this workspace. Download `SHA256SUMS` to verify the installer or ZIP. `release-manifest.json` identifies the source commit and runtime version.
