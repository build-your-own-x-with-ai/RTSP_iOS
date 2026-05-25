# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

iOS RTSP video player with hardware-accelerated H.264 decoding and real-time rendering.

## Architecture

```
RTSP Client (TCP) → RTP Receiver (UDP) → NAL Parser → H.264 Decoder (VideoToolbox) → Video Renderer (AVSampleBufferDisplayLayer)
```

### Key Components

- **RTSPClient**: RTSP protocol implementation (OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN)
- **RTPReceiver**: UDP listener using NWListener for receiving RTP packets
- **NALUnitParser**: H.264 NAL unit parser supporting STAP-A and FU-A fragmentation
- **H264Decoder**: Hardware decoder using VideoToolbox (VTDecompressionSession)
- **VideoRenderer**: Renders decoded frames using AVSampleBufferDisplayLayer

## Build & Run

```bash
# Build for simulator
xcodebuild -project RTSP.xcodeproj -scheme RTSP -configuration Debug build -destination 'platform=iOS Simulator,name=iPhone 17'

# Build for device (requires code signing)
xcodebuild -project RTSP.xcodeproj -scheme RTSP -configuration Debug build -destination 'generic/platform=iOS'
```

## Common Development Tasks

### Testing RTSP Connection

Default URL: `rtsp://192.168.1.254/xxx.mov`

The app connects to a LIVE555 RTSP server streaming H.264 video at 848x480, ~30 FPS.

### Debugging Video Issues

Key debug logs to watch:
- `📺` prefix: Display layer status and frame info
- `ℹ️` prefix: General info (RTSP, RTP, decoding)
- `❌` prefix: Errors

Important status codes:
- `displayLayer.status=0`: Rendering (good)
- `displayLayer.status=1`: Failed (bad - needs investigation)

### Known Issues

1. **Display Layer Status=1**: The display layer sometimes enters failed state after first frame
   - Current workaround: Flush and retry
   - Root cause: Investigating timebase/timing issues

2. **FPS Calculation**: Must update `@Published` properties on main thread

## Technical Details

### H.264 NAL Unit Types
- Type 7: SPS (Sequence Parameter Set)
- Type 8: PPS (Picture Parameter Set)
- Type 5: IDR (Instantaneous Decoder Refresh - keyframe)
- Type 1: Non-IDR slice
- Type 24: STAP-A (Single Time Aggregation Packet)
- Type 28: FU-A (Fragmentation Unit)

### RTP Timestamp
- Timescale: 90000 Hz (H.264 standard)
- Used for presentation time: `CMTime(value: timestamp, timescale: 90000)`

### AVSampleBufferDisplayLayer Requirements
- Needs `controlTimebase` for timing control
- Needs valid `presentationTimeStamp` in each sample buffer
- Queue management: Check `isReadyForMoreMediaData` before enqueuing

## Code Style

- Use `async/await` for asynchronous operations
- Use `actor` for thread-safe state management
- Prefix debug prints with emoji for easy filtering
- Keep RTSP/RTP protocol logging verbose for debugging

## Testing

Currently manual testing only. Run on real device for best results (simulator has limited video rendering support).
