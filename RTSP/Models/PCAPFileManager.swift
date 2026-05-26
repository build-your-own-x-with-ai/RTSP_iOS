import Foundation
import SwiftUI
import UniformTypeIdentifiers
import Combine

// MARK: - PCAP 文件管理

@MainActor
class PCAPFileManager: ObservableObject {
    @Published var savedFiles: [PCAPFile] = []

    private let documentsDirectory: URL
    private let pcapDirectory: URL

    init() {
        documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        pcapDirectory = documentsDirectory.appendingPathComponent("PCAP", isDirectory: true)

        // 创建 PCAP 目录
        try? FileManager.default.createDirectory(at: pcapDirectory, withIntermediateDirectories: true)

        loadSavedFiles()
    }

    func savePCAP(data: Data, name: String) -> PCAPFile? {
        let fileName = "\(name).pcap"
        let fileURL = pcapDirectory.appendingPathComponent(fileName)

        do {
            try data.write(to: fileURL)
            let file = PCAPFile(
                id: UUID(),
                name: name,
                url: fileURL,
                size: data.count,
                createdAt: Date()
            )
            savedFiles.append(file)
            return file
        } catch {
            print("保存 PCAP 失败: \(error)")
            return nil
        }
    }

    func deletePCAP(_ file: PCAPFile) {
        do {
            try FileManager.default.removeItem(at: file.url)
            savedFiles.removeAll { $0.id == file.id }
        } catch {
            print("删除 PCAP 失败: \(error)")
        }
    }

    func loadSavedFiles() {
        do {
            let fileURLs = try FileManager.default.contentsOfDirectory(
                at: pcapDirectory,
                includingPropertiesForKeys: [.fileSizeKey, .creationDateKey]
            )

            savedFiles = fileURLs.compactMap { url in
                guard url.pathExtension == "pcap" else { return nil }

                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let size = attributes?[.size] as? Int ?? 0
                let createdAt = attributes?[.creationDate] as? Date ?? Date()

                return PCAPFile(
                    id: UUID(),
                    name: url.deletingPathExtension().lastPathComponent,
                    url: url,
                    size: size,
                    createdAt: createdAt
                )
            }.sorted { $0.createdAt > $1.createdAt }
        } catch {
            print("加载 PCAP 文件失败: \(error)")
        }
    }
}

struct PCAPFile: Identifiable {
    let id: UUID
    let name: String
    let url: URL
    let size: Int
    let createdAt: Date

    var sizeString: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(size))
    }

    var dateString: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: createdAt)
    }
}
