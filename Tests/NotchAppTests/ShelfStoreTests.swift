import Foundation
import Testing
@testable import NotchCore

@Suite("Shelf store")
@MainActor
struct ShelfStoreTests {
    /// A fresh folder for each test so stores never see each other's shelf.json.
    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("notch-shelf-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeFile(named name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("hello".utf8).write(to: url)
        return url
    }

    @Test("add puts newest first, deduplicates and caps at 12")
    func addDeduplicatesAndCaps() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = NotchViewModel()
        let store = ShelfStore(model: model, directory: directory)
        store.start()
        #expect(model.shelfItems.isEmpty)

        let first = try makeFile(named: "first.txt", in: directory)
        let second = try makeFile(named: "second.txt", in: directory)
        store.add(urls: [first])
        store.add(urls: [second])
        #expect(model.shelfItems.map(\.name) == ["second.txt", "first.txt"])

        // Adding a file again moves it to the front instead of duplicating it.
        store.add(urls: [first])
        #expect(model.shelfItems.map(\.name) == ["first.txt", "second.txt"])

        // A differently spelled path to the same file is still the same file.
        let roundabout = directory.appendingPathComponent("./first.txt")
        store.add(urls: [roundabout])
        #expect(model.shelfItems.count == 2)
        #expect(model.shelfItems.first?.name == "first.txt")

        // Duplicates inside one drop collapse too.
        store.add(urls: [second, second])
        #expect(model.shelfItems.count == 2)

        // Fill past the cap: the oldest fall off the end.
        var urls: [URL] = []
        for index in 0..<14 {
            urls.append(try makeFile(named: "bulk-\(index).txt", in: directory))
        }
        for url in urls {
            store.add(urls: [url])
        }
        #expect(model.shelfItems.count == ShelfStore.capacity)
        #expect(model.shelfItems.first?.name == "bulk-13.txt")
        #expect(model.shelfItems.last?.name == "bulk-2.txt")
        #expect(!model.shelfItems.contains { $0.name == "first.txt" })
    }

    @Test("remove and clear")
    func removeAndClear() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = NotchViewModel()
        let store = ShelfStore(model: model, directory: directory)
        store.start()

        let a = try makeFile(named: "a.txt", in: directory)
        let b = try makeFile(named: "b.txt", in: directory)
        let c = try makeFile(named: "c.txt", in: directory)
        // Files dropped together keep the order they were dropped in.
        store.add(urls: [a, b, c])
        #expect(model.shelfItems.map(\.name) == ["a.txt", "b.txt", "c.txt"])

        let bItem = model.shelfItems.first { $0.name == "b.txt" }!
        store.remove(id: bItem.id)
        #expect(model.shelfItems.map(\.name) == ["a.txt", "c.txt"])

        // Removing an unknown id changes nothing.
        store.remove(id: UUID())
        #expect(model.shelfItems.count == 2)

        store.clear()
        #expect(model.shelfItems.isEmpty)
    }

    @Test("items survive a restart through shelf.json")
    func persistenceRoundTrip() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let a = try makeFile(named: "a.txt", in: directory)
        let b = try makeFile(named: "b.txt", in: directory)

        let firstModel = NotchViewModel()
        let firstStore = ShelfStore(model: firstModel, directory: directory)
        firstStore.start()
        firstStore.add(urls: [a])
        firstStore.add(urls: [b])
        let saved = firstModel.shelfItems
        #expect(FileManager.default.fileExists(atPath: firstStore.fileURL.path))

        let secondModel = NotchViewModel()
        let secondStore = ShelfStore(model: secondModel, directory: directory)
        #expect(secondModel.shelfItems.isEmpty)
        secondStore.start()

        #expect(secondModel.shelfItems.count == 2)
        #expect(secondModel.shelfItems.map(\.id) == saved.map(\.id))
        #expect(secondModel.shelfItems.map(\.name) == ["b.txt", "a.txt"])
        #expect(secondModel.shelfItems.map(\.url) == saved.map(\.url))
    }

    @Test("files deleted while the app was closed are dropped on load")
    func missingFilesDroppedOnLoad() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let keep = try makeFile(named: "keep.txt", in: directory)
        let gone = try makeFile(named: "gone.txt", in: directory)

        let firstStore = ShelfStore(model: NotchViewModel(), directory: directory)
        firstStore.start()
        firstStore.add(urls: [keep, gone])

        try FileManager.default.removeItem(at: gone)

        let model = NotchViewModel()
        let store = ShelfStore(model: model, directory: directory)
        store.start()
        #expect(model.shelfItems.map(\.name) == ["keep.txt"])

        // The pruned list is written back, so a third launch does not see it either.
        let data = try Data(contentsOf: store.fileURL)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("keep.txt"))
        #expect(!text.contains("gone.txt"))
    }

    @Test("a missing shelf.json means an empty shelf, not an error")
    func noFileYet() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = NotchViewModel()
        let store = ShelfStore(model: model, directory: directory)
        store.start()
        #expect(model.shelfItems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test("non file URLs are ignored")
    func ignoresWebURLs() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = NotchViewModel()
        let store = ShelfStore(model: model, directory: directory)
        store.start()
        store.add(urls: [URL(string: "https://example.com/file.txt")!])
        #expect(model.shelfItems.isEmpty)
    }
}
