import AppTrackingTransparency
import Combine
import UIKit
import UserMessagingPlatform

/// Order: Google's consent form (UMP), then Apple's tracking question (ATT), then the ad SDK starts.
///
/// Nothing is asked on the first launch. The questions come after level 3 (`consentAfterLevel`), just before ads can
/// start at level 4, or earlier if the player taps a rewarded offer. From then on every launch starts the ads silently.
@MainActor
final class ConsentManager: ObservableObject {
    /// When true, Settings must show a "Privacy choices" row that calls showPrivacyOptions().
    @Published private(set) var needsPrivacyRow = false

    private let analytics: AnalyticsLogging
    private let startAds: () -> Void
    private var isRunning = false
    /// True once the questions are answered (or were answered on an earlier launch) and the ad SDK has started.
    private(set) var isFinished = false
    /// The ad SDK is running. Can be true before `isFinished`: Apple's question may still be open (see refreshOnLaunch).
    private(set) var hasStartedAds = false
    private var didUpdateInfo = false
    /// When the last automatic try ended without an answer (no network). The automatic try then waits a while,
    /// so flight mode does not slow down every level end.
    private var lastFailedTry: Date?
    private let finishedKey = "consent_flow_finished"

    /// - Parameter isEnabled: false in previews and UI tests, where no window may appear.
    init(analytics: AnalyticsLogging, isEnabled: Bool, startAds: @escaping () -> Void) {
        self.analytics = analytics
        isFinished = !isEnabled
        self.startAds = startAds
    }

    /// Call on every launch. Google asks for the consent status to be refreshed each time. Shows no window.
    func refreshOnLaunch() async {
        if isFinished {
            start()
            return
        }
        await updateInfo()
        let formIsWaiting = ConsentInformation.shared.consentStatus == .required
        let askedBefore = UserDefaults.standard.bool(forKey: finishedKey)
        if ConsentInformation.shared.canRequestAds, !formIsWaiting, askedBefore {
            // Apple's question could not be asked last time (the app was just being left): ads start, the question comes
            // after the next win. Before, it never came again.
            isFinished = !needsTrackingQuestion
            start()
        }
    }

    private func start() {
        hasStartedAds = true
        startAds()
    }

    /// The automatic call at the end of a level. Like runFlowIfNeeded, but after a try without network it waits
    /// five minutes before it tries again, so no level end waits for a network that is not there.
    func runFlowIfDue() async {
        if let failed = lastFailedTry, Date().timeIntervalSince(failed) < 300 { return }
        await runFlowIfNeeded()
    }

    /// Shows what still has to be asked, then starts the ads. Safe to call many times; does nothing once finished.
    /// A rewarded button calls this directly: the player asked for an ad, so it always tries.
    func runFlowIfNeeded() async {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        defer { isRunning = false }

        if !didUpdateInfo {
            await updateInfo()
        }
        // Without an answer from Google there is no form to show, and the player may be waiting on "Next".
        if didUpdateInfo, ConsentInformation.shared.consentStatus == .required {
            // Loading and showing are two steps: on a bad connection the form could load for minutes, and the win panel
            // took no touch all that time (R03-02). A form that comes too late is not shown over the next level.
            if let form = await loadForm(seconds: 5), let presenter = TopViewController.find() {
                let isDone: Void? = await Patience.answer(within: 5, isOpen: { TopViewController.isGameCovered }) {
                    #if DEBUG
                    // Tests: a form that never opens and never calls back.
                    if ProcessInfo.processInfo.arguments.contains("-consentFormLost") { await Patience.silence() }
                    #endif
                    try? await form.present(from: presenter)
                }
                if isDone == nil { analytics.log(.custom(name: "no_answer", params: ["from": "consent_form"])) }
            }
        }
        refreshPrivacyRow()

        if ConsentInformation.shared.canRequestAds {
            await askTrackingIfUseful()
            isFinished = true
            UserDefaults.standard.set(true, forKey: finishedKey)
            lastFailedTry = nil
            start()
        } else {
            lastFailedTry = Date()
        }
        analytics.log(.consentFinished(
            canRequestAds: ConsentInformation.shared.canRequestAds,
            tracking: trackingText
        ))
    }

