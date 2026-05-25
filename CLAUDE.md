# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is an iOS application for RTSP (Real-Time Streaming Protocol) functionality, built with SwiftUI. The project implements a custom RTSP client to stream and display video from RTSP servers.

**Bundle Identifier**: `com.polaroid.RTSP`  
**Deployment Target**: iOS 26.5  
**Language**: Swift with SwiftUI

## Project Structure

```
RTSP_iOS/
├── RTSP/
│   ├── RTSPApp.swift           # Main app entry point
│   ├── ContentView.swift       # Root view
│   ├── Models/                 # Data models
│   │   ├── PlaybackState.swift
│   │   ├── RTSPMessage.swift
│   │   ├── SDPInfo.swift
│   │   └── DebugMessage.swift
│   ├── Network/                # RTSP/RTP networking
│   │   └── RTSPClient.swift
│   ├── ViewModels/             # Business logic
│   │   └── RTSPPlayerViewModel.swift
│   ├── Views/                  # SwiftUI views
│   │   ├── PlayerView.swift
│   │   └── DebugConsoleView.swift
│   └── Assets.xcassets/        # App assets
├── RTSP.xcodeproj/             # Xcode project
└── RTSP.pcapng                 # Network capture file (RTSP protocol reference)
```

## Build Commands

### Build the project
```bash
xcodebuild -project RTSP.xcodeproj -scheme RTSP -configuration Debug build
```

### Build for specific simulator
```bash
xcodebuild -project RTSP.xcodeproj -scheme RTSP -configuration Debug build -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Clean build artifacts
```bash
xcodebuild -project RTSP.xcodeproj -scheme RTSP clean
```

## Implementation Status

### ✅ Phase 1: Basic Architecture and RTSP Protocol (COMPLETED)
- Data models (PlaybackState, RTSPMessage, SDPInfo, DebugMessage)
- RTSPClient with TCP socket connection
- RTSP command implementation (OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN)
- SDP parsing
- Basic UI (PlayerView, DebugConsoleView)
- RTSPPlayerViewModel for state management

### 🚧 Phase 2: RTP Reception and H.264 Parsing (TODO)
- RTPReceiver for UDP socket
- RTP packet header parsing
- H.264 NAL unit extraction
- NALUnitParser for fragmentation handling

### 🚧 Phase 3: VideoToolbox Decoding (TODO)
- H264Decoder using VTDecompressionSession
- SPS/PPS extraction from SDP
- CMVideoFormatDescription creation
- NAL unit to CVPixelBuffer decoding

### 🚧 Phase 4: Video Rendering and UI Polish (TODO)
- VideoRenderer with AVSampleBufferDisplayLayer
- VideoDisplayView (UIViewRepresentable)
- Playback controls
- Statistics display
- Error handling

## Architecture

The app follows a layered architecture:

1. **UI Layer (SwiftUI)**
   - PlayerView: Main interface with URL input, playback controls, video display
   - DebugConsoleView: Shows RTSP/RTP messages for debugging

2. **ViewModel Layer**
   - RTSPPlayerViewModel: Coordinates all components, manages state, publishes UI updates

3. **Network Layer**
   - RTSPClient (Actor): Handles RTSP protocol over TCP
   - RTPReceiver (TODO): Handles RTP packets over UDP

4. **Decoder Layer (TODO)**
   - H264Decoder: Uses VideoToolbox for hardware-accelerated H.264 decoding

5. **Renderer Layer (TODO)**
   - VideoRenderer: Displays decoded frames using AVSampleBufferDisplayLayer

## Key Technical Details

### RTSP Protocol Flow
Based on the captured RTSP.pcapng file:
1. OPTIONS → 200 OK (query server capabilities)
2. DESCRIBE → 200 OK + SDP (get media description with H.264 parameters)
3. SETUP → 200 OK + Session ID (establish session, negotiate transport)
4. PLAY → 200 OK + RTP-Info (start playback)
5. RTP packets deliver H.264 video stream

### SDP Parsing
- Extracts video track information
- Parses H.264 codec parameters (profile-level-id, sprop-parameter-sets)
- Identifies control URLs for SETUP command

### Actor Isolation
- RTSPClient is an actor for thread-safe network operations
- Use `setDebugMessageHandler` to set callbacks from MainActor context
- All UI updates must happen on @MainActor

### SwiftUI Compatibility
- Use `Color(red:green:blue:)` instead of `Color(UIColor.systemGray6)`
- Use `.textInputAutocapitalization(.never)` for iOS 26.5
- Avoid importing UIKit in SwiftUI views

## Development Notes

- The project uses SwiftUI with modern Swift concurrency features (`actor`, `async/await`)
- String catalogs are preferred for localization
- The `.pcapng` file contains reference RTSP traffic from VLC for protocol analysis
- Currently implements RTSP handshake; video decoding and rendering are next steps

## Testing

### Manual Testing
1. Ensure RTSP server is accessible (e.g., `rtsp://192.168.1.254:554/xxx.mov`)
2. Run app in simulator
3. Enter RTSP URL
4. Tap "播放" (Play) button
5. Check debug console for RTSP messages

### Expected Behavior (Current Phase)
- App connects to RTSP server
- Completes OPTIONS, DESCRIBE, SETUP, PLAY handshake
- Debug console shows all RTSP requests and responses
- Status shows "播放中" (Playing)

## Common Issues

### Build Errors
- **Missing Combine import**: Add `import Combine` to files using `@Published`
- **Actor isolation**: Use `await` when calling actor methods from MainActor
- **UIColor not found**: Use `Color(red:green:blue:)` instead of UIColor in SwiftUI

### Runtime Issues
- **Connection failed**: Check RTSP server is reachable and port 554 is open
- **Invalid response**: Verify RTSP URL format is correct
- **Timeout**: Increase network timeout or check firewall settings

## Next Steps

1. Implement RTPReceiver to receive video packets over UDP
2. Parse RTP headers and extract H.264 NAL units
3. Implement H264Decoder using VideoToolbox
4. Create VideoRenderer to display decoded frames
5. Add playback controls (pause, stop, reconnect)
6. Implement statistics tracking (FPS, bitrate, packet loss)

## References

- RFC 2326: RTSP Protocol
- RFC 3550: RTP Protocol  
- RFC 6184: RTP Payload Format for H.264 Video
- Apple VideoToolbox Documentation
- RTSP.pcapng: Captured VLC RTSP session for reference
