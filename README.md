# MeetingTranscriber (macOS)

Real-time, on-device meeting transcription for macOS. Captures system audio (e.g., Zoom, YouTube, Meet) and, optionally, your microphone, then transcribes locally using Whisper via SwiftWhisper. The UI shows an interleaved timeline with timestamps and speaker labels: "System Audio" and "Me".

## Features
- System audio capture using ScreenCaptureKit
- Optional microphone capture (checkbox)
- On-device transcription using Whisper (no cloud), via SwiftWhisper
- Interleaved timeline with timestamps and labels (System Audio / Me)
- Export transcript to plain text

## Requirements
- macOS 13 Ventura or newer (Apple Silicon recommended)
- Xcode Command Line Tools / Swift 5.9+
- Internet on first run to download a Whisper model (~140 MB)

## Build and Run
Recommended (creates a proper .app bundle):

```bash
cd MeetingTranscriber
zsh build.sh
open MeetingTranscriber.app
```

Alternative (build only):

```bash
swift build -c debug
```

Note: The build.sh script also ad-hoc codesigns the app bundle so you can grant privacy permissions.

## First-Run Permissions
When you start recording, macOS will prompt for:
- Screen & System Audio Recording: required for system audio
- Microphone: required if you enable the "Include microphone" checkbox

If you need to change these later:
- System Settings > Privacy & Security > Screen & System Audio Recording > enable "MeetingTranscriber"
- System Settings > Privacy & Security > Microphone > enable "MeetingTranscriber"
After changing, quit and reopen the app.

## Usage
1. Launch the app
2. (Optional) Check "Include microphone" if you want your voice in the transcript
3. Click "Start Recording"
4. Play your meeting/video; speak if mic is enabled
5. Watch the interleaved transcript populate with entries like:
   - [00:12] System Audio: ...
   - [00:18] Me: ...
6. Click "Export" to save as a .txt file

## Whisper Model
On first use, the app downloads ggml-base.en.bin from Hugging Face and caches it at:
~/Library/Application Support/MeetingTranscriber/ggml-base.en.bin
Delete this file to force a re-download.

## Troubleshooting
- No system audio transcription
  - Ensure permission is granted under Screen & System Audio Recording
  - Make sure some audio is actually playing on your Mac
  - Quit and reopen the app after granting permission
- Microphone not appearing
  - Enable the "Include microphone" checkbox and grant Microphone permission
- Model download fails
  - Check your network; restarting the app will retry the download
- Stale build/module cache errors
  - rm -rf .build && zsh build.sh

## Development Notes
- Swift Package Manager project; main target `MeetingTranscriber`
- Dependencies:
  - SwiftWhisper (https://github.com/exPHAT/SwiftWhisper)
- Codesigning:
  - The build script ad-hoc signs by default. To use a real identity (helps persist TCC permissions across rebuilds), set:

```bash
export CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)"
zsh build.sh
```

— Made for fast, local transcription on macOS.