    /// Opens Google's form again so the player can change their mind.
    func showPrivacyOptions() async {
        guard let presenter = TopViewController.find() else { return }
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: presenter)
        } catch {
            return
        }
        refreshPrivacyRow()
    }

    // MARK: Steps

    private func updateInfo() async {
        let parameters = RequestParameters()
        #if DEBUG
        // To see the EU form while testing outside the EU, uncomment these lines and add your device ID,
        // which UMP prints in the Xcode console.
        // let debug = DebugSettings()
        // debug.geography = .EEA
        // debug.testDeviceIdentifiers = ["YOUR-DEVICE-ID"]
        // parameters.debugSettings = debug
        #endif
        // Offline the SDK usually answers at once with an error; the 3 s limit covers a network that hangs.
        let gate = AnswerGate()
        #if DEBUG
        let isSilent = ProcessInfo.processInfo.arguments.contains("-consentSilent")
        #else
        let isSilent = false
        #endif
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if !isSilent {
                ConsentInformation.shared.requestConsentInfoUpdate(with: parameters) { error in
                    DispatchQueue.main.async {
                        if error == nil { gate.answered = true }
                        if gate.open() { continuation.resume() }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if gate.open() { continuation.resume() }
            }
        }
        didUpdateInfo = gate.answered
        refreshPrivacyRow()
    }

    /// Nil when Google's form did not load in time.
    private func loadForm(seconds: Double) async -> ConsentForm? {
        let answer = FormAnswer()
        return await withCheckedContinuation { (continuation: CheckedContinuation<ConsentForm?, Never>) in
            answer.continuation = continuation
            Task { @MainActor in
                #if DEBUG
                // Tests: a connection on which the form never arrives.
                if ProcessInfo.processInfo.arguments.contains("-consentFormStalls") { return }
                #endif
                answer.give(try? await ConsentForm.load())
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                answer.give(nil)
            }
        }
    }

    private func refreshPrivacyRow() {
        needsPrivacyRow = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    private var needsTrackingQuestion: Bool {
        return ATTrackingManager.trackingAuthorizationStatus == .notDetermined && !storageConsentWasRefused
    }

    private func askTrackingIfUseful() async {
        guard needsTrackingQuestion else { return }
        // iOS ignores the request while another window is closing or the app is not active.
        try? await Task.sleep(nanoseconds: 600_000_000)
        guard UIApplication.shared.applicationState == .active else { return }
        // The question makes the app inactive while it is open. Active for 5 s without an answer: it never came.
        let answer = await Patience.answer(within: 5) {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-trackingSilent") { await Patience.silence() }
            #endif
            return await ATTrackingManager.requestTrackingAuthorization()
        }
        if answer == nil { analytics.log(.custom(name: "no_answer", params: ["from": "tracking"])) }
    }

    /// Someone who just said no to storage in the EU form should not be asked about tracking right after it.
    /// The keys are part of the IAB TCF standard that UMP writes to UserDefaults.
    private var storageConsentWasRefused: Bool {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: "IABTCF_gdprApplies") == 1,
              let purposes = defaults.string(forKey: "IABTCF_PurposeConsents") else { return false }
        return !purposes.hasPrefix("1")
    }

    private var trackingText: String {
        switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "not_determined"
        @unknown default: return "unknown"
        }
    }
}

/// Hands over the form once; whatever comes after the first answer is dropped.
@MainActor
private final class FormAnswer {
    var continuation: CheckedContinuation<ConsentForm?, Never>?

    func give(_ form: ConsentForm?) {
        continuation?.resume(returning: form)
        continuation = nil
    }
}

/// Resumes a continuation once, whichever of the SDK answer and the time limit comes first. Used on the main queue only.
private final class AnswerGate {
    var answered = false
    private var isOpen = false

    func open() -> Bool {
        guard !isOpen else { return false }
        isOpen = true
        return true
    }
}
