import AVFoundation
import Foundation

/// The sound names shared by all games. A game adds its own in an extension:
///     extension SoundName { static let slurpShort = SoundName("slurp_short") }
struct SoundName: Hashable {
    let file: String

    init(_ file: String) {
        self.file = file
    }

    static let button = SoundName("button")
    static let coin = SoundName("coin")
    static let win = SoundName("win")
    static let fail = SoundName("fail")
    static let star1 = SoundName("star1")
    static let star2 = SoundName("star2")
    static let star3 = SoundName("star3")
    static let unlock = SoundName("unlock")
    static let hint = SoundName("hint")
    static let popup = SoundName("popup")

    /// combo1 to combo5; higher combos keep the fifth sound.
    static func combo(_ step: Int) -> SoundName {
        return SoundName("combo\(min(5, max(1, step)))")
    }

    static let common: [SoundName] = [
        .button, .coin, .win, .fail, .star1, .star2, .star3, .unlock, .hint, .popup,
        .combo(1), .combo(2), .combo(3), .combo(4), .combo(5)
    ]
}

/// Sounds and music. The "ambient" session respects the silent switch and lets the player's own music go on.
@MainActor
final class AudioManager {
    private let voicesPerSound = 4
    private let extensions = ["m4a", "caf", "wav", "mp3"]

    private var pools: [SoundName: [AVAudioPlayer]] = [:]
    private var nextVoice: [SoundName: Int] = [:]
    private var music: AVAudioPlayer?
    private var isMusicOn = true
    private var isSoundOn = true
    private var isSuspended = false
    private var interruptionObserver: NSObjectProtocol?

    var musicVolume: Float = 0.32 {
        didSet { music?.volume = musicVolume }
    }

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let isOver = raw == AVAudioSession.InterruptionType.ended.rawValue
            Task { @MainActor [weak self] in
                if isOver { self?.updateMusic() }
            }
        }
    }

    /// Call once at launch with the game's own sounds added to the common ones.
    func prepare(sounds: [SoundName], musicFile: String? = "music_loop") {
        activateSession()
        // Four players for each of 21 sounds took a second on the main thread before the first screen moved (R01-16).
        // Now they are made one after another in the background: the button and the win first, then music, then the
        // rest. A sound that is asked for earlier is made at that moment.
        let all = [SoundName.button, .win] + (SoundName.common + sounds).filter { $0 != .button && $0 != .win }
        let voices = voicesPerSound
        Task { @MainActor [weak self] in
            await AudioManager.sessionIsReady()
            for (index, sound) in all.enumerated() {
                guard let self = self else { return }
                if index == 2, let musicFile = musicFile, let url = self.fileURL(musicFile) {
                    let made = await AudioManager.players(url, count: 1)
                    self.startMusic(made.players.first)
                }
                guard self.pools[sound] == nil, let url = self.fileURL(sound.file) else { continue }
                let made = await AudioManager.players(url, count: voices)
                if self.pools[sound] == nil { self.pools[sound] = made.players }
            }
        }
    }

    private func startMusic(_ player: AVAudioPlayer?) {
        music = player
        music?.numberOfLoops = -1
        music?.volume = musicVolume
        updateMusic()
    }

    /// Carries players from the background to the main actor. Nobody else has them in between.
    private struct Made: @unchecked Sendable {
        let players: [AVAudioPlayer]
    }

    private static func players(_ url: URL, count: Int) async -> Made {
        return await Task.detached(priority: .utility) {
            var made: [AVAudioPlayer] = []
            for _ in 0..<count {
                guard let player = try? AVAudioPlayer(contentsOf: url) else { continue }
                player.prepareToPlay()
                made.append(player)
            }
            return Made(players: made)
        }.value
    }

    func apply(musicOn: Bool, soundOn: Bool) {
        isMusicOn = musicOn
        isSoundOn = soundOn
        if !soundOn {
            pools.values.forEach { pool in pool.forEach { $0.stop() } }
        }
        updateMusic()
    }

    func play(_ sound: SoundName, volume: Float = 1) {
        guard isSoundOn, !isSuspended else { return }
        loadPool(sound)
        guard let pool = pools[sound], !pool.isEmpty else { return }
        let index = (nextVoice[sound] ?? 0) % pool.count
        nextVoice[sound] = index + 1
        let player = pool[index]
        player.volume = volume
        player.currentTime = 0
        player.play()
    }

    /// While an ad is on screen or the app is in the background.
    func suspend() {
        isSuspended = true
        music?.pause()
        pools.values.forEach { pool in pool.forEach { $0.stop() } }
    }

    func resume() {
        isSuspended = false
        fadeTask?.cancel()
        fadeTask = nil
        activateSession()
        music?.volume = musicVolume
        updateMusic()
    }

    // MARK: Ads (01-DEVELOPER-AGENT.md section 7: fade out before an ad, back in over 600 ms)

    private var fadeTask: Task<Void, Never>?

    /// Just before a full-screen ad: sounds stop, the music fades out and pauses.
    func fadeOutForAd(seconds: Double = 0.25) {
        isSuspended = true
        pools.values.forEach { pool in pool.forEach { $0.stop() } }
        fadeTask?.cancel()
        guard let music = music, music.isPlaying else { return }
        music.setVolume(0, fadeDuration: seconds)
        fadeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self = self, !Task.isCancelled, self.isSuspended else { return }
            self.music?.pause()
        }
    }

    /// After the ad: the music starts again from silence and fades in.
    func fadeInAfterAd(seconds: Double = 0.6) {
        isSuspended = false
        fadeTask?.cancel()
        fadeTask = nil
        activateSession()
        guard let music = music else { return }
        music.volume = 0
        updateMusic()
        if music.isPlaying {
            music.setVolume(musicVolume, fadeDuration: seconds)
        } else {
            music.volume = musicVolume
        }
    }

    // MARK: Private

    private func activateSession() {
        // Apple warns that both calls can freeze the main thread ("AVAudioSession Hang Risk" in logs/console.txt).
        AudioManager.sessionQueue.async {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.ambient, mode: .default, options: [])
            try? session.setActive(true, options: [])
        }
    }

    /// Music must not start before the session is "ambient", or it would stop the player's own music.
    private static func sessionIsReady() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            sessionQueue.async { done.resume() }
        }
    }

    private static let sessionQueue = DispatchQueue(label: "audio.session", qos: .userInitiated)

    private func updateMusic() {
        guard let music = music else { return }
        let playerHasOwnMusic = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
        if isMusicOn, !isSuspended, !playerHasOwnMusic {
            if !music.isPlaying { music.play() }
        } else {
            music.pause()
        }
    }

    private func loadPool(_ sound: SoundName) {
        guard pools[sound] == nil, let url = fileURL(sound.file) else { return }
        var pool: [AVAudioPlayer] = []
        for _ in 0..<voicesPerSound {
            if let player = try? AVAudioPlayer(contentsOf: url) {
                player.prepareToPlay()
                pool.append(player)
            }
        }
        pools[sound] = pool
    }

    private func fileURL(_ name: String) -> URL? {
        for ext in extensions {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "audio") { return url }
        }
        return nil
    }
}
