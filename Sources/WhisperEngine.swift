import Foundation
import AVFoundation
import SwiftWhisper

/// Minimal streaming wrapper around SwiftWhisper using a rolling audio window.
/// - Expects 16 kHz mono float32 PCM input buffers.
final class WhisperEngine {
    private let transcriptionQueue = DispatchQueue(label: "com.meetingtranscriber.whisper.transcription", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var isTranscribingWindow = false

    private var whisper: Whisper?

    // Rolling audio window (in samples)
    private let sampleRate: Int = 16_000
    private let windowSeconds: Int = 60
    private var audioWindow: [Float] = []

    // Callback
    private var onTranscriptionHandler: ((String) -> Void)?

    // State
    private var started = false

    func start(onTranscription: @escaping (String) -> Void) async throws {
        guard !started else { return }
        self.onTranscriptionHandler = onTranscription

        // Ensure model exists locally, then load it
        let modelURL = try await ensureModelAvailable()
        self.whisper = Whisper(fromFileURL: modelURL)

        // Start periodic transcription over the rolling window
        startTimer()
        started = true
    }

    func stop() {
        timer?.cancel()
        timer = nil
        started = false
        isTranscribingWindow = false
        onTranscriptionHandler = nil
        audioWindow.removeAll(keepingCapacity: false)
        whisper = nil
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?.pointee else { return }
        let frameCount = Int(buffer.frameLength)
        if frameCount <= 0 { return }

        let samples = Array(UnsafeBufferPointer(start: channelData, count: frameCount))
        transcriptionQueue.async { [weak self] in
            guard let self else { return }
            self.audioWindow.append(contentsOf: samples)
            // Clamp to window size
            let maxSamples = self.sampleRate * self.windowSeconds
            if self.audioWindow.count > maxSamples {
                self.audioWindow.removeFirst(self.audioWindow.count - maxSamples)
            }
        }
    }

    // MARK: - Private
    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: transcriptionQueue)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1))
        timer.setEventHandler { [weak self] in
            self?.transcribeCurrentWindow()
        }
        timer.resume()
        self.timer = timer
    }

    private func transcribeCurrentWindow() {
        if isTranscribingWindow { return }
        guard let whisper = whisper else { return }
        let frames = audioWindow
        if frames.count < sampleRate / 2 { // need at least 0.5s of audio
            return
        }
        isTranscribingWindow = true

        Task.detached(priority: .userInitiated) { [frames, weak self, whisper] in
            do {
                let segments = try await whisper.transcribe(audioFrames: frames)
                let text = segments.map { $0.text }.joined()
                if let onTranscription = self?.onTranscriptionHandler {
                    DispatchQueue.main.async { onTranscription(text) }
                }
            } catch {
                // Swallow errors during streaming to keep UI running
                fputs("[MeetingTranscriber] Whisper transcribe error: \(error)\n", stderr)
            }
            await self?.markTranscriptionFinished()
        }
    }

    @MainActor
    private func markTranscriptionFinished() {
        transcriptionQueue.async { [weak self] in
            self?.isTranscribingWindow = false
        }
    }

    private func ensureModelAvailable() async throws -> URL {
        let fm = FileManager.default
        let appSupport = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appending(path: "MeetingTranscriber", directoryHint: .isDirectory)

        if !fm.fileExists(atPath: appSupport.path) {
            try fm.createDirectory(at: appSupport, withIntermediateDirectories: true)
        }

        let modelFilename = "ggml-base.en.bin"
        let modelURL = appSupport.appendingPathComponent(modelFilename)
        if fm.fileExists(atPath: modelURL.path) {
            return modelURL
        }

        // Download model (~140 MB). This runs once, then cached.
        let downloadURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin?download=true")!
        let (tempURL, response) = try await URLSession.shared.download(from: downloadURL)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "MeetingTranscriber", code: -2, userInfo: [NSLocalizedDescriptionKey: "Failed to download Whisper model"])
        }
        // Move into place
        if fm.fileExists(atPath: modelURL.path) { try? fm.removeItem(at: modelURL) }
        try fm.moveItem(at: tempURL, to: modelURL)
        return modelURL
    }
}


