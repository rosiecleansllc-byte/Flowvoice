# Building a Wispr Flow Clone — Research-Backed Build Plan

*Voice dictation with AI cleanup that types into any app, on macOS + iPhone. Local-first (Ollama) and cloud (Claude/OpenAI) paths.*

---

## 1. How Wispr Flow actually works (verified)

Wispr Flow is **not** an in-app widget and **not** streaming word-by-word ASR. It's an **OS-level layer** with a **two-stage cloud pipeline**:

1. **Capture** — grabs microphone audio while you hold a hotkey.
2. **Stage 1 — Speech-to-text.** A proprietary (undisclosed) ASR model transcribes the raw audio. Runs internally in <200ms; it is *not* streamed to your screen token-by-token.
3. **Stage 2 — LLM cleanup.** Fine-tuned **Meta Llama** models "enhance" the transcript: remove filler/stutters, fix punctuation/capitalization, format lists, adapt tone. This is the "wait, understand, then write what you *meant*" behavior. Recoverable via "Undo AI edit," which proves the two-stage design.
4. **Inject** — writes the cleaned text into whatever app is focused, using **macOS Accessibility (AXUIElement) APIs**. It also *reads* context near your cursor (nearby text, proper nouns, app metadata, even variable/file names in IDEs) to improve accuracy — and adapts formatting per app (e.g. strips trailing periods in iMessage/Slack/WhatsApp).

**Key facts that shape your clone:**
- **It's cloud-only.** Transcription and cleanup happen on Wispr's servers (hosted on Baseten). Context read locally is *sent to the cloud*. No offline mode. → *This is exactly the part you can improve on by going local.*
- **Latency target: sub-700ms end-to-end at p99** (not p50/p90). The Llama cleanup step generates 100+ tokens in <250ms. This is the bar to aim at, though it's a self-reported engineering target, not an independent benchmark.
- **Mac requires Accessibility permission** in System Settings for context-awareness + injection to work.

---

## 2. The iPhone reality check (read this before dreaming big)

This is the **hard constraint**, and it's verified against Apple's own docs:

- iOS **custom keyboard extensions run in a sandbox** with **NO microphone access**, and by default **no network** and **no writing** to the shared app-group container (reading is allowed).
- Even with **"Allow Full Access"** enabled (`RequestsOpenAccess=true` + user toggle), **microphone recording from the keyboard is still blocked** by Apple.
- **Therefore the only viable pattern** — and it's the one **Wispr itself uses** — is:
  > **The containing app records + transcribes → writes text to an App Group shared container → the custom keyboard reads it and inserts it.**

So on iPhone you cannot get the seamless "hold a key in any app and speak" that you get on Mac. The realistic UX is: tap your custom keyboard's mic button → it opens/triggers the host app (or the keyboard shows text produced by a recent host-app session) → text lands in the field. This is a genuine platform limitation, not a design choice.

**iOS transcription options:**
- **Apple's on-device Speech framework** (`SFSpeechRecognizer` / newer `SpeechAnalyzer`) — free, on-device, no model to bundle. Easiest path.
- **Bundled Whisper/Parakeet** (whisper.cpp via SwiftWhisper, or Parakeet via FluidAudio) — better/more consistent accuracy, larger app, more work.
- Cleanup on iPhone: either a small bundled LLM, or call your cloud API (Claude/OpenAI).

⚠️ *Not verified:* whether App Store review permits an always-on/background dictation app. Check current App Store Review Guidelines before investing in the iOS side.

---

## 3. Local STT + LLM landscape (verified)

**Speech-to-text engines**, best to consider:

