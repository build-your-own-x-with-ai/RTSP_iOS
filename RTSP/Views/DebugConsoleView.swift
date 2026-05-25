import SwiftUI

struct DebugConsoleView: View {
    let messages: [DebugMessage]
    let onClear: () -> Void
    @State private var isExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("调试控制台")
                    .font(.headline)
                    .foregroundColor(.primary)

                Spacer()

                Button(action: onClear) {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }

                Button(action: { isExpanded.toggle() }) {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundColor(.blue)
                }
            }
            .padding()
            .background(Color(red: 0.95, green: 0.95, blue: 0.97))

            if isExpanded {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(messages) { message in
                                DebugMessageRow(message: message)
                                    .id(message.id)
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 300)
                    .background(Color(red: 1.0, green: 1.0, blue: 1.0))
                    .onChange(of: messages.count) { _ in
                        if let lastMessage = messages.last {
                            withAnimation {
                                proxy.scrollTo(lastMessage.id, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .background(Color(red: 0.95, green: 0.95, blue: 0.97))
        .cornerRadius(8)
    }
}

struct DebugMessageRow: View {
    let message: DebugMessage

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(message.type.icon)
                .font(.caption)

            VStack(alignment: .leading, spacing: 2) {
                Text(message.formattedTimestamp)
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Text(message.content)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(colorForType(message.type))
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 4)
    }

    private func colorForType(_ type: MessageType) -> Color {
        switch type {
        case .request: return .blue
        case .response: return .green
        case .rtpPacket: return .gray
        case .error: return .red
        case .info: return .orange
        }
    }
}
