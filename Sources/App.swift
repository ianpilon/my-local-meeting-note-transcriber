import SwiftUI
import UniformTypeIdentifiers
import Foundation
#if canImport(AppKit)
import AppKit
#endif

@main
struct MeetingTranscriberApp: App {
    var body: some Scene {
        WindowGroup {
            MeetingTranscriberRootView()
                .frame(minWidth: 800, minHeight: 600)
                .background(
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.98, green: 0.99, blue: 1.0),
                            Color(red: 0.96, green: 0.98, blue: 0.99)
                        ]),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

private struct MeetingTranscriberRootView: View {
    // State
    @State private var isCapturing = false
    @State private var transcriptSystem: String = ""
    @State private var transcriptMic: String = ""
    @State private var entries: [TranscriptEntry] = []
    @State private var lastSystemCumulative: String = ""
    @State private var lastMicCumulative: String = ""
    @State private var duration: TimeInterval = 0
    @State private var participantCount: Int = 3
    @State private var showingExportDialog = false
    @State private var showingAlert = false
    @State private var alertMessage = ""
    @State private var includeMic: Bool = false

    // Timer
    @State private var timer: Timer?

    // Engine
    private let transcriber = AudioTranscriber()

    // Colors matching VivaNotes
    private let primaryColor = Color(red: 0.4, green: 0.2, blue: 0.8)
    private let surfaceElevated = Color.white
    private let textPrimary = Color(red: 0.1, green: 0.1, blue: 0.15)
    private let textSecondary = Color(red: 0.4, green: 0.4, blue: 0.5)
    private let textTertiary = Color(red: 0.6, green: 0.6, blue: 0.7)
    private let borderColor = Color(red: 0.9, green: 0.9, blue: 0.95)

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 8) {
                Text("Meeting Notes")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(textPrimary)

                Text("Real-time transcription for your meetings")
                    .font(.subheadline)
                    .foregroundColor(textSecondary)
            }
            .padding(.top, 40)
            .padding(.bottom, 32)

            // Main card
            VStack(spacing: 0) {
                // Card header
                VStack(spacing: 16) {
                    HStack {
                        Text("Live Transcript")
                            .font(.title2)
                            .fontWeight(.semibold)
                            .foregroundColor(textPrimary)

                        Spacer()

                        HStack(spacing: 12) {
                            if !entries.isEmpty {
                                Button(action: { showingExportDialog = true }) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.system(size: 12))
                                        Text("Export")
                                            .font(.system(size: 13))
                                    }
                                    .foregroundColor(textSecondary)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(6)
                            }

                            Toggle(isOn: $includeMic) {
                                Text("Include microphone")
                                    .font(.system(size: 13))
                                    .foregroundColor(textSecondary)
                            }
                            .toggleStyle(CheckboxToggleStyle())
                            .disabled(isCapturing)

                            // Recording controls
                            recordingControls
                        }
                    }

                    // Status bar
                    HStack(spacing: 24) {
                        HStack(spacing: 6) {
                            Image(systemName: "person.2")
                                .font(.system(size: 14))
                                .foregroundColor(textSecondary)
                            Text("\(participantCount) participants")
                                .font(.system(size: 13))
                                .foregroundColor(textSecondary)
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.system(size: 14))
                                .foregroundColor(textSecondary)
                            Text(formatDuration(duration))
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundColor(textSecondary)
                        }

