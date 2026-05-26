import SwiftUI

struct PCAPLibraryView: View {
    @StateObject private var fileManager = PCAPFileManager()
    @State private var selectedFile: PCAPFile?
    @State private var showPlayer = false

    var body: some View {
        NavigationView {
            List {
                ForEach(fileManager.savedFiles) { file in
                    PCAPFileRow(file: file)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedFile = file
                            showPlayer = true
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                fileManager.deletePCAP(file)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
            }
            .navigationTitle("PCAP 文件库")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        fileManager.loadSavedFiles()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $showPlayer) {
                if let file = selectedFile {
                    PCAPPlayerView(file: file)
                }
            }
        }
    }
}

struct PCAPFileRow: View {
    let file: PCAPFile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "doc.fill")
                    .foregroundColor(.blue)
                    .font(.title2)

                VStack(alignment: .leading, spacing: 4) {
                    Text(file.name)
                        .font(.headline)

                    HStack {
                        Text(file.sizeString)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Text("•")
                            .foregroundColor(.secondary)

                        Text(file.dateString)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
                    .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }
}
