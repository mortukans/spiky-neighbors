#if DEBUG
import Combine
import os
import QuartzCore
import UIKit

/// Debug builds only, for the review hand-off. Changes no rule, number, text or layout of the game.
///
///     -reviewstart <n>   the save looks like a player who has finished levels 1 to n - 1 (3 stars each)
///     -reviewcoins <n>   Coins for that save, 1,240 when missing
///     -reviewstreak <n>  Daily Garden done on the n days before today
///     -reviewday <n>     today is day n since the first start
///     -reviewaway <s>    every absence counts as this many seconds longer
///     -reviewlevelswon <n>   levels won since the last video ad. With -reviewstart it is 4, so the next win is due
///     -reviewadlife <s>  loaded ads run out after this many seconds
///     -reviewnopebbles   Auto pebbles off
///     -reviewfavourite <id>  this neighbor was invited to the front page
///     -reviewnodrawables     for 60 s after the win panel opens the graphics chip gives the board no picture (B-021)
///     -consentFormLost, -trackingSilent, -adVanishes   a window that never opens and never answers
///     -showtouches       a white dot under every touch, for the recordings
///     -reviewprobe       Documents/review-perf.csv: seconds since launch, frames per second, memory, open screen
///     -preview -reviewset main|levels|states|key|bigtext   see ReviewTour
@MainActor
enum ReviewHelper {
    private static var probe: ReviewProbe?

    static func value(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func prepare(_ app: AppModel) {
        let arguments = ProcessInfo.processInfo.arguments
        if let text = value("-reviewstart"), let level = Int(text) {
            fill(app, nextLevel: level, coins: value("-reviewcoins").flatMap { Int($0) } ?? 1_240)
            app.services.director.setLevelsWon(4)
        }
        if let text = value("-reviewlevelswon"), let count = Int(text) {
            app.services.director.setLevelsWon(count)
        }
        if let text = value("-reviewstreak"), let days = Int(text), days > 0 {
            app.services.save.update { $0.dailyDoneKeys = []; $0.dailyStreak = 0 }
            for day in (1...days).reversed() {
                _ = app.services.economy.recordDailyWin(now: Date().addingTimeInterval(-86_400 * Double(day)))
            }
        }
        if let text = value("-reviewday"), let day = Int(text), day > 0 {
            app.services.save.update { $0.installedAt = Date().addingTimeInterval(-86_400 * Double(day - 1)) }
        }
        if let text = value("-reviewaway"), let seconds = Double(text) {
            app.services.director.reviewExtraAway = seconds
        }
        if let id = value("-reviewfavourite"), let neighbor = Neighbor(rawValue: id) {
            app.updateProgress { $0.favourite = neighbor }
        }
        if arguments.contains("-reviewnopebbles") { app.updateProgress { $0.autoPebbles = false } }
        if arguments.contains("-reviewnodrawables") { ReviewDrawables.turnOn(app) }
        if arguments.contains("-showtouches") { ReviewTouches.turnOn() }
        if arguments.contains("-reviewprobe") {
            let made = ReviewProbe(app)
            made.start()
            probe = made
        }
    }

    static func fill(_ app: AppModel, nextLevel: Int, coins: Int) {
        app.finishTutorial()
        app.services.save.update { data in
            data.highestLevelFinished = nextLevel - 1
            data.stars = [:]
            for level in 1..<max(2, nextLevel) where level < nextLevel { data.stars[level] = 3 }
            data.coins = coins
        }
        var seeds = 0
        var intros: [String] = []
        for level in 1..<max(2, nextLevel) where level < nextLevel {
            guard let record = app.record(level: level) else { continue }
            seeds += record.level.solution.count + 3
            if let intro = record.intro, intro != "home" { intros.append(intro) }
        }
        app.updateProgress { progress in
            progress.seeds = seeds
            progress.seenIntros = intros
            progress.openBoard = nil
        }
    }
}

/// Frames per second, memory and start time.
@MainActor
final class ReviewProbe: NSObject {
    private let app: AppModel
    private var link: CADisplayLink?
    private var frames = 0
    private var slowest = 0.0
    private var lastFrame: CFTimeInterval = 0
    private var second: CFTimeInterval = 0
    private var watcher: AnyCancellable?
    private var file: FileHandle?

