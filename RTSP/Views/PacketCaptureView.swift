import SwiftUI
import Combine

struct PacketCaptureView: View {
    @ObservedObject var capture: PacketCapture
    @State private var selectedPacket: CapturedPacket?
    @State private var showExportSheet = false

    var body: some View {
        VStack(spacing: 0) {
            // 工具栏
            HStack {
                Button(action: {
                    if capture.isCapturing {
                        capture.stopCapture()
                    } else {
                        capture.startCapture()
                    }
                }) {
                    HStack {
                        Image(systemName: capture.isCapturing ? "stop.circle.fill" : "record.circle")
                            .foregroundColor(capture.isCapturing ? .red : .blue)
                        Text(capture.isCapturing ? "停止捕获" : "开始捕获")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(8)
                }

                Button(action: {
                    capture.clearCapture()
                }) {
                    HStack {
                        Image(systemName: "trash")
                        Text("清空")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(8)
                }

                Spacer()

                // 过滤器
                Menu {
                    Button("全部") { capture.filterType = nil }
                    Button("RTSP") { capture.filterType = .rtsp }
                    Button("RTP") { capture.filterType = .rtp }
                    Button("RTCP") { capture.filterType = .rtcp }
                } label: {
                    HStack {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                        Text(filterLabel)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(8)
                }

                Button(action: {
                    showExportSheet = true
                }) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("导出")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(8)
                }
            }
            .padding()

            // 统计信息
            HStack(spacing: 20) {
                StatItem(title: "总数", value: "\(capture.statistics.totalPackets)")
                StatItem(title: "RTSP", value: "\(capture.statistics.rtspPackets)")
                StatItem(title: "RTP", value: "\(capture.statistics.rtpPackets)")
                StatItem(title: "字节", value: formatBytes(capture.statistics.totalBytes))
                StatItem(title: "码率", value: String(format: "%.1f kbps", capture.statistics.averageBitrate / 1000))
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            Divider()

            // 数据包列表
            if capture.filteredPackets.isEmpty {
                VStack {
                    Spacer()
                    Image(systemName: "network")
                        .font(.system(size: 60))
                        .foregroundColor(.gray)
                    Text(capture.isCapturing ? "等待数据包..." : "点击\"开始捕获\"开始抓包")
                        .foregroundColor(.gray)
                        .padding()
                    Spacer()
                }
            } else {
                List(capture.filteredPackets) { packet in
                    PacketRow(packet: packet)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedPacket = packet
                        }
                }
                .listStyle(PlainListStyle())
            }
        }
        .sheet(item: $selectedPacket) { packet in
            PacketDetailView(packet: packet)
        }
        .sheet(isPresented: $showExportSheet) {
            ExportView(capture: capture)
        }
    }

    private var filterLabel: String {
        if let filter = capture.filterType {
            switch filter {
            case .rtsp: return "RTSP"
            case .rtp: return "RTP"
            case .rtcp: return "RTCP"
            }
        }
        return "全部"
    }

    private func formatBytes(_ bytes: Int) -> String {
        if bytes < 1024 {
            return "\(bytes) B"
        } else if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024)
        } else {
            return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
        }
    }
}

struct StatItem: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline)
            Text(title)
                .font(.caption)
                .foregroundColor(.gray)
        }
    }
}

struct PacketRow: View {
    let packet: CapturedPacket

    var body: some View {
        HStack(spacing: 12) {
            // 序号和方向
            VStack {
                Text(packet.directionIcon)
                    .font(.title2)
                    .foregroundColor(packet.direction == .outgoing ? .blue : .green)
            }
            .frame(width: 30)

            // 时间
            Text(packet.timeInfo)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.gray)
                .frame(width: 90, alignment: .leading)

            // 类型
            Text(typeLabel)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(typeColor.opacity(0.2))
                .foregroundColor(typeColor)
                .cornerRadius(4)

            // 信息
            VStack(alignment: .leading, spacing: 2) {
                Text(packet.displayInfo)
                    .font(.system(.body, design: .monospaced))
                Text("\(packet.sourceIP):\(packet.sourcePort) → \(packet.destIP):\(packet.destPort)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.gray)
            }

            Spacer()

            // 长度
            Text(packet.lengthInfo)
                .font(.caption)
                .foregroundColor(.gray)
        }
        .padding(.vertical, 4)
    }

    private var typeLabel: String {
        switch packet.type {
        case .rtsp: return "RTSP"
        case .rtp: return "RTP"
        case .rtcp: return "RTCP"
        }
    }

    private var typeColor: Color {
        switch packet.type {
        case .rtsp: return .blue
        case .rtp: return .green
        case .rtcp: return .orange
        }
    }
}

