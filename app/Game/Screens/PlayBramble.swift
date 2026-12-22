import SwiftUI

/// Bramble above the board: his face and his words. GAME-DESIGN.md section 12, last line:
/// thinks after 14 s without a move, sleeps after 32 s, worried on the last heart.
@MainActor
final class BrambleCoach: ObservableObject {
    /// The end of the picture name: idle, happy, think, asleep, ouch, smug, worried.
    @Published private(set) var face = "idle"
    @Published private(set) var line: String?
    /// Goes up on every change of mood, for the little squash and hop.
    @Published private(set) var bounce = 0

    /// The face to go back to: worried on the last heart, idle otherwise.
    var restingFace: () -> String = { "idle" }

    private var faceTask: Task<Void, Never>?
    private var lineTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?

    /// A face for `seconds`, then back to the resting face. Nil keeps it.
    func mood(_ name: String, for seconds: Double? = 1.3) {
        face = name
        bounce += 1
        faceTask?.cancel()
        guard let seconds = seconds else { return }
        faceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self = self else { return }
            self.face = self.restingFace()
        }
    }

    func say(_ words: String, for seconds: Double = 1.9) {
        line = words
        lineTask?.cancel()
        lineTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.line = nil
        }
    }

    func hush() {
        lineTask?.cancel()
        line = nil
    }

    /// Call after every move: Bramble wakes up, then thinks after 14 s and falls asleep after 32 s.
    func noteMove(idleLine: @escaping () -> String) {
        idleTask?.cancel()
        if face == "think" || face == "asleep" { mood(restingFace(), for: nil) }
        idleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 14_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            self.mood("think", for: nil)
            self.say(idleLine(), for: 2.4)
            try? await Task.sleep(nanoseconds: 18_000_000_000)
            guard !Task.isCancelled else { return }
            self.mood("asleep", for: nil)
        }
    }

    func stopIdle() {
        idleTask?.cancel()
    }

    func stop() {
        faceTask?.cancel()
        lineTask?.cancel()
        idleTask?.cancel()
    }
}

private struct Squash {
    var x: CGFloat = 1
    var y: CGFloat = 1
    var lift: CGFloat = 0
}

/// Bramble peeking over the rim, with his speech bubble.
struct BramblePeek: View {
    @ObservedObject var coach: BrambleCoach
    let metrics: PlayMetrics
    let isCalm: Bool

    var body: some View {
        let width = metrics.peek
        Image("hog_bramble_\(coach.face)")
            .resizable()
            .scaledToFit()
            .frame(width: width, height: width)
            .modifier(Breathing(isOn: !isCalm))
            .keyframeAnimator(initialValue: Squash(), trigger: coach.bounce) { content, value in
                content
                    .scaleEffect(x: value.x, y: value.y, anchor: .bottom)
                    .offset(y: value.lift)
            } keyframes: { _ in
                KeyframeTrack(\.x) {
                    CubicKeyframe(isCalm ? 1 : 1.08, duration: 0.09)
                    CubicKeyframe(isCalm ? 1 : 0.95, duration: 0.14)
                    CubicKeyframe(1, duration: 0.13)
                }
                KeyframeTrack(\.y) {
                    CubicKeyframe(isCalm ? 1 : 0.9, duration: 0.09)
                    CubicKeyframe(isCalm ? 1 : 1.07, duration: 0.14)
                    CubicKeyframe(1, duration: 0.13)
                }
                KeyframeTrack(\.lift) {
                    CubicKeyframe(0, duration: 0.09)
                    CubicKeyframe(isCalm ? 0 : -9, duration: 0.14)
                    CubicKeyframe(0, duration: 0.13)
                }
            }
            .shadow(color: PlayTone.shade.opacity(0.25), radius: 3, y: 3)
            .overlay(alignment: metrics.isCompact ? .leading : .top) {
                bubble
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var bubble: some View {
        if let line = coach.line {
            if metrics.isCompact {
                PlaySpeechBubble(text: line, pointsLeft: true, size: 13.5)
                    .frame(width: 150, alignment: .leading)
                    .offset(x: width + 2, y: -6)
                    .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            } else {
                PlaySpeechBubble(text: line, size: 15)
                    .frame(width: 204)
                    .alignmentGuide(.top) { $0[.bottom] }
                    .offset(y: 26)
                    .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
            }
        }
    }

    private var width: CGFloat {
        return metrics.peek * 0.9
    }
}

/// Breathing 2.6 s. Off with Reduce Motion or "Less motion".
private struct Breathing: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.phaseAnimator([false, true]) { view, phase in
                view.scaleEffect(x: phase ? 0.985 : 1, y: phase ? 1.02 : 1, anchor: .bottom)
            } animation: { _ in
                .easeInOut(duration: 1.3)
            }
        } else {
            content
        }
    }
}

/// Three hearts in a pill. A lost heart grows to 1.9 and fades over 400 ms; the grey heart stays.
struct HeartsPill: View {
    @Environment(\.theme) private var theme
    let hearts: Int
    let metrics: PlayMetrics
    let isCalm: Bool
    let isPractice: Bool

    var body: some View {
        PaperPill(height: metrics.pill) {
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { index in
                    ZStack {
                        Image("heart_empty").resizable().scaledToFit()
                        Image("heart_full").resizable().scaledToFit()
                            .scaleEffect(index < hearts ? 1 : 1.9)
                            .rotationEffect(.degrees(index < hearts ? 0 : 20))
                            .opacity(index < hearts ? 1 : 0)
                    }
                    .frame(width: metrics.heart, height: metrics.heart)
                    .animation(.timingCurve(0.5, 0, 0.8, 0.4, duration: 0.4), value: hearts)
                }
            }
        }
        .modifier(LastHeartPulse(isOn: hearts == 1 && !isPractice && !isCalm))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GameText.shared("play.a11y.hearts", ["n": String(hearts)]))
    }
}

private struct LastHeartPulse: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.phaseAnimator([false, true]) { view, phase in
                view.scaleEffect(phase ? 1.06 : 1)
            } animation: { _ in
                .easeInOut(duration: 0.5)
            }
        } else {
            content
        }
    }
}
