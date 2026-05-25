# H264 解码问题排查

## 当前问题

错误码：`-12712` (kVTVideoDecoderBadDataErr)
发生位置：创建 CMFormatDescription 时

## SPS/PPS 分析

### 从 SDP 获取的参数
```
profile-level-id=640033
sprop-parameter-sets=Z2QAM6wVFKDUPabgICAoAAAfQAAHUwAg,aO48sA==
```

### 解码后的数据
```
SPS (24 bytes): 67640033ac1514a0d43da6e020202800001f400007530020
PPS (4 bytes):  68ee3cb0
```

### Profile 分析
- `0x64` = 100 = **H.264 High Profile**
- `0x00` = constraint flags
- `0x33` = 51 = **Level 5.1**

**Level 5.1 规格**:
- 最大分辨率: 4096x2304 @ 30fps
- 最大码率: 240 Mbps
- 这是一个非常高的 profile，主要用于 4K 视频

## 问题原因

iOS 模拟器和某些设备可能不支持 High Profile Level 5.1，特别是：
1. iOS 模拟器的硬件解码能力有限
2. 实际视频流可能不需要这么高的 profile
3. 摄像头配置可能不正确

## 解决方案

### 方案 1: 降低摄像头的 H.264 Profile（推荐）

在摄像头或 RTSP 服务器配置中：
- 将 Profile 改为 **Baseline** 或 **Main Profile**
- 将 Level 改为 **3.1** 或 **4.0**
- 推荐配置：`profile-level-id=42e01f` (Baseline Level 3.1)

### 方案 2: 使用真机测试

iOS 真机通常有更强的硬件解码能力，可能支持 High Profile Level 5.1。

### 方案 3: 软件解码（不推荐）

如果必须支持这个 profile，可以考虑使用 FFmpeg 进行软件解码，但会：
- 消耗更多 CPU
- 增加延迟
- 降低电池续航

## 验证方法

### 使用 VLC 测试
```bash
vlc rtsp://192.168.1.254:554/xxx.mov
```
查看 VLC 的编解码器信息，确认实际的视频参数。

### 使用 FFprobe 分析
```bash
ffprobe -v error -show_streams rtsp://192.168.1.254:554/xxx.mov
```

### 使用 FFmpeg 重新编码测试流
```bash
ffmpeg -i input.mp4 \
  -c:v libx264 \
  -profile:v baseline \
  -level 3.1 \
  -preset ultrafast \
  -tune zerolatency \
  -f rtsp rtsp://localhost:8554/test
```

## 下一步

1. 检查摄像头配置，降低 H.264 Profile
2. 或者在真机上测试
3. 如果问题依然存在，提供更多摄像头型号和配置信息
