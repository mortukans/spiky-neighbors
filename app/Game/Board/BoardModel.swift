import Combine
import Foundation

/// Everything one board needs to be played. The scene draws it, the HUD reads it, the engine decides.
@MainActor
final class BoardModel: ObservableObject {
    enum Mode {
        case pebble, hedgehog
    }

    /// What a touch led to, for sound, vibration and Bramble's words.
    enum Outcome {
        case moved([SpikyEvent])
        case refused(SpikyEngine.RefusalReason)
        case petted(Neighbor)
        /// Undo took pebbles back.
        case undone
        case nothing
    }

    let level: SpikyLevel
    let tables: BoardTables
    let plants: [Plant]
    let cast: [Neighbor]
    let chapter: Chapter
    let isPractice: Bool
    let castSeed: UInt32

    @Published private(set) var state: BoardState
    @Published private(set) var blocked: [Bool]
    @Published private(set) var fogged: [Bool]
    @Published var mode: Mode = .pebble
    @Published private(set) var canUndo = false
    /// The hint that is open now. The board does not take moves while it is set.
    @Published private(set) var openHint: SpikySolver.Step?
    @Published var autoPebbles: Bool
    /// Bramble's nose is running over the board (sniff). The board takes no moves meanwhile.
    @Published private(set) var isSniffing = false
    /// Onboarding only (LOOP agent): when set, touches on other cells do nothing. Moves played from code are not limited.
    var allowedCells: Set<Int>?

    /// Right hedgehogs in a row, for the combo words and sounds.
    private(set) var combo = 0
    private(set) var hintsUsed = 0
    private(set) var sniffsUsed = 0

    /// The scene listens here and plays the show.
    var onEvents: (([SpikyEvent]) -> Void)?
    /// HUD, sound and the play session listen here.
    var onOutcome: ((Outcome) -> Void)?

    private var history: [BoardState] = []

    init(
        level: SpikyLevel,
        plantSeed: UInt32,
        cast: [Neighbor],
        chapter: Chapter,
        isPractice: Bool,
        hearts: Int = 3,
        autoPebbles: Bool,
        resumeFrom saved: BoardState? = nil,
        hintsUsed: Int = 0,
        sniffsUsed: Int = 0
    ) {
        let tables = BoardTables(level)
        let start = saved ?? SpikyEngine.createState(level, hearts: hearts)
        self.level = level
        self.tables = tables
        self.plants = BedPlanner.plants(for: level, tables: tables, seed: plantSeed)
        self.cast = cast
        self.castSeed = plantSeed
        self.chapter = chapter
        self.isPractice = isPractice
        self.autoPebbles = autoPebbles
        self.state = start
        self.blocked = SpikyEngine.blocked(level, tables, cells: start.cells)
        self.fogged = SpikyEngine.fogged(level, tables, cells: start.cells)
        self.hintsUsed = hintsUsed
        self.sniffsUsed = sniffsUsed
    }

    /// Which neighbor lives on this home. Snooze always plays the sleeper.
    func neighbor(at cell: Int) -> Neighbor {
        if level.sleepers.contains(cell) { return .snooze }
        guard !cast.isEmpty else { return .bramble }
        let place = level.solution.firstIndex(of: cell) ?? cell
        return cast[(place + Int(castSeed)) % cast.count]
    }

    var hedgehogsLeft: Int {
        return level.solution.count - state.cells.filter { $0 == .hedgehog }.count
    }

    var isOpen: Bool { return state.status == .playing && openHint == nil && !isSniffing }

    // MARK: Touches

    /// First touch on a cell. Returns true when the touch may go on as a drag, and whether the drag removes pebbles.
    func touchDown(_ cell: Int, isSecondTap: Bool) -> (canDrag: Bool, removes: Bool) {
        guard isOpen else { return (false, false) }
        // One tap places in Hedgehog mode. A second tap out of habit must not cost a second heart (R01 B-008).
        if mode == .hedgehog, isSecondTap { return (false, false) }
        if state.cells[cell] == .hedgehog {
            onOutcome?(.petted(neighbor(at: cell)))
            return (false, false)
        }
        if let allowed = allowedCells, !allowed.contains(cell) {
            // The tutorial waits for another spot: a wiggle and a soft click (R01 B-036).
            refuse(cell)
            return (false, false)
        }
        if state.cells[cell] == .pond || (autoPebbles && blocked[cell]) {
            refuse(cell)
            return (false, false)
        }
        if mode == .hedgehog || isSecondTap {
            play(.place(cell))
            return (false, false)
        }
        let removes = state.cells[cell] == .pebble
        play(removes ? .unmark(cell) : .mark(cell))
        return (true, removes)
    }

