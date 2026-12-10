import Foundation
import IOKit.pwr_mgt

/// Keeps the display (and so the screen lock) from kicking in for a while.
@MainActor
final class KeepAwake: ObservableObject {
    static let steps = [30] + Array(1...24).map { $0 * 60 }   // minutes
    static let maxMinutes = 24 * 60

    @Published private(set) var isOn = false
    /// On with no end: "Protetor ativo" keeps the Mac awake until it is turned off.
    @Published private(set) var indefinite = false
    /// The no-limit run was started by "Protetor ativo", so turning it off ends it too.
    private var byProtector = false
    @Published private(set) var endsAt: Date?
    /// What the menu bar shows while on: "2h15", "29m", "40s".
    @Published private(set) var compactRemaining = ""
    /// Chosen length in minutes. While on, the countdown runs from `startedAt`.
    @Published private(set) var minutes: Int {
        didSet { UserDefaults.standard.set(minutes, forKey: "awakeMinutes") }
    }
    private var startedAt = Date.now
    /// Black screen without sleeping or locking; ends with the mouse, a key, or this timer.
    let protector = ScreenProtector()

    private var displayAssertion: IOPMAssertionID = 0
    private var activityAssertion: IOPMAssertionID = 0
    private var ticker: Timer?
    private var endTimer: Timer?
    private var clock: Timer?

    init() {
        let saved = UserDefaults.standard.integer(forKey: "awakeMinutes")
        minutes = saved == 0 ? 60 : min(max(saved, 30), Self.maxMinutes)
        if protector.autoDim { start(indefinitely: true); byProtector = true }
    }

    /// Duration chips: minutes, or nil for no limit. Starts when off; counts again from now when on.
    func run(minutes value: Int?) {
        byProtector = false
        if let value {
            minutes = value
            if isOn { startedAt = .now; indefinite = false; schedule() } else { start() }
        } else if isOn {
            indefinite = true
            scheduleIndefinite()
        } else {
            start(indefinitely: true)
        }
    }

    /// Menu bar and window symbol: moon for the active protector, cup while awake.
    var symbol: String {
        if protector.autoDim { return "moon.zzz.fill" }
        return isOn ? "cup.and.saucer.fill" : "cup.and.saucer"
    }

    /// "Protetor ativo": awake with no time limit, and the screen darkens by itself when idle.
    var protectorActive: Bool { protector.autoDim }

    func setProtectorActive(_ on: Bool) {
        objectWillChange.send()
        protector.autoDim = on
        if on {
            guard !(isOn && indefinite) else { return }   // already awake with no limit: keep it after
            byProtector = true
            if isOn { indefinite = true; scheduleIndefinite() } else { start(indefinitely: true) }
        } else if byProtector {
            stop()
        }
    }

    func setOn(_ on: Bool) {
        on ? start() : stop()
    }

    /// Monitor protector: keeps everything awake for the chosen time and blacks the screens out.
    func protectScreen() {
        if !isOn { start() }
        protector.start()
    }

    /// Slider: snaps to 30min, 1h, 2h … 24h. While on, the new length counts from now.
    func choose(_ value: Int) {
        let snapped = Self.steps.min { abs($0 - value) < abs($1 - value) } ?? 60
        guard snapped != minutes else { return }
        minutes = snapped
        if isOn && !indefinite { startedAt = .now; schedule() }
    }

    /// On: 30 more minutes. Off: stay awake for the next 30 minutes.
    func addHalfHour() {
        guard !indefinite else { return }
        if isOn {
            minutes = min(minutes + 30, Self.maxMinutes)
            schedule()
        } else {
            minutes = 30
            start()
        }
    }

    /// Counter back to 30 min, starting over from now.
    func reset() {
        guard !indefinite else { return }
        minutes = 30
        if isOn { startedAt = .now; schedule() }
    }

    // MARK: - Power management

    private func start(indefinitely: Bool = false) {
        startedAt = .now
        indefinite = indefinitely
        if displayAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Folga: manter a tela acordada" as CFString, &displayAssertion)
        }
        isOn = true
        if indefinitely { scheduleIndefinite() } else { schedule() }
    }

    /// No end time and no countdown: only the activity pokes.
    private func scheduleIndefinite() {
        endTimer?.invalidate(); endTimer = nil
        clock?.invalidate(); clock = nil
        endsAt = nil
        compactRemaining = ""
        ticker?.invalidate()
        pokeActivity()
        ticker = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pokeActivity() }
        }
    }

    private func stop() {
        if displayAssertion != 0 { IOPMAssertionRelease(displayAssertion); displayAssertion = 0 }
        if activityAssertion != 0 { IOPMAssertionRelease(activityAssertion); activityAssertion = 0 }
        ticker?.invalidate(); ticker = nil
        endTimer?.invalidate(); endTimer = nil
        clock?.invalidate(); clock = nil
        compactRemaining = ""
        if !protector.isAuto { protector.stop() }
        // Turning keep-awake off also turns "Protetor ativo" off.
        if protector.autoDim { protector.autoDim = false }
        indefinite = false
        byProtector = false
        isOn = false
        endsAt = nil
    }

    private func schedule() {
        endsAt = startedAt.addingTimeInterval(Double(minutes) * 60)
        ticker?.invalidate()
        pokeActivity()
        // Also tell the system the user is "active" so the screen saver and its lock stay away.
        ticker = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        updateCompact()
        if clock == nil {
            clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateCompact() }
            }
        }
        endTimer?.invalidate()
        endTimer = Timer.scheduledTimer(withTimeInterval: max(endsAt!.timeIntervalSinceNow, 0), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    /// Only publishes when the text changes, so the menu bar redraws once a minute.
    private func updateCompact() {
        guard let end = endsAt else { return }
        let text = Self.compact(Int(end.timeIntervalSinceNow.rounded(.up)))
        if text != compactRemaining { compactRemaining = text }
    }

    static func compact(_ seconds: Int) -> String {
        let s = max(seconds, 0)
        if s < 60 { return "\(s)s" }
        let minutes = Int((Double(s) / 60).rounded(.up))
        if minutes < 60 { return "\(minutes)m" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h" + String(format: "%02d", m)
    }

    private func tick() {
        guard let end = endsAt, end > .now else { stop(); return }
        pokeActivity()
    }

    private func pokeActivity() {
        IOPMAssertionDeclareUserActivity("Folga: manter acordado (atividade)" as CFString,
                                         kIOPMUserActiveLocal, &activityAssertion)
    }
}
