# FlowVoice — iPhone

## The hard constraint (verified against Apple docs)

iOS **custom keyboard extensions are sandboxed** and:

- have **NO microphone access** — even with "Allow Full Access" enabled;
- have **no network** and **cannot write** to the app-group container by
  default (reading is allowed).

So you **cannot** record + transcribe from inside the keyboard. The only
viable architecture — the one **Wispr Flow itself uses** — is:

```
┌─────────────────────────┐        App Group         ┌────────────────────┐
│  Containing app          │  shared container (R/W)  │  Keyboard extension │
│  • records mic           │ ───────────────────────▶ │  • reads latest text│
│  • runs STT + cleanup    │   writes DictationResult │  • inserts on tap   │
└─────────────────────────┘                          └────────────────────┘
```

The containing app does the work; the keyboard just inserts the result via
`textDocumentProxy.insertText(_:)`.

## Targets

1. **FlowVoice (app)** — records with AVAudioEngine, transcribes, cleans up,
   writes the result to the shared container (`AppGroupBridge`).
   - STT options: **Apple Speech** (`SFSpeechRecognizer` / `SpeechAnalyzer`,
     on-device, zero bundling — easiest start) or a bundled Whisper/Parakeet.
   - Cleanup: bundled small LLM, or `CloudCleanupProvider` from `FlowVoiceCore`.
2. **FlowVoiceKeyboard (extension)** — `UIInputViewController` with a mic
   button. On tap it reads the latest `DictationResult` from `AppGroupBridge`
   and calls `textDocumentProxy.insertText(result.cleanedText)`.

## Setup notes

- Create an **App Group** (e.g. `group.com.yourorg.flowvoice`) and enable it on
  **both** targets (Signing & Capabilities).
- Keyboard `Info.plist`: `RequestsOpenAccess = YES` only if you need the
  keyboard to reach the network directly (usually not — the app does the work).
- `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` on
  the **app** target.
- ⚠️ **Validate App Store review early** for the record-in-app-then-insert UX
  before investing heavily — this was not confirmed in research.

## UX reality

You do **not** get "hold a key in any app and speak" like on Mac. Realistic
flow: user switches to the FlowVoice keyboard, taps mic (which hands off to /
opens the app to record), then the cleaned text is inserted into the field.
