import Foundation

/// What kind of board to make.
struct BoardSpec: Equatable {
    var n: Int
    var k: Int = 1
    var sleepers: Int = 0
    var ponds: Int = 0
    var fog: Int = 0
    var hose: Int = 0
    /// Hardest technique the board may need.
    var limit: Technique = .triple
    /// At most this many beds may be as small as the number of hedgehogs in them.
    var maxTinyBeds: Int = 1
    var tries: Int = 40
}

/// Makes new gardens for Daily Garden and Quick Game. Port of `generate` in engine.js.
///
/// The order of the calls to the random generator is part of the result: change it and the daily garden changes.
/// Call it on a background thread; a hard 10 x 10 can take a while on an old phone.
enum SpikyGenerator {

    /// Repeats `generate` with the same random generator until it works, like the prototype does.
    static func make(_ spec: BoardSpec, seed: UInt32) -> SpikyLevel? {
        var random = SeededRandom(seed: seed)
        for _ in 0..<30 {
            if let level = generate(spec, random: &random) { return level }
        }
        return nil
    }

    static func generate(_ spec: BoardSpec, random: inout SeededRandom) -> SpikyLevel? {
        let n = spec.n
        let k = spec.k
        let count = n * n
        let blank = SpikyLevel(n: n, k: k, beds: [Int](repeating: 0, count: count), sleepers: [], fog: [], hose: [], solution: [])
        let shape = BoardTables(blank)

        for _ in 0..<spec.tries {
            guard let homes = randomSolution(n: n, k: k, random: &random) else { continue }
            var isHome = [Bool](repeating: false, count: count)
            for cell in homes { isHome[cell] = true }

            // -2 = not given to a bed yet, -1 = pond
            var beds = [Int](repeating: -2, count: count)
            var others = (0..<count).filter { !isHome[$0] }
            random.shuffle(&others)
            for cell in others.prefix(spec.ponds) { beds[cell] = -1 }

            guard seedBeds(&beds, homes: homes, isHome: isHome, k: k, shape: shape, random: &random) else { continue }
            guard growBeds(&beds, n: n, shape: shape, random: &random) else { continue }

            var level = SpikyLevel(n: n, k: k, beds: beds, sleepers: [], fog: [], hose: [], solution: homes.sorted())
            if spec.sleepers > 0 {
                var pool = homes
                random.shuffle(&pool)
                level.sleepers = Array(pool.prefix(spec.sleepers))
            }
            if spec.hose > 0 {
                guard let hose = makeHose(beds: beds, isHome: isHome, sleepers: level.sleepers, length: spec.hose, shape: shape, random: &random) else { continue }
                level.hose = hose
            }
            if spec.fog > 0 {
                guard let fog = makeFog(beds: beds, sleepers: level.sleepers, amount: spec.fog, n: n, shape: shape, random: &random) else { continue }
                level.fog = fog
            }

            guard let finished = climb(level, spec: spec, isHome: isHome, shape: shape, random: &random) else { continue }
            return finished
        }
        return nil
    }

    // MARK: Homes

    private static func randomSolution(n: Int, k: Int, random: inout SeededRandom) -> [Int]? {
        var used = [Int](repeating: 0, count: n)
        var rows: [[Int]] = []
        var tries = 0

        func search(_ row: Int, _ random: inout SeededRandom) -> Bool {
            if row == n { return true }
            tries += 1
            if tries > 4_001 { return false }
            let above = rows.last ?? []
            let fits: (Int) -> Bool = { col in
                used[col] < k && !above.contains { abs($0 - col) <= 1 }
            }
            var options: [[Int]] = []
            for a in 0..<n where fits(a) {
                if k == 1 {
                    options.append([a])
                } else {
                    var b = a + 2
                    while b < n {
                        if fits(b) { options.append([a, b]) }
                        b += 1
                    }
                }
            }
            random.shuffle(&options)
            if k == 2 {
                let load = used
                sortLikeJavaScript(&options) { left, right in
                    Double((load[left[0]] + load[left[1]]) - (load[right[0]] + load[right[1]]))
                }
            }
            for option in options {
                for col in option { used[col] += 1 }
                rows.append(option)
                let rowsLeft = n - 1 - row
                let possible = !used.contains { k - $0 > rowsLeft }
                if possible && search(row + 1, &random) { return true }
                rows.removeLast()
                for col in option { used[col] -= 1 }
            }
            return false
        }

        guard search(0, &random) else { return nil }
        var homes: [Int] = []
        for (row, cols) in rows.enumerated() {
            for col in cols { homes.append(row * n + col) }
        }
        return homes
    }

    // MARK: Beds