| Engine | Notes | Best for |
|---|---|---|
| **NVIDIA Parakeet (TDT v3)** | ~190ms latency, INT8 ~640MB, **beats Whisper large-v3 on WER** (~6.3% vs ~7.4%) at a fraction of the size. Default engine in `local-dictation` & VoiceInk (via FluidAudio). | **Lowest latency — recommended default on Apple Silicon** |
| **whisper.cpp** | On-device Whisper, Metal/GPU accelerated on Apple Silicon (~7–10x real-time). Selectable models (Tiny 75MB → Large-v3-Turbo 1.5GB). ANE accel is optional/aspirational (needs Core ML encoder). | Accuracy, portability, model choice |
| **faster-whisper** | CTranslate2 reimpl, up to **4x faster than openai/whisper** at same accuracy; int8 quantization runs CPU-only. Python-based. | Server/CPU, batch, Python stacks |
| **distil-whisper** | ~6x faster, ~50% smaller than Whisper. | Speed when you can trade a little accuracy |

**LLM cleanup (the "Wispr magic"), local:**
- Runs great on **Ollama** with a small model — **Qwen 2.5 1.5B (Q4_K_M GGUF, ~1GB)** is the proven choice. Adds ~140–250ms.
- **Trick from `local-dictation`:** only run the LLM when the text is *genuinely messy* (filler, stutters, run-ons). Clean speech skips the LLM entirely → saves latency.

**⚠️ Important nuance about "on Ollama":** Ollama runs the **LLM cleanup** step beautifully. But Ollama is **not** the right tool for the **STT** step — Parakeet/whisper.cpp run *alongside* Ollama, not inside it. So "a local model on Ollama that does what Wispr does" = **Parakeet/whisper.cpp for speech (separate) + Qwen/Llama on Ollama for cleanup.**

**You are not starting from zero.** Three open-source macOS apps already do ~80% of this and are explicit Wispr Flow alternatives — use them as reference architectures (and mine their code):
- **VoiceInk** (GPL v3, macOS 14.4+, 100% offline by default; whisper.cpp + Parakeet; opt-in cloud polishing).
- **local-dictation** (Apple Silicon only; Parakeet default; nothing leaves the Mac).
- **whisper-glass** (menu-bar, whisper.cpp + SwiftWhisper; documents the exact injection fallback chain).

*(Note: GPL v3 code like VoiceInk is reference-only unless you also GPL your project — read the license before copying code.)*

---

## 4. macOS implementation blueprint (verified components)

The whole Mac app is a **menu-bar Swift app**. The pieces:

1. **Global hotkey** — register a system-wide hotkey (Carbon `RegisterEventHotKey` or a Swift wrapper like HotKey/KeyboardShortcuts) so you can trigger from any app.
2. **Audio capture** — **AVAudioEngine at 16kHz mono PCM**. (whisper-glass uses 3s chunks with 0.5s overlap for streaming feel.)
3. **STT** — Parakeet (via FluidAudio) or whisper.cpp. Feed it the PCM buffer.
4. **Cleanup** — optional call to Ollama (`http://localhost:11434`) with Qwen/Llama, gated on "is this messy."
5. **Text injection — layered fallback** (this is the verified robust pattern):
   - **Accessibility API first** — `AXUIElementSetAttributeValue` on the focused element (`kAXFocusedUIElementAttribute` → set `kAXValue` / insert). Direct, cleanest.
   - **Clipboard + paste fallback** — `NSPasteboard` + synthesize `Cmd+V`.
   - **Keystroke fallback** — `CGEvent` keyboard simulation, char by char.
6. **Permissions** — request **Accessibility** (for injection/context) and **Microphone** up front; guide the user through System Settings.

---

## 5. The two build paths, side by side

### Path A — Local-first (Ollama)
```
[Global hotkey] → [AVAudioEngine 16kHz mono]
      → [Parakeet TDT / whisper.cpp]  (on-device STT)
      → [Qwen 2.5 1.5B or Llama on Ollama]  (cleanup, only if messy)
      → [AXUIElement → clipboard+paste → CGEvent]  (inject)
```
- **Wins:** privacy (nothing leaves the machine), $0 marginal cost, works offline.
- **Costs:** you manage models + updates; accuracy ceiling is the open models; needs Apple Silicon for good latency.

