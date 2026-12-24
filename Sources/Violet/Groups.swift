import Foundation

struct GroupEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var backgroundID: String
    var seconds: Int = 60
}

struct AnimationGroup: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var entries: [GroupEntry]

    func next(after index: Int) -> Int {
        (index + 1) % entries.count
    }
}

/// Store references only. Entry IDs distinguish separate visits to the same movie.
struct GroupLibrary: Codable, Equatable {
    private(set) var groups: [AnimationGroup] = []
    private(set) var activeID: UUID?
    private(set) var entryID: UUID?

    var active: AnimationGroup? { groups.first { $0.id == activeID } }

    var index: Int? { active?.entries.firstIndex { $0.id == entryID } }

    static func read(from prefs: UserDefaults, available: Set<String>) -> Self {
        guard let data = prefs.data(forKey: "animationGroups"),
              var library = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        library.reconcile(available: available)
        return library
    }

    func write(to prefs: UserDefaults) {
        prefs.set(try? JSONEncoder().encode(self), forKey: "animationGroups")
    }

    mutating func reconcile(available: Set<String>) {
        for i in groups.indices {
            groups[i].entries.removeAll {
                !available.contains($0.backgroundID) || !(1...Int(Int32.max)).contains($0.seconds)
            }
        }
        groups.removeAll { $0.entries.isEmpty }
        if index == nil { entryID = active?.entries.first?.id }
        if active == nil { stop() }
    }

    mutating func save(_ group: AnimationGroup) {
        guard !group.entries.isEmpty else { return }
        if let i = groups.firstIndex(where: { $0.id == group.id }) {
            groups[i] = group
        } else {
            groups.append(group)
        }
    }

    mutating func remove(_ id: UUID) {
        if activeID == id { stop() }
        groups.removeAll { $0.id == id }
    }

    mutating func select(_ group: AnimationGroup, at index: Int) {
        activeID = group.id
        entryID = group.entries[index].id
    }

    mutating func stop() {
        activeID = nil
        entryID = nil
    }
}