    private static func seedBeds(
        _ beds: inout [Int],
        homes: [Int],
        isHome: [Bool],
        k: Int,
        shape: BoardTables,
        random: inout SeededRandom
    ) -> Bool {
        var left = homes
        random.shuffle(&left)
        if k == 1 {
            for (index, cell) in left.enumerated() { beds[cell] = index }
            return true
        }
        // Two per bed: join every home with a near one by a path.
        var id = 0
        while !left.isEmpty {
            sortLikeJavaScript(&left) { a, b in Double(shape.orth[a].count - shape.orth[b].count) }
            let start = left.removeFirst()
            let walk = distances(from: start, beds: beds, isHome: isHome, shape: shape)
            var near = left.filter { walk.distance[$0] >= 0 }
            // The random numbers inside the comparison are on purpose: the prototype does the same.
            sortLikeJavaScript(&near) { x, y in
                let first = Double(walk.distance[x]) + random.nextDouble() * 2.2
                let second = first - Double(walk.distance[y])
                return second - random.nextDouble() * 2.2
            }
            guard let partner = near.first, let position = left.firstIndex(of: partner) else { return false }
            left.remove(at: position)
            var cell = partner
            while cell != start {
                beds[cell] = id
                cell = walk.parent[cell]
            }
            beds[start] = id
            id += 1
        }
        return true
    }

    private static func distances(from start: Int, beds: [Int], isHome: [Bool], shape: BoardTables) -> (distance: [Int], parent: [Int]) {
        var distance = [Int](repeating: -1, count: beds.count)
        var parent = [Int](repeating: -1, count: beds.count)
        distance[start] = 0
        var queue = [start]
        var head = 0
        while head < queue.count {
            let cell = queue[head]
            head += 1
            if cell != start && isHome[cell] { continue }
            for side in shape.orth[cell] where distance[side] < 0 && beds[side] == -2 {
                distance[side] = distance[cell] + 1
                parent[side] = cell
                queue.append(side)
            }
        }
        return (distance, parent)
    }

    /// Beds grow with uneven appetites, so they differ in size.
    private static func growBeds(_ beds: inout [Int], n: Int, shape: BoardTables, random: inout SeededRandom) -> Bool {
        var appetite: [Double] = []
        for _ in 0..<n {
            let first = random.nextDouble()
            let second = random.nextDouble()
            appetite.append(0.25 + first * second * 2.2)
        }
        while true {
            var isOpen = false
            var front: [(cell: Int, bed: Int)] = []
            var sum = 0.0
            for cell in beds.indices where beds[cell] == -2 {
                isOpen = true
                for side in shape.orth[cell] where beds[side] >= 0 {
                    front.append((cell: cell, bed: beds[side]))
                    sum += appetite[beds[side]]
                }
            }
            if !isOpen { return true }
            if front.isEmpty { return false }
            var x = random.nextDouble() * sum
            var i = 0
            while i < front.count - 1 {
                x -= appetite[front[i].bed]
                if x <= 0 { break }
                i += 1
            }
            beds[front[i].cell] = front[i].bed
        }
    }

    private static func isConnected(_ beds: [Int], bed: Int, without skipped: Int, shape: BoardTables) -> Bool {
        var start = -1
        var total = 0
        for cell in beds.indices where beds[cell] == bed && cell != skipped {
            total += 1
            start = cell
        }
        if total == 0 { return false }
        var seen = [Bool](repeating: false, count: beds.count)
        seen[start] = true
        var stack = [start]
        var reached = 1
        while let cell = stack.popLast() {
            for side in shape.orth[cell] where side != skipped && beds[side] == bed && !seen[side] {
                seen[side] = true
                reached += 1
                stack.append(side)
            }
        }
        return reached == total
    }

    // MARK: Move bed edges until pure logic solves the board

    private static func climb(
        _ start: SpikyLevel,
        spec: BoardSpec,
        isHome: [Bool],
        shape: BoardTables,
        random: inout SeededRandom
    ) -> SpikyLevel? {
        let count = start.cellCount
        var current = start
        var result = SpikySolver.solve(current, BoardTables(current), limit: spec.limit)
        var stale = 0
        var round = 0
        while round < 260 && !result.solved && stale < 90 {
            round += 1
            var beds = current.beds
            let moves = 1 + Int(random.nextDouble() * 2.4)
            var changed = 0
            var m = 0
            while m < moves * 4 && changed < moves {
                m += 1
                let cell: Int
                if !result.open.isEmpty && random.nextDouble() < 0.8 {
                    cell = result.open[random.nextInt(result.open.count)]
                } else {
                    cell = random.nextInt(count)
                }
                if isHome[cell] || beds[cell] < 0 { continue }
                let side = shape.orth[cell][random.nextInt(shape.orth[cell].count)]
                if beds[side] < 0 || beds[side] == beds[cell] { continue }
                if !isConnected(beds, bed: beds[cell], without: cell, shape: shape) { continue }
                beds[cell] = beds[side]
                changed += 1
            }
            if changed == 0 { continue }
            var candidate = current
            candidate.beds = beds
            if candidate.hasFog && !everyBedShows(candidate) { continue }
            let next = SpikySolver.solve(candidate, BoardTables(candidate), limit: spec.limit)
            if next.solved || next.known >= result.known {
                stale = next.known > result.known ? 0 : stale + 1
                current = candidate
                result = next
            } else {
                stale += 1
            }
        }
        if !result.solved { return nil }
        if !result.order.allSatisfy({ start.solution.contains($0) }) { return nil }

        var size = [Int](repeating: 0, count: start.n)
        for bed in current.beds where bed >= 0 { size[bed] += 1 }
        if size.filter({ $0 <= start.k }).count > spec.maxTinyBeds { return nil }

        // Number the beds in reading order.
        var newID: [Int: Int] = [:]
        for cell in 0..<count {
            let bed = current.beds[cell]
            if bed < 0 { continue }
            if let id = newID[bed] {
                current.beds[cell] = id
            } else {
                let id = newID.count
                newID[bed] = id
                current.beds[cell] = id
            }
        }
        let check = SpikySolver.solve(current, BoardTables(current), limit: spec.limit)
        if !check.solved { return nil }
        current.score = check.score
        current.topTechnique = check.top
        return current
    }

