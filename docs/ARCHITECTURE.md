# FlowVoice architecture

## One shell, swappable brains

Every path (local or cloud, Mac or iPhone) is the same four-stage shell:

```
   capture ──▶ transcribe ──▶ [needs cleanup?] ──▶ cleanup ──▶ inject
   (platform)   (provider)      (Core heuristic)   (provider)  (platform)
```

Only **capture** and **inject** are platform-specific. **transcribe** and
**cleanup** hide behind protocols so they can be local, cloud, or mixed.

## Module map

| Module | Depends on | Platform | Role |
|---|---|---|---|
| `FlowVoiceCore` | Foundation only | any | models, provider protocols, pipeline, cleanup heuristic |
| `apps/macos` | Core + AppKit/AVFoundation/ApplicationServices | macOS | hotkey, mic capture, AX text injection |
| `apps/ios` | Core + AVFoundation/Speech/UIKit | iOS | containing app + keyboard extension + App Group bridge |

Keeping `FlowVoiceCore` Foundation-only means `swift build` / `swift test`
run on Linux CI and both Apple platforms without a Mac in the loop.

## Provider contracts

**`TranscriptionProvider`** — `transcribe(AudioClip, DictationContext) -> Transcript`
- `LocalTranscriptionProvider` — wraps an injected engine closure (Parakeet via
  FluidAudio, or whisper.cpp via SwiftWhisper). Engine binding stays in the app
  so Core has no native deps.
- `CloudTranscriptionProvider` — OpenAI-compatible `audio/transcriptions`
  (Whisper / `gpt-4o-transcribe`), WAV multipart upload.

**`CleanupProvider`** — `cleanup(String, DictationContext) -> String`
- `OllamaCleanupProvider` — local `POST /api/chat` (default `qwen2.5:1.5b`).
- `CloudCleanupProvider` — Anthropic Messages API (default Claude Haiku); swap
  wire-types for OpenAI chat completions if preferred.

## Two design decisions taken straight from the research

1. **Batch, don't stream.** Like Wispr, we capture the whole utterance, then
   transcribe once — no token-by-token UI streaming. The LLM then rewrites the
   full transcript into what you *meant*.
2. **Cleanup only when messy.** `CleanupHeuristic.needsCleanup` gates the LLM so
   clean speech pays zero cleanup latency; only filler/stutter/run-on triggers
   the model. This is what keeps end-to-end latency near the sub-700ms target.

## Latency budget (target)

| Stage | Local (Apple Silicon) | Cloud |
|---|---|---|
| STT | ~150–250 ms (Parakeet) | network + model |
| Cleanup (when it runs) | ~140–250 ms (Qwen 1.5B) | network + model |
| Inject | few ms (AX) / ~100 ms (paste) | same |

Wispr reports sub-700 ms **p99** end-to-end (self-reported). Benchmark your
own stack early — see open question #4 in `BUILD_PLAN.md`.

## Privacy posture

- **Local path:** audio + context never leave the machine.
- **Cloud path:** audio (STT) and/or transcript (cleanup) are sent to the
  provider. `DictationContext` is only forwarded when a cloud provider is
  explicitly selected. Never commit API keys — see `.gitignore`.
