import XCTest

/// XCUICoordinate reads the whole screen before every tap, which takes seconds on a virtual Mac and makes the timing
/// of a double tap a matter of luck. This hands the touches straight to the test daemon with exact times.
/// The classes are private parts of XCTest (WebDriverAgent and others use them the same way): test target only.
enum DirectTouch {
    struct Tap {
        let place: CGPoint
        let time: Double
        var length = 0.06
    }

    /// False when this Xcode does not have the classes; the caller then uses XCUICoordinate.
    static func taps(_ taps: [Tap]) -> Bool {
        return send(taps.compactMap { tap in
            path(from: tap.place, at: tap.time).map { path in
                lift(path, at: tap.time + tap.length)
                return path
            }
        }, expected: taps.count)
    }

    static func drag(_ places: [CGPoint], seconds: Double) -> Bool {
        guard let first = places.first, let path = path(from: first, at: 0) else { return false }
        var steps: [CGPoint] = []
        for (from, to) in zip(places, places.dropFirst()) {
            for part in 1...12 {
                let share = CGFloat(part) / 12
                steps.append(CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
            }
        }
        for (index, place) in steps.enumerated() {
            move(path, to: place, at: 0.08 + seconds * Double(index + 1) / Double(max(1, steps.count)))
        }
        lift(path, at: 0.16 + seconds)
        return send([path], expected: 1)
    }

    // MARK: Private parts of XCTest

    private static func path(from place: CGPoint, at time: Double) -> NSObject? {
        guard let made = make("XCPointerEventPath") else { return nil }
        let selector = NSSelectorFromString("initForTouchAtPoint:offset:")
        guard made.responds(to: selector) else { return nil }
        typealias Method = @convention(c) (NSObject, Selector, CGPoint, Double) -> NSObject
        return unsafeBitCast(made.method(for: selector), to: Method.self)(made, selector, place, time)
    }

    private static func move(_ path: NSObject, to place: CGPoint, at time: Double) {
        let selector = NSSelectorFromString("moveToPoint:atOffset:")
        guard path.responds(to: selector) else { return }
        typealias Method = @convention(c) (NSObject, Selector, CGPoint, Double) -> Void
        unsafeBitCast(path.method(for: selector), to: Method.self)(path, selector, place, time)
    }

    private static func lift(_ path: NSObject, at time: Double) {
        let selector = NSSelectorFromString("liftUpAtOffset:")
        guard path.responds(to: selector) else { return }
        typealias Method = @convention(c) (NSObject, Selector, Double) -> Void
        unsafeBitCast(path.method(for: selector), to: Method.self)(path, selector, time)
    }

    private static func make(_ name: String) -> NSObject? {
        guard let type = NSClassFromString(name) as? NSObject.Type else { return nil }
        return type.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject
    }

    private static func send(_ paths: [NSObject], expected: Int) -> Bool {
        guard paths.count == expected, let empty = make("XCSynthesizedEventRecord") else { return false }
        let initRecord = NSSelectorFromString("initWithName:interfaceOrientation:")
        guard empty.responds(to: initRecord) else { return false }
        typealias InitMethod = @convention(c) (NSObject, Selector, NSString, Int) -> NSObject
        let record = unsafeBitCast(empty.method(for: initRecord), to: InitMethod.self)(empty, initRecord, "review", 1)
        let add = NSSelectorFromString("addPointerEventPath:")
        guard record.responds(to: add) else { return false }
        paths.forEach { _ = record.perform(add, with: $0) }

        guard let sessionType = NSClassFromString("XCTRunnerDaemonSession") as? NSObject.Type,
              let session = sessionType.perform(NSSelectorFromString("sharedSession"))?.takeUnretainedValue() as? NSObject,
              let proxy = session.perform(NSSelectorFromString("daemonProxy"))?.takeUnretainedValue() as? NSObject else { return false }
        let selector = NSSelectorFromString("_XCT_synthesizeEvent:completion:")
        typealias SendMethod = @convention(c) (NSObject, Selector, NSObject, @escaping @convention(block) (NSError?) -> Void) -> Void
        let gate = DispatchSemaphore(value: 0)
        var problem: NSError?
        unsafeBitCast(proxy.method(for: selector), to: SendMethod.self)(proxy, selector, record) { error in
            problem = error
            gate.signal()
        }
        let isDone = gate.wait(timeout: .now() + 20) == .success
        if let problem = problem { print("REVIEW direct touch: \(problem)") }
        return isDone && problem == nil
    }
}
