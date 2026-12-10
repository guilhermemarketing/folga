import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac awake for a while. By default the display stays on too (no screen saver, no
/// lock); with `screenCanSleep` only the system stays awake: the display sleeps and locks as
/// usual, while downloads, builds and agents keep running.
@MainActor
final class KeepAwake: ObservableObject {
    static let steps = [30] + Array(1...24).map { $0 * 60 }   // minutes
    static let maxMinutes = 24 * 60

    @Published private(set) var isOn = false
    @Published private(set) var endsAt: Date?
    /// What the menu bar shows while on: "2h15", "29m", "40s".
    @Published private(set) var compactRemaining = ""
    /// Chosen length in minutes. While on, the countdown runs from `startedAt`.
    @Published private(set) var minutes: Int {
        didSet { UserDefaults.standard.set(minutes, forKey: "awakeMinutes") }
    }
    /// Let the display sleep (and the screen lock) while the Mac itself stays awake.
    @Published var screenCanSleep: Bool {
        didSet {
            UserDefaults.standard.set(screenCanSleep, forKey: "awakeScreenCanSleep")
            if isOn { applyAssertions(); schedule() }
        }
    }
    private var startedAt = Date.now

    private var displayAssertion: IOPMAssertionID = 0
    private var systemAssertion: IOPMAssertionID = 0
    private var activityAssertion: IOPMAssertionID = 0
    private var ticker: Timer?
    private var endTimer: Timer?
    private var clock: Timer?

    init() {
        let saved = UserDefaults.standard.integer(forKey: "awakeMinutes")
        minutes = saved == 0 ? 60 : min(max(saved, 30), Self.maxMinutes)
        screenCanSleep = UserDefaults.standard.bool(forKey: "awakeScreenCanSleep")
    }

    /// Monitor protector: the Mac keeps working (for the chosen time) and the display goes dark now.
    /// Saves power and spares the panel while agents, downloads and cloud tasks run.
    func protectScreen() {
        screenCanSleep = true
        if !isOn { start() }
        // Wait for the click to settle, or the mouse event wakes the display right back up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            _ = Shell.run("pmset", ["displaysleepnow"], timeout: 10)
        }
    }

    /// Menu bar and section symbol.
    var symbol: String {
        guard isOn else { return "cup.and.saucer" }
        return screenCanSleep ? "moon.zzz.fill" : "cup.and.saucer.fill"
    }

    func setOn(_ on: Bool) {
        on ? start() : stop()
    }

    /// Slider: snaps to 30min, 1h, 2h … 24h. While on, the new length counts from now.
    func choose(_ value: Int) {
        let snapped = Self.steps.min { abs($0 - value) < abs($1 - value) } ?? 60
        guard snapped != minutes else { return }
        minutes = snapped
        if isOn { startedAt = .now; schedule() }
    }

    /// On: 30 more minutes. Off: stay awake for the next 30 minutes.
    func addHalfHour() {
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
        minutes = 30
        if isOn { startedAt = .now; schedule() }
    }

    // MARK: - Power management

    private func start() {
        startedAt = .now
        isOn = true
        applyAssertions()
        schedule()
    }

    /// Display mode holds the display awake (which keeps the system awake too); screen-off mode
    /// holds only the system, so the display, screen saver and lock follow the user's settings.
    private func applyAssertions() {
        if screenCanSleep {
            release(&displayAssertion)
            release(&activityAssertion)
            create(kIOPMAssertionTypePreventUserIdleSystemSleep, "Folga: Mac acordado com a tela apagada", &systemAssertion)
        } else {
            release(&systemAssertion)
            create(kIOPMAssertionTypePreventUserIdleDisplaySleep, "Folga: manter a tela acordada", &displayAssertion)
        }
    }

    private func create(_ type: String, _ name: String, _ id: inout IOPMAssertionID) {
        guard id == 0 else { return }
        IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &id)
    }

    private func release(_ id: inout IOPMAssertionID) {
        if id != 0 { IOPMAssertionRelease(id); id = 0 }
    }

    private func stop() {
        release(&displayAssertion)
        release(&systemAssertion)
        release(&activityAssertion)
        ticker?.invalidate(); ticker = nil
        endTimer?.invalidate(); endTimer = nil
        clock?.invalidate(); clock = nil
        compactRemaining = ""
        isOn = false
        endsAt = nil
    }

    private func schedule() {
        endsAt = startedAt.addingTimeInterval(Double(minutes) * 60)
        ticker?.invalidate()
        if !screenCanSleep { pokeActivity() }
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
        if !screenCanSleep { pokeActivity() }
    }

    private func pokeActivity() {
        IOPMAssertionDeclareUserActivity("Folga: manter acordado (atividade)" as CFString,
                                         kIOPMUserActiveLocal, &activityAssertion)
    }
}
