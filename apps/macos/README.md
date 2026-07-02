# FlowVoice — macOS menu-bar app

The Mac target is a menu-bar app that:

1. registers a **global hotkey** (hold to talk),
2. captures mic audio via **AVAudioEngine** at 16 kHz mono PCM,
3. runs `DictationPipeline` (STT → optional cleanup) from `FlowVoiceCore`,
4. **injects** the result into the frontmost app via a layered fallback.

The Swift files in `Sources/` are the platform layer. They are **not** part of
the SwiftPM package (they import AppKit / AVFoundation / ApplicationServices);
they belong to an Xcode app target that depends on `FlowVoiceCore`.

## Creating the Xcode project (Phase 0/1)

1. Xcode → **New Project → macOS → App** (SwiftUI or AppKit lifecycle), name
   it `FlowVoice`. Set it up as a menu-bar app (`LSUIElement = YES` in Info.plist,
   or `MenuBarExtra` in SwiftUI).
2. **File → Add Package Dependencies → Add Local…** and point at the repo root
   (`flowvoice/`). Add the `FlowVoiceCore` library to the app target.
3. Drag the files in `apps/macos/Sources/` into the target.
4. Add the STT engine package:
   - **Parakeet** (recommended, lowest latency): [FluidAudio](https://github.com/FluidInference/FluidAudio), or
   - **whisper.cpp**: [SwiftWhisper](https://github.com/exPHAT/SwiftWhisper).
   Implement the engine closure passed to `LocalTranscriptionProvider`.
5. Info.plist / entitlements:
   - `NSMicrophoneUsageDescription` — mic prompt string.
   - App Sandbox off (or add the needed exceptions) — Accessibility control of
     other apps is incompatible with a strict sandbox.
6. **Permissions the app must request at runtime:**
   - **Microphone** (AVCaptureDevice authorization).
   - **Accessibility** — System Settings → Privacy & Security → Accessibility.
     Required for `TextInjector`'s AX path and for reading cursor context.

## Wiring sketch

```swift
let stt = LocalTranscriptionProvider(identifier: "parakeet-tdt-v3") { pcm, rate, hints in
    try await parakeet.transcribe(pcm: pcm, sampleRate: rate, hints: hints)
}
let cleaner = OllamaCleanupProvider(model: "qwen2.5:1.5b")   // or CloudCleanupProvider(apiKey:)
let pipeline = DictationPipeline(transcriber: stt, cleaner: cleaner)

hotKey.onPressAndHold = { audio.start() }
hotKey.onRelease = {
    let clip = audio.stop()                       // AudioClip (16 kHz mono)
    let ctx  = AXContextReader.currentContext()    // app id + text before cursor
    let out  = try await pipeline.run(clip, context: ctx)
    TextInjector().inject(out.cleanedText)
}
```