struct PacketDetailView: View {
    let packet: CapturedPacket
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 基本信息
                    Section {
                        DetailRow(label: "时间", value: packet.timeInfo)
                        DetailRow(label: "类型", value: typeString)
                        DetailRow(label: "方向", value: packet.direction == .outgoing ? "发送 ↑" : "接收 ↓")
                        DetailRow(label: "长度", value: "\(packet.data.count) 字节")
                        DetailRow(label: "源地址", value: "\(packet.sourceIP):\(packet.sourcePort)")
                        DetailRow(label: "目标地址", value: "\(packet.destIP):\(packet.destPort)")
                    }

                    Divider()

                    // 协议特定信息
                    if packet.type == .rtsp {
                        Section {
                            Text("RTSP 信息")
                                .font(.headline)

                            if let method = packet.rtspMethod {
                                DetailRow(label: "方法", value: method)
                            }
                            if let code = packet.rtspStatusCode {
                                DetailRow(label: "状态码", value: "\(code)")
                            }
                            if let headers = packet.rtspHeaders {
                                ForEach(Array(headers.keys.sorted()), id: \.self) { key in
                                    DetailRow(label: key, value: headers[key] ?? "")
                                }
                            }
                        }
                    } else if packet.type == .rtp {
                        Section {
                            Text("RTP 信息")
                                .font(.headline)

                            if let seq = packet.rtpSequence {
                                DetailRow(label: "序列号", value: "\(seq)")
                            }
                            if let ts = packet.rtpTimestamp {
                                DetailRow(label: "时间戳", value: "\(ts)")
                            }
                            if let pt = packet.rtpPayloadType {
                                DetailRow(label: "负载类型", value: "\(pt)")
                            }
                            if let ssrc = packet.rtpSSRC {
                                DetailRow(label: "SSRC", value: String(format: "0x%08X", ssrc))
                            }
                        }
                    }

                    Divider()

                    // 原始数据
                    Section {
                        Text("原始数据 (Hex)")
                            .font(.headline)

                        Text(hexString)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding()
                            .background(Color.gray.opacity(0.1))
                            .cornerRadius(8)
                    }

                    // ASCII 数据
                    if let ascii = String(data: packet.data, encoding: .utf8) {
                        Section {
                            Text("ASCII 数据")
                                .font(.headline)

                            Text(ascii)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .padding()
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(8)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("数据包详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var typeString: String {
        switch packet.type {
        case .rtsp: return "RTSP"
        case .rtp: return "RTP"
        case .rtcp: return "RTCP"
        }
    }

    private var hexString: String {
        packet.data.map { String(format: "%02x", $0) }
            .enumerated()
            .reduce("") { result, item in
                let (index, hex) = item
                let separator = (index + 1) % 16 == 0 ? "\n" : " "
                return result + hex + separator
            }
    }
}

struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.gray)
                .frame(width: 100, alignment: .leading)
            Text(value)
                .font(.system(.body, design: .monospaced))
            Spacer()
        }
    }
}

struct ExportView: View {
    let capture: PacketCapture
    @Environment(\.dismiss) var dismiss
    @State private var showShareSheet = false
    @State private var exportURL: URL?
    @State private var showSaveAlert = false
    @State private var fileName = ""
    @StateObject private var fileManager = PCAPFileManager()

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Image(systemName: "square.and.arrow.up.circle")
                    .font(.system(size: 60))
                    .foregroundColor(.blue)

                Text("导出抓包数据")
                    .font(.title2)
                    .fontWeight(.bold)

                Text("将导出 \(capture.packets.count) 个数据包")
                    .foregroundColor(.gray)

                Button(action: {
                    fileName = "rtsp_capture_\(Int(Date().timeIntervalSince1970))"
                    showSaveAlert = true
                }) {
                    HStack {
                        Image(systemName: "square.and.arrow.down")
                        Text("保存到 PCAP 库")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.green)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }
                .padding(.horizontal)

                Button(action: exportPCAP) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("导出并分享")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }
                .padding(.horizontal)

                Spacer()
            }
            .padding()
            .navigationTitle("导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = exportURL {
                    ShareSheet(items: [url])
                }
            }
            .alert("保存 PCAP", isPresented: $showSaveAlert) {
                TextField("文件名", text: $fileName)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    saveToPCAPLibrary()
                }
            } message: {
                Text("请输入文件名")
            }
        }
    }

    private func saveToPCAPLibrary() {
        guard let pcapData = capture.exportToPCAP() else { return }

        if let _ = fileManager.savePCAP(data: pcapData, name: fileName) {
            dismiss()
        }
    }

    private func exportPCAP() {
        guard let pcapData = capture.exportToPCAP() else { return }

        let fileName = "rtsp_capture_\(Date().timeIntervalSince1970).pcap"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        do {
            try pcapData.write(to: tempURL)
            exportURL = tempURL
            showShareSheet = true
        } catch {
            print("导出失败: \(error)")
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
