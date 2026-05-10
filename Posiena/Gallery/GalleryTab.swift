import SwiftUI

struct GalleryTab: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var selected: PhotoEntry?

    private let columns = [GridItem(.adaptive(minimum: 120), spacing: 2)]

    var body: some View {
        NavigationStack {
            Group {
                if photoStore.photos.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(photoStore.photos) { entry in
                                ThumbnailCell(entry: entry)
                                    .onTapGesture { selected = entry }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Gallery")
            .sheet(item: $selected) { entry in
                PhotoDetailView(entry: entry)
                    .environmentObject(photoStore)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.stack")
                .font(.system(size: 60))
                .foregroundStyle(.tertiary)
            Text("No Photos Yet")
                .font(.title2.weight(.semibold))
            Text("Photos taken with the Camera tab appear here.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Thumbnail cell

private struct ThumbnailCell: View {
    let entry: PhotoEntry

    var body: some View {
        AsyncImage(url: entry.fileURL) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                Rectangle().fill(Color(.systemFill))
            }
        }
        .frame(height: 120)
        .clipped()
    }
}

// MARK: - Photo detail sheet

private struct PhotoDetailView: View {
    let entry: PhotoEntry
    @EnvironmentObject private var photoStore: PhotoStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                AsyncImage(url: entry.fileURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    default:
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let result = entry.result {
                    Text(result)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial)
                }
            }
            .navigationTitle(entry.date.formatted(date: .abbreviated, time: .shortened))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) {
                        photoStore.delete(entry)
                        dismiss()
                    }
                }
            }
        }
    }
}
