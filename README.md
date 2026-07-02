# FlowVoice

**Local-first voice dictation with AI cleanup that types into any app — macOS + iPhone.**

An open alternative to Wispr Flow. Hold a hotkey, speak, and cleaned-up text is
injected into whatever app is focused. Speech-to-text and LLM cleanup run
**locally** by default (nothing leaves your machine), with an optional
**cloud** path (Claude / OpenAI) for higher accuracy.

> **Working name.** `FlowVoice` is a placeholder — rename freely
> (`git grep -l FlowVoice | xargs sed -i '' 's/FlowVoice/YourName/g'`).

---

## ⚠️ Repo note (read first)

This scaffold currently lives inside the `rosie-gdrive-sync` repo under
`flowvoice/` because the session that generated it could not mint a new
GitHub repo. **This is meant to be its own repository.** To extract it:

```bash
# from the rosie-gdrive-sync checkout
git subtree split --prefix=flowvoice -b flowvoice-extract
# then, in a fresh empty repo:
git pull /path/to/rosie-gdrive-sync flowvoice-extract
# or use git filter-repo --subdirectory-filter flowvoice
```

Everything under `flowvoice/` is self-contained (its own `Package.swift`,
`LICENSE`, `.gitignore`) so the split produces a clean, standalone project.

---

## What's here

```
flowvoice/
├── Package.swift              # SwiftPM package — the shared, buildable Core
├── Sources/FlowVoiceCore/     # Foundation-only, cross-platform, provider-based
│   ├── Models/                # Shared value types (audio, transcript, result)
│   ├── Transcription/         # STT provider protocol + local/cloud impls
│   ├── Cleanup/               # LLM cleanup protocol + Ollama/cloud impls
│   └── Pipeline/              # DictationPipeline — wires STT → cleanup
├── Tests/FlowVoiceCoreTests/  # Pipeline test with mock providers
├── apps/
│   ├── macos/                 # Menu-bar app sources (hotkey, capture, inject)
│   └── ios/                   # Containing app + keyboard extension bridge
└── docs/
    ├── BUILD_PLAN.md          # The full research-backed plan
    └── ARCHITECTURE.md        # How the pieces fit; provider contracts
```

**`FlowVoiceCore` is the heart** and is deliberately Foundation-only so it
builds on Linux CI and both Apple platforms. Platform code (AppKit,
AVFoundation, ApplicationServices, UIKit) lives under `apps/` and is wired
into Xcode targets that depend on `FlowVoiceCore` — it is intentionally *not*
part of the SwiftPM build so `swift build` stays green everywhere.

## Build & test the Core

```bash
cd flowvoice
swift build
swift test
```

## The two runtime paths

| | Local (default) | Cloud |
|---|---|---|
| **STT** | Parakeet (FluidAudio) / whisper.cpp | OpenAI Whisper / GPT-4o-transcribe |
| **Cleanup** | Qwen 2.5 1.5B on Ollama | Claude / OpenAI |
| **Wins** | private, offline, $0 marginal | accuracy, zero model management |
| **Costs** | needs Apple Silicon, model mgmt | per-minute API fees, network |

Both share the same capture → transcribe → cleanup → inject shell. STT and
cleanup sit behind protocols (`TranscriptionProvider`, `CleanupProvider`), so
switching or mixing (e.g. local STT + cloud cleanup) is a config change.

## Roadmap

See [`docs/BUILD_PLAN.md`](docs/BUILD_PLAN.md). Short version:

- **Phase 0** — Mac spike: hotkey + mic + whisper.cpp + clipboard paste. ⬅ *next*
- **Phase 1** — Real menu-bar app: Parakeet STT + AXUIElement injection.
- **Phase 2** — Cleanup layer (Ollama) + cloud provider behind the protocol.
- **Phase 3** — Per-app formatting, cursor-context reading, latency tuning.
- **Phase 4** — iPhone: containing app records/transcribes → App Group → keyboard.

## License

MIT — see [`LICENSE`](LICENSE).