    // MARK: Twists

    private static func everyBedShows(_ level: SpikyLevel) -> Bool {
        var shows = [Bool](repeating: false, count: level.n)
        for cell in level.beds.indices where level.beds[cell] >= 0 && !level.fog.contains(cell) {
            shows[level.beds[cell]] = true
        }
        return !shows.contains(false)
    }

    /// One or two soft clouds.
    private static func makeFog(
        beds: [Int],
        sleepers: [Int],
        amount: Int,
        n: Int,
        shape: BoardTables,
        random: inout SeededRandom
    ) -> [Int]? {
        for _ in 0..<30 {
            var cloud: [Int] = []
            let clouds = amount > 7 ? 2 : 1
            for index in 0..<clouds {
                let first = random.nextInt(beds.count)
                let goal = Int((Double(amount * (index + 1)) / Double(clouds)).rounded())
                if beds[first] < 0 { continue }
                if !cloud.contains(first) { cloud.append(first) }
                var steps = 0
                while cloud.count < goal && steps < 200 {
                    steps += 1
                    let from = cloud[random.nextInt(cloud.count)]
                    let side = shape.orth[from][random.nextInt(shape.orth[from].count)]
                    if beds[side] >= 0 && !cloud.contains(side) { cloud.append(side) }
                }
            }
            if cloud.count != amount { continue }
            let nearSleeper = cloud.contains { cell in
                sleepers.contains(cell) || shape.touch[cell].contains { sleepers.contains($0) }
            }
            if nearSleeper { continue }
            let probe = SpikyLevel(n: n, k: 1, beds: beds, sleepers: [], fog: cloud, hose: [], solution: [])
            if everyBedShows(probe) { return cloud.sorted() }
        }
        return nil
    }

    /// A path of side-by-side cells with exactly one home on it, over at least two beds.
    private static func makeHose(
        beds: [Int],
        isHome: [Bool],
        sleepers: [Int],
        length: Int,
        shape: BoardTables,
        random: inout SeededRandom
    ) -> [Int]? {
        for _ in 0..<120 {
            let first = random.nextInt(beds.count)
            if beds[first] < 0 { continue }
            var path = [first]
            while path.count < length {
                let options = shape.orth[path[path.count - 1]].filter { cell in
                    beds[cell] >= 0 && !path.contains(cell)
                        && shape.orth[cell].filter({ path.contains($0) }).count == 1
                }
                if options.isEmpty { break }
                path.append(options[random.nextInt(options.count)])
            }
            if path.count != length { continue }
            if path.filter({ isHome[$0] }).count != 1 { continue }
            if path.contains(where: { sleepers.contains($0) }) { continue }
            if Set(path.map { beds[$0] }).count < 2 { continue }
            return path
        }
        return nil
    }

    // MARK: Sorting

    /// Array.sort of Chrome and Node for lists under 64 items, comparison by comparison.
    /// Needed because one comparison in the generator uses random numbers, so the number and order of the
    /// comparisons decide what board comes out. Checked in JavaScript with 04_LEVELS/src/jssort_check.js.
    static func sortLikeJavaScript<Element>(_ items: inout [Element], _ compare: (Element, Element) -> Double) {
        let count = items.count
        if count < 2 { return }
        precondition(count < 64, "only for short lists")
        var run = 2
        let isDescending = compare(items[1], items[0]) < 0
        var previous = items[1]
        var i = 2
        while i < count {
            let order = compare(items[i], previous)
            if isDescending ? order >= 0 : order < 0 { break }
            previous = items[i]
            run += 1
            i += 1
        }
        if isDescending { items[0..<run].reverse() }
        var start = run
        while start < count {
            let pivot = items[start]
            var low = 0
            var high = start
            while low < high {
                let middle = low + (high - low) / 2
                if compare(pivot, items[middle]) < 0 { high = middle } else { low = middle + 1 }
            }
            items.remove(at: start)
            items.insert(pivot, at: low)
            start += 1
        }
    }
}
