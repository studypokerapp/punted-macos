import Foundation

/// A separate library of hands: yours, someone you review, test data.
public struct Profile: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    public static let mainID = "main"
    /// The first profile uses the database the app has always had, and can't be deleted.
    public var isMain: Bool { id == Self.mainID }
}

/// The list of profiles, kept in profiles.json next to the main database. Each has its own database file.
public struct Profiles: Sendable {
    public private(set) var all: [Profile]
    public private(set) var currentID: String
    private let mainDatabase: URL

    private struct Index: Codable { var current: String; var profiles: [Profile] }

    public struct Invalid: LocalizedError {
        public let errorDescription: String?
    }

    public var current: Profile { all.first { $0.id == currentID } ?? all[0] }
    private var folder: URL { mainDatabase.deletingLastPathComponent() }
    private var index: URL { folder.appendingPathComponent("profiles.json") }

    public init(mainDatabase: URL) {
        self.mainDatabase = mainDatabase
        all = [Profile(id: Profile.mainID, name: "My hands")]
        currentID = Profile.mainID
        guard let data = try? Data(contentsOf: index) else { return }
        if let saved = try? JSONDecoder().decode(Index.self, from: data), saved.profiles.contains(where: \.isMain) {
            all = saved.profiles
            currentID = all.contains { $0.id == saved.current } ? saved.current : Profile.mainID
        } else {
            // Keep a list that can't be read, rather than writing over it.
            try? FileManager.default.moveItem(at: index, to: folder.appendingPathComponent("profiles-unreadable-\(UUID().uuidString).json"))
        }
    }

    public func database(_ id: String) -> URL {
        id == Profile.mainID ? mainDatabase : folder.appendingPathComponent("profiles/\(id).sqlite")
    }

    public mutating func add(_ name: String) throws -> Profile {
        let profile = Profile(id: UUID().uuidString, name: try free(name, for: nil))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("profiles"), withIntermediateDirectories: true)
        all.append(profile)
        try save()
        return profile
    }

    public mutating func rename(_ id: String, to name: String) throws {
        guard let at = all.firstIndex(where: { $0.id == id }) else { return }
        all[at].name = try free(name, for: id)
        try save()
    }

    public mutating func choose(_ id: String) throws {
        guard all.contains(where: { $0.id == id }) else { return }
        currentID = id
        try save()
    }

    /// Removes a profile and its database. The main one and the one in use stay.
    public mutating func delete(_ id: String) throws {
        guard id != Profile.mainID, id != currentID, all.contains(where: { $0.id == id }) else { return }
        all.removeAll { $0.id == id }
        try save()
        for suffix in ["", "-wal", "-shm"] {
            let file = URL(fileURLWithPath: database(id).path + suffix)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
    }

    private func free(_ name: String, for id: String?) throws -> String {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if name.isEmpty { throw Invalid(errorDescription: "Give the profile a name.") }
        if all.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw Invalid(errorDescription: "You already have a profile called “\(name)”.")
        }
        return name
    }

    private func save() throws {
        try JSONEncoder().encode(Index(current: currentID, profiles: all)).write(to: index, options: .atomic)
    }
}