                        if isCapturing {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 8, height: 8)
                                Text("Recording")
                                    .font(.system(size: 13))
                                    .foregroundColor(.red)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.red.opacity(0.1))
                            .cornerRadius(4)
                        }

                        Spacer()
                    }
                }
                .padding(24)
                .background(surfaceElevated)
                .overlay(
                    Rectangle()
                        .frame(height: 1)
                        .foregroundColor(borderColor),
                    alignment: .bottom
                )

                // Transcript content
                transcriptContent
                    .padding(24)
                    .background(surfaceElevated)
            }
            .background(surfaceElevated)
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 2)
            .padding(.horizontal, 32)

            Spacer()
        }
        .alert("Error", isPresented: $showingAlert) {
            Button("Open Settings") { openScreenRecordingSettings() }
            Button("Quit & Reopen") { quitAndReopen() }
            Button("OK") { }
        } message: {
            Text(alertMessage)
        }
        .fileExporter(
            isPresented: $showingExportDialog,
            document: TranscriptDocument(content: exportCombinedTranscript()),
            contentType: .plainText,
            defaultFilename: "meeting-transcript-\(Date().formatted(.iso8601.year().month().day()))"
        ) { result in
            switch result {
            case .success:
                break
            case .failure(let error):
                alertMessage = "Failed to export: \(error.localizedDescription)"
                showingAlert = true
            }
        }
        .onAppear {
            transcriber.onSystemTranscription = { text in
                self.transcriptSystem = text
                let delta = computeDelta(previous: lastSystemCumulative, current: text)
                if let newText = delta, !newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let entry = TranscriptEntry(time: duration, source: .system, text: newText)
                    entries.append(entry)
                }
                lastSystemCumulative = text
            }
            transcriber.onMicTranscription = { text in
                self.transcriptMic = text
                let delta = computeDelta(previous: lastMicCumulative, current: text)
                if let newText = delta, !newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let entry = TranscriptEntry(time: duration, source: .me, text: newText)
                    entries.append(entry)
                }
                lastMicCumulative = text
            }
            transcriber.onStarted = {
                isCapturing = true
            }
            transcriber.onError = { message in
                alertMessage = message
                showingAlert = true
                isCapturing = false
                stopTimer()
            }
        }
    }

    // MARK: - Views
    @ViewBuilder
    private var recordingControls: some View {
        if !isCapturing {
            Button(action: startCapture) {
                HStack(spacing: 6) {
                    Image(systemName: "mic")
                        .font(.system(size: 12))
                    Text("Start Recording")
                        .font(.system(size: 13))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.red)
                .cornerRadius(6)
            }
            .buttonStyle(PlainButtonStyle())
        } else {
            Button(action: stopCapture) {
                HStack(spacing: 4) {
                    Image(systemName: "stop")
                        .font(.system(size: 12))
                    Text("Stop")
                        .font(.system(size: 13))
                }
                .foregroundColor(textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(borderColor, lineWidth: 1)
                )
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    @ViewBuilder
    private var transcriptContent: some View {
        if entries.isEmpty && !isCapturing {
            VStack(spacing: 16) {
                Image(systemName: "mic")
                    .font(.system(size: 48))
                    .foregroundColor(textTertiary.opacity(0.5))

                Text("Start recording to capture system audio and transcribe in real-time")
                    .font(.subheadline)
                    .foregroundColor(textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(entries) { entry in
                        entryRow(entry)
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(maxHeight: 400)
        }
    }

    // MARK: - Actions
    private func startCapture() {
        transcriber.includeMicrophone = includeMic
        transcriber.start()
        isCapturing = true
        duration = 0
        startTimer()
        entries.removeAll()
        lastSystemCumulative = ""
        lastMicCumulative = ""
    }

    private func stopCapture() {
        Task { await transcriber.stop() }
        isCapturing = false
        stopTimer()
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            duration += 1
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }
}

// MARK: - Export Document
private struct TranscriptDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var content: String

    init(content: String) {
        self.content = content
    }

    init(configuration: ReadConfiguration) throws {
        content = ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: content.data(using: .utf8) ?? Data())
    }
}

// MARK: - App helpers
private func openScreenRecordingSettings() {
#if canImport(AppKit)
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
#endif
}

private func quitAndReopen() {
#if canImport(AppKit)
    let appURL = Bundle.main.bundleURL
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    task.arguments = [appURL.path]
    try? task.run()
    NSApplication.shared.terminate(nil)
#endif
}

// MARK: - Helpers
private extension MeetingTranscriberRootView {
    func sourceBubble(title: String, systemImage: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(color.opacity(0.1))
                Image(systemName: systemImage).foregroundColor(color)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.caption)
                    .foregroundColor(textSecondary)
                Text(text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .font(.system(size: 16))
                    .foregroundColor(textPrimary)
            }
        }
    }

    func exportCombinedTranscript() -> String {
        entries
            .map { "[\(formatDuration($0.time))] \($0.source.displayLabel): \($0.text)" }
            .joined(separator: "\n")
    }
    
    func computeDelta(previous: String, current: String) -> String? {
        if current.isEmpty { return nil }
        if previous.isEmpty { return current }
        // Longest common prefix approach (robust to minor edits)
        let prefixLen = longestCommonPrefixLength(previous, current)
        if prefixLen >= previous.count {
            let startIdx = current.index(current.startIndex, offsetBy: prefixLen)
            let suffix = String(current[startIdx...])
            return suffix
        }
        // If model rewrote text, fall back to entire current minus already emitted tail heuristic
        return nil
    }
    
    func longestCommonPrefixLength(_ a: String, _ b: String) -> Int {
        var count = 0
        var ia = a.startIndex
        var ib = b.startIndex
        while ia < a.endIndex && ib < b.endIndex && a[ia] == b[ib] {
            count += 1
            ia = a.index(after: ia)
            ib = b.index(after: ib)
        }
        return count
    }
    
    func entryRow(_ entry: TranscriptEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Avatar by source
            ZStack {
                Circle().fill(entry.source.color.opacity(0.1))
                Image(systemName: entry.source.systemImage).foregroundColor(entry.source.color)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("[\(formatDuration(entry.time))]")
                        .font(.caption)
                        .foregroundColor(textTertiary)
                    Text(entry.source.displayLabel)
                        .font(.caption)
                        .foregroundColor(textSecondary)
                }
                Text(entry.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .font(.system(size: 16))
                    .foregroundColor(textPrimary)
            }
        }
    }
}

// MARK: - Models
private enum TranscriptSourceType {
    case system
    case me
    
    var displayLabel: String {
        switch self {
        case .system: return "System Audio"
        case .me: return "Me"
        }
    }
    var systemImage: String {
        switch self {
        case .system: return "speaker.wave.2.fill"
        case .me: return "person.fill"
        }
    }
    var color: Color {
        switch self {
        case .system: return Color(red: 0.4, green: 0.2, blue: 0.8)
        case .me: return .blue
        }
    }
}

private struct TranscriptEntry: Identifiable {
    let id = UUID()
    let time: TimeInterval
    let source: TranscriptSourceType
    let text: String
}


