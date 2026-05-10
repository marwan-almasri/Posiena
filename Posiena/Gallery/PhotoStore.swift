import Combine
import Foundation
import UIKit

// MARK: - PhotoEntry

struct PhotoEntry: Identifiable, Codable {
    let id: UUID
    let filename: String
    let date: Date
    var result: String?

    var fileURL: URL {
        PhotoStore.photosDirectory.appendingPathComponent(filename)
    }
}

// MARK: - PhotoStore

final class PhotoStore: ObservableObject {
    @Published private(set) var photos: [PhotoEntry] = []

    static let photosDirectory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Posiena", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var indexURL: URL {
        Self.photosDirectory.appendingPathComponent("index.json")
    }

    init() {
        photos = loadIndex()
    }

    // MARK: Save

    func save(_ image: UIImage, result: String?) {
        let filename = "\(UUID().uuidString).jpg"
        let url = Self.photosDirectory.appendingPathComponent(filename)
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: url)

        let entry = PhotoEntry(id: UUID(), filename: filename, date: Date(), result: result)
        photos.insert(entry, at: 0)
        saveIndex()
    }

    // MARK: Delete

    func delete(_ entry: PhotoEntry) {
        try? FileManager.default.removeItem(at: entry.fileURL)
        photos.removeAll { $0.id == entry.id }
        saveIndex()
    }

    // MARK: Index persistence

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(photos) else { return }
        try? data.write(to: indexURL)
    }

    private func loadIndex() -> [PhotoEntry] {
        guard
            let data = try? Data(contentsOf: indexURL),
            let entries = try? JSONDecoder().decode([PhotoEntry].self, from: data)
        else { return [] }
        // Drop any entries whose image file was deleted externally.
        return entries.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
    }
}
