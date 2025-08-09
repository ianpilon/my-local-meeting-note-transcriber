import Foundation
import ScreenCaptureKit
import AVFoundation
#if canImport(AppKit)
import AppKit
#endif

final class AudioTranscriber: NSObject, SCStreamOutput {
    private let audioQueue = DispatchQueue(label: "com.meetingtranscriber.audio", qos: .userInitiated)

    private var stream: SCStream?
    private let systemWhisper = WhisperEngine()
    private var micWhisper: WhisperEngine?
    private var systemBuffersReceived: Int = 0
    private var micBuffersReceived: Int = 0
    
    // Mic capture (optional)
    var includeMicrophone: Bool = false
    private var micEngine: AVAudioEngine?
    private var micConverter: AVAudioConverter?

    private var audioConverter: AVAudioConverter?
    private let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                             sampleRate: 16_000,
                                             channels: 1,
                                             interleaved: false)!

    // UI callbacks for live transcript updates
    var onSystemTranscription: ((String) -> Void)?
    var onMicTranscription: ((String) -> Void)?
    // Lifecycle callbacks
    var onStarted: (() -> Void)?
    var onError: ((String) -> Void)?

    func start() {
        Task { [weak self] in
            guard let self else { return }

            // 1) Start Whisper engine for system audio (loads model if available)
            do {
                try await self.systemWhisper.start(onTranscription: { [weak self] text in
                    guard let self else { return }
                    fputs("[MeetingTranscriber] System transcription update (chars=\(text.count))\n", stdout)
                    DispatchQueue.main.async { self.onSystemTranscription?(text) }
                })
            } catch {
                fputs("[MeetingTranscriber] Whisper start failed: \(error)\n", stderr)
                DispatchQueue.main.async { self.onError?("Failed to start Whisper: \(error.localizedDescription)") }
                return
            }

            // 2) Start ScreenCaptureKit audio stream
            do {
                try await self.startSystemAudioCapture()
                fputs("[MeetingTranscriber] Capture started. Begin playing your meeting audio.\n", stdout)
                DispatchQueue.main.async { self.onStarted?() }
            } catch {
                fputs("[MeetingTranscriber] Failed to start capture: \(error)\n", stderr)
                DispatchQueue.main.async {
                    self.onError?("Failed to start system audio capture: \(error.localizedDescription)\n\nEnable 'Screen & System Audio Recording' for MeetingTranscriber in System Settings > Privacy & Security, then quit and reopen the app.")
                }
                if self.isScreenRecordingDenied(error) {
                    self.openScreenRecordingSettings()
                }
            }

            // 3) Optionally start microphone capture
            if self.includeMicrophone {
                do {
                    try await self.startMicrophoneCapture()
                    fputs("[MeetingTranscriber] Microphone capture enabled.\n", stdout)
                } catch {
                    fputs("[MeetingTranscriber] Failed to start microphone capture: \(error)\n", stderr)
                    DispatchQueue.main.async {
                        self.onError?("Failed to start microphone: \(error.localizedDescription)\n\nEnable 'Microphone' access for MeetingTranscriber in System Settings > Privacy & Security, then quit and reopen the app.")
                    }
                    self.openMicrophoneSettings()
                }
            }
        }
    }

    func stop() async {
        do {
            try await stream?.stopCapture()
        } catch {
            fputs("[MeetingTranscriber] Error stopping capture: \(error)\n", stderr)
        }
        systemWhisper.stop()
        micWhisper?.stop()
        stopMicrophoneCapture()
    }

    // MARK: - ScreenCaptureKit
    private func startSystemAudioCapture() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw NSError(domain: "MeetingTranscriber", code: -1, userInfo: [NSLocalizedDescriptionKey: "No display found"])        }

        let filter = SCContentFilter(display: display, excludingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        // Let the system choose optimal stream audio format; we'll normalize downstream

        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        self.stream = stream
        try await stream.startCapture()
    }

    // MARK: - SCStreamOutput
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        guard let pcm = convertToTargetPCMBuffer(sampleBuffer) else { return }
        systemBuffersReceived &+= 1
        if systemBuffersReceived <= 5 || systemBuffersReceived % 100 == 0 {
            let frames = Int(pcm.frameLength)
            fputs("[MeetingTranscriber] System buffer #\(systemBuffersReceived) frames=\(frames)\n", stdout)
        }
        systemWhisper.append(pcm)
    }

    // MARK: - System Settings helpers
    private func isScreenRecordingDenied(_ error: Error) -> Bool {
        let text = error.localizedDescription.lowercased()
        return text.contains("tcc") || (text.contains("screen") && text.contains("audio") && text.contains("record"))
    }

    private func openScreenRecordingSettings() {
        #if canImport(AppKit)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    private func openMicrophoneSettings() {
        #if canImport(AppKit)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    // MARK: - Conversion
    private func convertToTargetPCMBuffer(_ sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard CMSampleBufferIsValid(sampleBuffer),
              CMSampleBufferDataIsReady(sampleBuffer),
              let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            return nil
        }
        let sourceFormat = AVAudioFormat(cmAudioFormatDescription: formatDescription)

        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return nil }

        guard let sourcePCM = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(frameCount)) else { return nil }
        sourcePCM.frameLength = sourcePCM.frameCapacity

        // Copy from CMSampleBuffer into AVAudioPCMBuffer's AudioBufferList
        CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(frameCount), into: sourcePCM.mutableAudioBufferList)

        if sourceFormat.sampleRate == targetFormat.sampleRate &&
            sourceFormat.channelCount == targetFormat.channelCount &&
            sourceFormat.commonFormat == targetFormat.commonFormat &&
            sourceFormat.isInterleaved == targetFormat.isInterleaved {
            return sourcePCM
        }

        if audioConverter == nil || audioConverter?.inputFormat != sourceFormat {
            audioConverter = AVAudioConverter(from: sourceFormat, to: targetFormat)
        }
        guard let converter = audioConverter else { return nil }

        // Estimate capacity after resample
        let ratio = targetFormat.sampleRate / max(1.0, sourceFormat.sampleRate)
        let outCapacity = AVAudioFrameCount(ceil(Double(sourcePCM.frameLength) * ratio))
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else { return nil }

        var error: NSError?
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            outStatus.pointee = .haveData
            return sourcePCM
        }
        converter.convert(to: outBuffer, error: &error, withInputFrom: inputBlock)
        if let error = error {
            fputs("[MeetingTranscriber] Converter error: \(error.localizedDescription)\n", stderr)
            return nil
        }
        return outBuffer
    }

    // MARK: - Microphone capture
    private func startMicrophoneCapture() async throws {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else {
            throw NSError(domain: "MeetingTranscriber", code: -3, userInfo: [NSLocalizedDescriptionKey: "Microphone access denied"])
        }
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.inputFormat(forBus: 0)

        let micWhisper = WhisperEngine()
        self.micWhisper = micWhisper
        try await micWhisper.start(onTranscription: { [weak self] text in
            guard let self else { return }
            DispatchQueue.main.async { self.onMicTranscription?(text) }
        })

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            // Convert to target format and forward to whisper
            if let pcm = self.convertMicBufferToTarget(buffer, sourceFormat: inputFormat) {
                self.micBuffersReceived &+= 1
                if self.micBuffersReceived <= 5 || self.micBuffersReceived % 100 == 0 {
                    let frames = Int(pcm.frameLength)
                    fputs("[MeetingTranscriber] Mic buffer #\(self.micBuffersReceived) frames=\(frames)\n", stdout)
                }
                self.micWhisper?.append(pcm)
            }
        }

        self.micEngine = engine
        try engine.start()
    }

    private func stopMicrophoneCapture() {
        guard let engine = micEngine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        micEngine = nil
        micConverter = nil
    }

    private func convertMicBufferToTarget(_ buffer: AVAudioPCMBuffer, sourceFormat: AVAudioFormat) -> AVAudioPCMBuffer? {
        // Fast path if already target format
        if sourceFormat.sampleRate == targetFormat.sampleRate &&
            sourceFormat.channelCount == targetFormat.channelCount &&
            sourceFormat.commonFormat == targetFormat.commonFormat &&
            sourceFormat.isInterleaved == targetFormat.isInterleaved {
            return buffer
        }

        if micConverter == nil || micConverter?.inputFormat != sourceFormat {
            micConverter = AVAudioConverter(from: sourceFormat, to: targetFormat)
        }
        guard let converter = micConverter else { return nil }

        // Estimate capacity after resample
        let ratio = targetFormat.sampleRate / max(1.0, sourceFormat.sampleRate)
        let outCapacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio))
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else { return nil }

        var error: NSError?
        var sourceBuffer = buffer
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            outStatus.pointee = .haveData
            return sourceBuffer
        }
        converter.convert(to: outBuffer, error: &error, withInputFrom: inputBlock)
        if let error = error {
            fputs("[MeetingTranscriber] Mic converter error: \(error.localizedDescription)\n", stderr)
            return nil
        }
        return outBuffer
    }
}