    /// The finger moved on to another cell during a drag. One drag is one undo step.
    func dragOver(_ cell: Int, removes: Bool) {
        guard isOpen, allowedCells?.contains(cell) ?? true else { return }
        if autoPebbles && blocked[cell] { return }
        if removes, state.cells[cell] == .pebble { play(.unmark(cell), isPartOfDrag: true) }
        if !removes, state.cells[cell] == .empty { play(.mark(cell), isPartOfDrag: true) }
    }

    private func refuse(_ cell: Int) {
        onEvents?([.refuse(cell)])
        onOutcome?(.refused(SpikyEngine.refusalReason(cell, state: state, level: level, tables: tables)))
    }

    // MARK: Moves

    @discardableResult
    func play(_ move: SpikyMove, isPartOfDrag: Bool = false) -> [SpikyEvent] {
        let before = state
        let result = SpikyEngine.apply(move, to: state, level: level, tables: tables, safe: isPractice)
        guard let first = result.events.first else { return [] }
        if case .refuse(let cell) = first {
            refuse(cell)
            return result.events
        }
        state = result.state

        switch first {
        case .mark, .unmark:
            if !isPartOfDrag {
                history.append(before)
                if history.count > 60 { history.removeFirst() }
            }
        case .place:
            combo += 1
            history.removeAll()
        case .ouch:
            combo = 0
            history.removeAll()
        default:
            break
        }
        canUndo = !history.isEmpty
        blocked = SpikyEngine.blocked(level, tables, cells: state.cells)
        fogged = SpikyEngine.fogged(level, tables, cells: state.cells)
        onEvents?(result.events)
        onOutcome?(.moved(result.events))
        return result.events
    }

    /// Takes back the last pebble action. Hedgehogs and hearts stay.
    func undo() {
        guard isOpen, let last = history.popLast() else { return }
        let events: [SpikyEvent] = state.cells.indices.compactMap { cell in
            if state.cells[cell] == last.cells[cell] { return nil }
            return last.cells[cell] == .pebble ? .mark(cell) : .unmark(cell)
        }
        state = last
        canUndo = !history.isEmpty
        blocked = SpikyEngine.blocked(level, tables, cells: state.cells)
        onEvents?(events)
        onOutcome?(.undone)
    }

    func revive() {
        play(.revive)
    }

    // MARK: Helpers

    /// Looks for the next hint without opening it. `.fix` is free of charge, every other hint costs one.
    func findHint() -> SpikySolver.Step? {
        guard isOpen else { return nil }
        return SpikySolver.hint(level, tables, state: state, autoPebbles: autoPebbles)
    }

    func open(_ hint: SpikySolver.Step) {
        guard isOpen else { return }
        if hint.kind != .fix { hintsUsed += 1 }
        openHint = hint
    }

    /// The button on the hint card. Returns the moves to play one after another:
    /// hedgehogs 260 ms apart, pebbles 45 ms apart.
    func closeHint() -> [SpikyMove] {
        guard let hint = openHint else { return [] }
        openHint = nil
        if hint.kind == .fix { return hint.cells.map { SpikyMove.unmark($0) } }
        if !hint.place.isEmpty { return hint.place.map { SpikyMove.place($0) } }
        return hint.out.map { SpikyMove.mark($0) }
    }

    func findSniff() -> Int? {
        guard isOpen else { return nil }
        return SpikySolver.sniff(level, tables, state: state)
    }

    /// Locks the board while the nose runs over it. Call `endSniff` when the animation is done.
    func beginSniff() {
        guard isOpen else { return }
        sniffsUsed += 1
        isSniffing = true
    }

    /// The nose found the spot: the hedgehog moves in. A sniff is never a mistake (it comes from the solution).
    func endSniff(at cell: Int) {
        guard isSniffing else { return }
        isSniffing = false
        play(.place(cell))
    }

    /// The settings switch "Auto pebbles" changed while the board is open.
    func setAutoPebbles(_ isOn: Bool) {
        guard autoPebbles != isOn else { return }
        autoPebbles = isOn
    }
}