    init(_ app: AppModel) {
        self.app = app
    }

    func start() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("review-perf.csv")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
        write("seconds_since_process_start,fps,slowest_frame_ms,memory_mb,screen")
        watcher = app.$stack.sink { [weak self] stack in
            guard let self = self, let route = stack.last else { return }
            self.write(String(format: "%.2f,,,%.0f,OPENED %@", Self.sinceStart(), Self.memory(), Self.name(route)))
        }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        if lastFrame > 0 { slowest = max(slowest, link.timestamp - lastFrame) }
        lastFrame = link.timestamp
        frames += 1
        if second == 0 { second = link.timestamp }
        let passed = link.timestamp - second
        guard passed >= 1 else { return }
        write(String(format: "%.2f,%.0f,%.0f,%.0f,%@", Self.sinceStart(), Double(frames) / passed, slowest * 1_000,
                     Self.memory(), Self.name(app.current) + (app.overlay == nil ? "" : " + panel")))
        frames = 0
        slowest = 0
        second = link.timestamp
    }

    private func write(_ line: String) {
        file?.write(Data((line + "\n").utf8))
    }

    private static func name(_ route: AppRoute) -> String {
        switch route {
        case .play(.journey(let level)): return "level \(level)"
        case .play(.daily): return "daily board"
        case .play(.quick(let run)): return "quick game garden \(run.garden) \(run.size)x\(run.size)"
        default: return String(String(describing: route).prefix { $0 != "(" })
        }
    }

    private static func sinceStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let began = info.kp_proc.p_starttime
        return Date().timeIntervalSince1970 - Double(began.tv_sec) - Double(began.tv_usec) / 1_000_000
    }

    private static func memory() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// B-021 again: the log of 23 December has 50 lines "SKView: no drawables available" 5.1 s apart, and nothing else
/// from the main thread. Here every wait for a picture takes as long and brings nothing, too.
enum ReviewDrawables {
    fileprivate static var stuckUntil: CFTimeInterval = 0
    private static var watcher: AnyCancellable?

    @MainActor
    static func turnOn(_ app: AppModel) {
        guard watcher == nil,
              let old = class_getInstanceMethod(CAMetalLayer.self, #selector(CAMetalLayer.nextDrawable)),
              let new = class_getInstanceMethod(CAMetalLayer.self, #selector(CAMetalLayer.reviewNextDrawable)) else { return }
        method_exchangeImplementations(old, new)
        watcher = app.$overlay.sink { overlay in
            if case .win? = overlay, stuckUntil == 0 { stuckUntil = CACurrentMediaTime() + 60 }
        }
    }
}

extension CAMetalLayer {
    @objc fileprivate func reviewNextDrawable() -> CAMetalDrawable? {
        if CACurrentMediaTime() < ReviewDrawables.stuckUntil {
            Logger(subsystem: "lv.spikyneighbors.app", category: "review").info("no picture for the board")
            Thread.sleep(forTimeInterval: 5.1)
            return nil
        }
        return reviewNextDrawable()
    }
}

/// Draws a dot where a finger is.
enum ReviewTouches {
    private static var isOn = false

    @MainActor
    static func turnOn() {
        guard !isOn,
              let old = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
              let new = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.reviewSendEvent(_:))) else { return }
        isOn = true
        method_exchangeImplementations(old, new)
    }
}

extension UIWindow {
    @objc fileprivate func reviewSendEvent(_ event: UIEvent) {
        reviewSendEvent(event)
        guard event.type == .touches else { return }
        for touch in event.allTouches ?? [] where touch.phase == .began || touch.phase == .moved {
            let dot = CALayer()
            dot.bounds = CGRect(x: 0, y: 0, width: 34, height: 34)
            dot.cornerRadius = 17
            dot.position = touch.location(in: self)
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.6).cgColor
            dot.borderColor = UIColor.black.withAlphaComponent(0.6).cgColor
            dot.borderWidth = 2
            dot.zPosition = 100_000
            layer.addSublayer(dot)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.45
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            dot.add(fade, forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) { dot.removeFromSuperlayer() }
        }
    }
}
#endif
