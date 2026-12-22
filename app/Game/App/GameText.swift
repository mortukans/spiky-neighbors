import Foundation

/// Reads strings.en.json. A value is one text or a list of texts (Bramble then picks one).
/// Before the first translation, move the file into a String Catalog and keep the same keys.
struct GameText {
    private var single: [String: String] = [:]
    private var lists: [String: [String]] = [:]

    static let shared = GameText.load()

    static func load(resource: String = "strings.en", bundle: Bundle = .main) -> GameText {
        var text = GameText()
        guard let url = bundle.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            assertionFailure("strings.en.json is missing or is not a JSON object")
            return text
        }
        for (key, value) in dictionary {
            if let one = value as? String { text.single[key] = one }
            if let many = value as? [String] { text.lists[key] = many }
        }
        return text
    }

    /// `text("hint.unit.row", ["n": "3"])` gives "row 3".
    func callAsFunction(_ key: String, _ values: [String: String] = [:]) -> String {
        guard var result = single[key] ?? lists[key]?.randomElement() else {
            assertionFailure("missing text \(key)")
            return key
        }
        for (name, value) in values {
            result = result.replacingOccurrences(of: "{\(name)}", with: value)
        }
        return result
    }

    func list(_ key: String) -> [String] {
        return lists[key] ?? []
    }
}

/// Turns a logical step into the sentence on the hint card. Port of `units` and `hintText` in ui.js.
struct HintWriter {
    let text: GameText
    let plants: [Plant]
    /// Cells still under fog.
    let fog: [Bool]

    func sentence(for step: SpikySolver.Step) -> String {
        switch step.kind {
        case .fix: return text("hint.fix")
        case .space: return text("hint.space")
        case .technique(let technique): return sentence(for: step, technique: technique)
        }
    }

    private func sentence(for step: SpikySolver.Step, technique: Technique) -> String {
        guard let first = step.from.first else { return text("hint.fix") }
        let values = [
            "a": name(step.from),
            "b": step.to.isEmpty ? "" : name(step.to),
            "n": String(first.need)
        ]
        let key: String
        switch technique {
        case .single:
            if first.kind == .hose {
                key = "hint.single.hose"
            } else {
                key = first.need == 1 ? "hint.single.one" : "hint.single.two"
            }
        case .confine:
            key = step.to.first?.kind == .hose ? "hint.confine.hose" : "hint.confine"
        case .squeeze:
            key = "hint.squeeze"
        case .crowd:
            key = first.need > 1 ? "hint.crowd.two" : "hint.crowd"
        case .pair, .triple:
            key = "hint.group"
        }
        var sentence = text(key, values)
        sentence = sentence.prefix(1).uppercased() + sentence.dropFirst()
        if first.kind == .bed, step.cells.contains(where: { fog[$0] }) {
            sentence += " " + text("hint.fog")
        }
        return sentence
    }

    private func name(_ units: [SpikySolver.Unit]) -> String {
        guard let first = units.first else { return "" }
        if first.kind == .hose { return text("hint.unit.hose") }
        let names = units.map { unit in
            unit.kind == .bed ? text(plants[unit.id].nameKey) : String(unit.id + 1)
        }
        if names.count == 1 {
            switch first.kind {
            case .bed: return text("hint.unit.bed", ["bed": names[0]])
            case .row: return text("hint.unit.row", ["n": names[0]])
            case .col, .hose: return text("hint.unit.col", ["n": names[0]])
            }
        }
        let list = text("hint.and", [
            "a": names.dropLast().joined(separator: ", "),
            "b": names[names.count - 1]
        ])
        switch first.kind {
        case .bed: return text("hint.unit.beds", ["list": list])
        case .row: return text("hint.unit.rows", ["list": list])
        case .col, .hose: return text("hint.unit.cols", ["list": list])
        }
    }
}
