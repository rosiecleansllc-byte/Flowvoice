# FlowVoice — Handoff / Kickoff Brief

*For a fresh Claude Code (or Codex) session running locally on the Mac. Self-contained: assumes no prior context.*

---

## What we're building

**FlowVoice** — a local-first voice-dictation app, an open alternative to Wispr Flow.
Hold a hotkey, speak, and cleaned-up text is injected into whatever app is focused.
Speech-to-text and LLM cleanup run **locally by default** (nothing leaves the machine),
with an optional **cloud** path (Claude / OpenAI) for higher accuracy.

- Target repo: `https://github.com/rosiecleansllc-byte/Flowvoice`
- Platforms: macOS (menu-bar app, full functionality) + iPhone (constrained — see below)

## How it works (verified research)

Wispr Flow is an OS-level layer with a **two-stage pipeline**: STT model → LLM cleanup
(fine-tuned Llama) → inject into the focused app via macOS Accessibility APIs. It does
**not** stream word-by-word — it captures the whole utterance, then transcribes and
rewrites into "what you meant." Target latency: sub-700ms p99. It's cloud-only; FlowVoice's
edge is doing the same thing **locally**.

Full details + citations are in `docs/BUILD_PLAN.md` and `docs/ARCHITECTURE.md` in the repo.

## Current state

- The `Flowvoice` GitHub repo may still be **empty**. The scaffold currently lives in the
  `rosie-gdrive-sync` repo on branch `claude/whisperflow-clone-research-u9330m` under
  `flowvoice/` (also draft PR #21 there).
- **Step 0 — seed the repo** (run once, from the Mac, if `Flowvoice` is empty):
  ```bash
  cd ~
  rm -rf flowvoice-seed
  git clone https://github.com/rosiecleansllc-byte/rosie-gdrive-sync.git flowvoice-seed
  cd flowvoice-seed
  git checkout claude/whisperflow-clone-research-u9330m
  git subtree split --prefix=flowvoice -b flowvoice-extract
  git push https://github.com/rosiecleansllc-byte/Flowvoice.git flowvoice-extract:main
  ```
- Then clone `Flowvoice` fresh and work there.

## What's already in the scaffold

```
Package.swift                 # SwiftPM — FlowVoiceCore (Foundation-only, builds on CI)
Sources/FlowVoiceCore/
  Models/DictationModels.swift        # AudioClip, DictationContext, Transcript, DictationResult
  Transcription/                      # TranscriptionProvider protocol + Local + Cloud impls
  Cleanup/                            # CleanupProvider protocol + Ollama + Cloud(Claude) impls
                                      #   + CleanupHeuristic (run LLM only when messy)
  Pipeline/DictationPipeline.swift    # wires STT -> optional cleanup, raw-text fallback
Tests/FlowVoiceCoreTests/            # pipeline tests with mock providers
apps/macos/Sources/                  # HotKeyManager, AudioCapture, TextInjector (NOT in SPM build)
apps/ios/                            # AppGroupBridge + README (keyboard-sandbox constraint)
docs/                                # BUILD_PLAN.md, ARCHITECTURE.md
```

**Architecture principle:** capture + inject are platform code; STT + cleanup hide behind
`TranscriptionProvider` / `CleanupProvider` protocols, so local vs cloud (or a mix) is a
config choice. `FlowVoiceCore` is deliberately Foundation-only so `swift build`/`swift test`
run anywhere; native/AppKit code lives under `apps/` for Xcode targets.

## First task: verify the Core

```bash
cd Flowvoice
swift build
swift test
```
Both should pass. If not, fix compile errors in `FlowVoiceCore` first — it was authored
without a Swift toolchain available, so treat a clean build as the first milestone.

## Phase 0 — Mac spike (prove the end-to-end loop)

Goal: hold hotkey → record → transcribe → paste text into the frontmost app.

1. New Xcode project: **macOS → App**, name `FlowVoice`, menu-bar style
   (`MenuBarExtra` in SwiftUI, or `LSUIElement=YES`).
2. Add the local package: **Add Package Dependencies → Add Local…** → the repo root →
   add `FlowVoiceCore` to the app target.
3. Drag `apps/macos/Sources/{HotKeyManager,AudioCapture,TextInjector}.swift` into the target.
4. Wire STT — start simplest: **whisper.cpp** via
   [SwiftWhisper](https://github.com/exPHAT/SwiftWhisper) (download a small ggml model).
   Implement the engine closure passed to `LocalTranscriptionProvider`.
5. Skip cleanup for Phase 0 (pass `cleaner: nil` to `DictationPipeline`), and use
   `TextInjector`'s clipboard-paste path first (most reliable).
6. Info.plist / permissions:
   - `NSMicrophoneUsageDescription`
   - Request **Accessibility** permission at launch (`TextInjector.ensureAccessibilityPermission()`)
   - App Sandbox off (AX control of other apps needs it off, or add exceptions)

Wiring sketch:
```swift
let stt = LocalTranscriptionProvider(identifier: "whisper-cpp") { pcm, rate, hints in
    try await whisper.transcribe(pcm: pcm, sampleRate: rate)   // your SwiftWhisper call
}
let pipeline = DictationPipeline(transcriber: stt)             // no cleaner yet
hotKey.onActivate = { /* toggle: start capture, or stop+run pipeline+inject */ }
```

## Phase 1+ (later)

- Swap whisper.cpp → **Parakeet** (FluidAudio) for lower latency; add the AXUIElement
  injection path with clipboard/keystroke fallback.
- **Phase 2:** cleanup layer — `OllamaCleanupProvider(model: "qwen2.5:1.5b")`
  (`ollama pull qwen2.5:1.5b`), gated by `CleanupHeuristic`. Add cloud provider behind the
  same protocol (`CloudCleanupProvider(apiKey:)` for Claude).
- **Phase 3:** per-app formatting, read cursor context via AX, latency tuning.
- **Phase 4 (hard):** iPhone. Custom keyboards **cannot** access the mic — the containing
  app records + transcribes, writes to an **App Group** container, keyboard reads + inserts.
  Validate App Store review early. See `apps/ios/README.md`.

## Constraints & gotchas

- **iOS keyboard sandbox:** no mic, no network, no shared-container *write* from the keyboard
  (read only). Record in the app, not the keyboard. This is a hard Apple limit.
- **macOS Accessibility permission** is mandatory for text injection and context reading.
- **Never commit API keys** — `.gitignore` already excludes `.env`, `Secrets.xcconfig`,
  and model files (`*.gguf`, `*.bin`, `*.mlmodelc`).
- **Two Macs:** the repo syncs via GitHub (`git pull`/`push`); Xcode, Ollama models, and STT
  model files are set up once per machine (not synced).

## Open questions to resolve while building

1. Measure real end-to-end latency of the fully local stack on Apple Silicon — can it hit
   sub-700ms without cloud?
2. Current (2026) cloud STT + cleanup latency/cost (Whisper API vs gpt-4o-transcribe vs
   Realtime; Claude vs GPT) — get fresh pricing before committing to the cloud path.
3. Does App Store review permit the record-in-app-then-keyboard-insert pattern?

## License

MIT (`LICENSE` in repo).
