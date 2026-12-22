import Foundation

/// Makes Quick Game gardens ahead of time. While garden g is played, garden g + 1 is generated on a background task,
/// so it is ready before the win panel closes (M4 acceptance). The generator is deterministic: a cached board is
/// exactly the board `SpikyGenerator.make(spec, seed:)` would make now.
actor QuickBoardCache {
    static let shared = QuickBoardCache()

    private struct Key: Hashable {
        let n: Int
        let k: Int
        let sleepers: Int
        let ponds: Int
        let fog: Int
        let hose: Int
        let limit: String
        let maxTinyBeds: Int
        let tries: Int
        let seed: UInt32

        init(_ spec: BoardSpec, seed: UInt32) {
            n = spec.n
            k = spec.k
            sleepers = spec.sleepers
            ponds = spec.ponds
            fog = spec.fog
            hose = spec.hose
            limit = String(describing: spec.limit)
            maxTinyBeds = spec.maxTinyBeds
            tries = spec.tries
            self.seed = seed
        }
    }

    /// Kept small: the board being played and the next one, plus one spare.
    private let capacity: Int
    private var tasks: [Key: Task<SpikyLevel?, Never>] = [:]
    private var order: [Key] = []
    private(set) var made = 0

    init(capacity: Int = 3) {
        self.capacity = max(1, capacity)
    }

    /// The board for this spec and seed: from the cache if it was made ahead, otherwise made now (off the main thread).
    func board(_ spec: BoardSpec, seed: UInt32) async -> SpikyLevel? {
        return await task(spec, seed: seed, priority: .userInitiated).value
    }

    /// Starts making a board in the background and returns at once.
    func prefetch(_ spec: BoardSpec, seed: UInt32) {
        _ = task(spec, seed: seed, priority: .utility)
    }

    /// True when the board was asked for before (made or still being made).
    func isPrepared(_ spec: BoardSpec, seed: UInt32) -> Bool {
        return tasks[Key(spec, seed: seed)] != nil
    }

    func removeAll() {
        tasks.removeAll()
        order.removeAll()
    }

    private func task(_ spec: BoardSpec, seed: UInt32, priority: TaskPriority) -> Task<SpikyLevel?, Never> {
        let key = Key(spec, seed: seed)
        if let running = tasks[key] { return running }
        made += 1
        let task = Task.detached(priority: priority) {
            SpikyGenerator.make(spec, seed: seed)
        }
        tasks[key] = task
        order.append(key)
        while order.count > capacity {
            let old = order.removeFirst()
            tasks[old] = nil
        }
        return task
    }
}