### Path B — Cloud (Claude / OpenAI)
```
[Same capture + injection shell]
      → STT: OpenAI Whisper API / GPT-4o-transcribe / Realtime API
      → Cleanup: Claude (Haiku for speed) or GPT-4o-mini
```
- **Wins:** higher accuracy, zero local model management, no GPU needed, easiest to ship.
- **Costs:** per-minute API fees, network-latency risk, audio leaves the device.

**⚠️ Not verified — confirm before committing:** exact current (2026) per-minute costs and real-world latency of GPT-4o-transcribe vs Whisper API vs Realtime API, and Claude vs GPT for cleanup. The research flagged these figures as needing a fresh pricing check.

**Recommended architecture:** build the **capture + inject shell once**, put STT and cleanup behind a **provider interface** with `local` and `cloud` implementations. Then Path A and Path B are just config, and users can mix (e.g. local STT + cloud cleanup, which is what VoiceInk allows).

---

## 6. Suggested phased roadmap

- **Phase 0 — Spike (days):** Menu-bar app + global hotkey + AVAudioEngine + whisper.cpp → clipboard-paste injection. Prove the loop end-to-end with the *simplest* injection.
- **Phase 1 — Real Mac app:** Swap in Parakeet for latency; add AXUIElement injection with fallback chain; add Accessibility/mic permission flows.
- **Phase 2 — Cleanup layer:** Wire Ollama (Qwen 2.5 1.5B), add "only if messy" gating and an Undo. Add the provider interface + cloud (Claude/OpenAI) as an alternative backend.
- **Phase 3 — Polish:** per-app formatting rules, context-reading near cursor, model picker, latency tuning toward the sub-700ms target.
- **Phase 4 — iPhone (optional, harder):** Containing app records + transcribes (start with Apple Speech framework) → App Group container → custom keyboard reads + inserts. Validate against App Store review early.

---

## 7. Repo recommendation

**Create a new, dedicated repo.** `rosie-gdrive-sync` is a Google-Drive-sync project; a Wispr clone is an unrelated multi-target codebase (macOS app + iOS app + keyboard extension + shared Swift core + optional Python/Ollama tooling). Mixing them makes both harder to build, version, and reason about.

- **Structure:** a **monorepo** for the Apple side makes sense — one Xcode workspace/SPM package with modules: `Core` (STT + cleanup provider protocols, injection), `MacApp` (menu-bar target), `iOSApp` (containing app), `Keyboard` (extension), sharing `Core` + an App Group.
- **Suggested name:** something like `flowvoice`, `echotype`, `open-flow`, or `localwhisperer` — pick your brand.

---

## 8. Open questions to resolve before/while building
1. Which exact ASR model Wispr uses in production is undisclosed — your Parakeet/Whisper choice is the closest open substitute (and Parakeet actually beats Whisper large-v3 on WER).
2. Current cloud STT + cleanup latency/cost (2026) — get fresh pricing.
3. App Store policy on background/always-on dictation for the iOS keyboard pattern.
4. Measured end-to-end latency of the *fully local* stack on your specific Mac — can it hit sub-700ms without cloud? Benchmark early.

---

## Sources (primary/verified)
- Wispr design blog: https://wisprflow.ai/post/designing-a-natural-and-useful-voice-interface
- Wispr technical challenges: https://wisprflow.ai/post/technical-challenges
- Baseten case study: https://www.baseten.co/resources/customers/wispr-flow/
- Wispr context-awareness docs: https://docs.wisprflow.ai/articles/4678293671-feature-context-awareness
- Smart Formatting docs: https://docs.wisprflow.ai/articles/5373093536-how-do-i-use-smart-formatting-and-backtrack
- faster-whisper: https://github.com/SYSTRAN/faster-whisper
- VoiceInk: https://github.com/beingpax/VoiceInk
- local-dictation: https://github.com/tristan-mcinnis/local-dictation
- whisper-glass: https://github.com/6missedcalls/whisper-glass
- Apple AXUIElement: https://developer.apple.com/documentation/applicationservices/axuielement
- Apple custom-keyboard open access: https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard
- Apple keyboard sandbox forum: https://developer.apple.com/forums/thread/742601
