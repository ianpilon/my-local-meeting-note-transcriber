## Session Memory

### Project
- **Name**: `MeetingTranscriber`
- **OS**: macOS (darwin 24.6.0)
- **Goal**: Run the app, restyle UI to match `VivaNotes-macOS-mic-only`, and fix runtime issues.

### Timeline of Changes
- **Fixed build issue**: SwiftPM module cache mismatch.
  - Cleaned `.build`, reset package, rebuilt successfully.
- **UI overhaul** to mirror VivaNotes design.
  - Gradient background, header, card layout, status bar (participants, timer, recording badge).
  - Styled Start/Stop controls; transcript scroll area; export via `FileDocument`.
  - Window: hidden title bar and content-size resizing.
- **Engine integration** with improved lifecycle.
  - Added callbacks `onStarted`, `onError` in `AudioTranscriber`.
  - UI only shows Recording after `onStarted`; errors surfaced via alert.
- **Permissions fix** for ScreenCaptureKit.
  - Opened Screen Recording settings; reset TCC so macOS re-prompted.
  - After approval, recording works.

### Files Edited
- `Sources/App.swift`
  - Replaced minimal UI with VivaNotes-style layout; added export and timer; wired callbacks and alerts.
- `Sources/AudioTranscriber.swift`
  - Added `onStarted` and `onError`; invoked them on start success/failure.

### Build/Run Commands Used
```bash
# Initial build (failed due to module cache mismatch)
./build.sh

# Clean and reset, then rebuild and run
rm -rf .build && swift package reset && swift build -c debug && ./build.sh && open "MeetingTranscriber.app"

# Relaunch helper
osascript -e 'tell application "MeetingTranscriber" to activate'

# Open Screen Recording privacy settings
open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"

# Reset Screen Recording permission for bundle id
tccutil reset ScreenCapture com.example.MeetingTranscriber
```

### How to Run
```bash
cd "/Users/ianpilon/Desktop/scratch backup 2/MeetingTranscriber"
./build.sh && open "MeetingTranscriber.app"
```
If prompted, approve "MeetingTranscriber" in System Settings > Privacy & Security > Screen Recording.

### Notes & Limitations
- Transcript UI currently shows one aggregated string from system audio.
- VivaNotes features like per-entry list, partial text, and pause/resume are not yet ported.
- Uses ScreenCaptureKit (system audio); requires Screen Recording permission.
- Bundle id: `com.example.MeetingTranscriber`; changing it will require re-granting permission.

### Next Steps (Optional)
- Port VivaNotes transcript list with speakers, timestamps, partial text, pause/resume.
- Add selector for display/window/app capture.
- Persist transcripts and sessions.
- Toggle between microphone and system-audio capture.
