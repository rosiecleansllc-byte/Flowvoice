import XCTest
@testable import FlowVoiceCore

// Mock providers let us test pipeline logic without real models or network.

private struct MockTranscriber: TranscriptionProvider {
    let identifier = "mock-stt"
    let text: String
    func isAvailable() async -> Bool { true }
    func transcribe(_ clip: AudioClip, context: DictationContext) async throws -> Transcript {
        Transcript(rawText: text, confidence: 0.9, latency: 0.05)
    }
}

private struct MockCleaner: CleanupProvider {
    let identifier = "mock-cleanup"
    let onCleanup: @Sendable (String) -> String
    var didRun: (@Sendable () -> Void)?
    func isAvailable() async -> Bool { true }
    func cleanup(_ rawText: String, context: DictationContext) async throws -> String {
        didRun?()
        return onCleanup(rawText)
    }
}

private struct ThrowingCleaner: CleanupProvider {
    let identifier = "throwing-cleanup"
    func isAvailable() async -> Bool { true }
    func cleanup(_ rawText: String, context: DictationContext) async throws -> String {
        throw DictationError.cleanupFailed("boom")
    }
}

private func clip(_ bytes: Int = 3200) -> AudioClip {
    AudioClip(pcm16: Data(repeating: 0, count: bytes))
}

final class DictationPipelineTests: XCTestCase {

    func testEmptyAudioThrows() async {
        let pipeline = DictationPipeline(transcriber: MockTranscriber(text: "hi"))
        do {
            _ = try await pipeline.run(AudioClip(pcm16: Data()))
            XCTFail("expected emptyAudio")
        } catch DictationError.emptyAudio {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testCleanTranscriptSkipsCleanup() async throws {
        let ran = Ran()
        let cleaner = MockCleaner(onCleanup: { $0 + " [CLEANED]" }, didRun: { ran.mark() })
        let pipeline = DictationPipeline(
            transcriber: MockTranscriber(text: "This is a clean sentence."),
            cleaner: cleaner
        )
        let result = try await pipeline.run(clip())
        XCTAssertFalse(result.didCleanup)
        XCTAssertEqual(result.cleanedText, "This is a clean sentence.")
        XCTAssertFalse(ran.value, "cleanup must not run on clean input")
    }

    func testMessyTranscriptTriggersCleanup() async throws {
        let cleaner = MockCleaner(onCleanup: { _ in "cleaned output" }, didRun: nil)
        let pipeline = DictationPipeline(
            transcriber: MockTranscriber(text: "um so like i i wanted to uh say something"),
            cleaner: cleaner
        )
        let result = try await pipeline.run(clip())
        XCTAssertTrue(result.didCleanup)
        XCTAssertEqual(result.cleanedText, "cleaned output")
    }

    func testCleanupFailureFallsBackToRaw() async throws {
        let pipeline = DictationPipeline(
            transcriber: MockTranscriber(text: "um uh messy messy input here"),
            cleaner: ThrowingCleaner()
        )
        let result = try await pipeline.run(clip())
        XCTAssertFalse(result.didCleanup)
        XCTAssertEqual(result.cleanedText, "um uh messy messy input here")
    }

    func testCleanupFailurePropagatesWhenIntolerant() async {
        let pipeline = DictationPipeline(
            transcriber: MockTranscriber(text: "um uh messy messy input here"),
            cleaner: ThrowingCleaner(),
            options: .init(cleanupWhenNeededOnly: true, tolerateCleanupFailure: false)
        )
        do {
            _ = try await pipeline.run(clip())
            XCTFail("expected cleanupFailed")
        } catch DictationError.cleanupFailed {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testNoCleanerPassesRawThrough() async throws {
        let pipeline = DictationPipeline(transcriber: MockTranscriber(text: "um uh raw"))
        let result = try await pipeline.run(clip())
        XCTAssertFalse(result.didCleanup)
        XCTAssertEqual(result.cleanedText, "um uh raw")
    }

    func testHeuristicDetectsFillerAndRepeats() {
        XCTAssertTrue(CleanupHeuristic.needsCleanup("um hello"))
        XCTAssertTrue(CleanupHeuristic.needsCleanup("the the cat"))
        XCTAssertTrue(CleanupHeuristic.needsCleanup("you know it works"))
        XCTAssertFalse(CleanupHeuristic.needsCleanup("Hello there, this works."))
    }
}

/// Tiny thread-safe flag for asserting whether a closure ran.
private final class Ran: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func mark() { lock.lock(); flag = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}
