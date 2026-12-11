import AppKit
import IOKit.pwr_mgt

/// Monitor protector: every screen goes black and the built-in display drops to minimum
/// brightness, while "Manter acordado" keeps the display from really sleeping. Nothing sleeps,
/// so the session never locks: moving the mouse or pressing a key brings everything back as it was,
/// as if the brightness had only been turned all the way down.
///
/// Only a real mouse, trackpad or keyboard ends it. Not events posted by apps or agents, not a
/// display being added or removed, not "Manter acordado" running out, not another app taking focus.
@MainActor
final class ScreenProtector: ObservableObject {
    @Published private(set) var isOn = false
    /// Started by the idle watcher rather than the button.
    private(set) var isAuto = false

    /// Automatic mode: darkens by itself after `autoSeconds` without mouse or keyboard.
    @Published var autoDim: Bool {
        didSet { UserDefaults.standard.set(autoDim, forKey: "autoDim"); watch() }
    }
    @Published var autoSeconds: Int {
        didSet { UserDefaults.standard.set(autoSeconds, forKey: "autoDimSeconds") }
    }
    static let autoChoices = [15, 30, 60, 120, 300, 600, 900, 1800]
    /// Time left before it darkens by itself ("4m", "12s"), for the menu bar. Empty when off or
    /// when another app holds the display.
    @Published private(set) var dimIn = ""

    /// "15s", "2m": short enough for a row of chips and the menu bar's style.
    static func short(_ seconds: Int) -> String { seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m" }
    /// "30 s", "5 min": for sentences.
    static func long(_ seconds: Int) -> String { seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min" }

    private var watcher: Timer?
    private var displayAssertion: IOPMAssertionID = 0
    private var activityAssertion: IOPMAssertionID = 0
    private var poker: Timer?
    private var windows: [NSWindow] = []
    private var monitors: [Any] = []
    private var armedAt = Date.distantFuture
    private var cursorHidden = false
    private var guardTimer: Timer?
    /// Last reading of the key idle counter, for when another app has the keyboard.
    private var lastKeyIdle: Double = 0

    /// Brightness to restore, saved on disk too, so a crash never leaves the screen dark.
    private static let savedKey = "protectorBrightness"

    init() {
        // Earlier versions saved minutes.
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "autoDimSeconds") != nil
            ? defaults.integer(forKey: "autoDimSeconds") : defaults.integer(forKey: "autoDimMinutes") * 60
        autoSeconds = Self.autoChoices.min { abs($0 - saved) < abs($1 - saved) } ?? 60
        if saved == 0 { autoSeconds = 60 }
        autoDim = UserDefaults.standard.bool(forKey: "autoDim")
        Self.restoreLeftover()
        watch()
    }

    // MARK: - Idle watcher

    private func watch() {
        watcher?.invalidate(); watcher = nil
        guard autoDim else { if !dimIn.isEmpty { dimIn = "" }; return }
        check()
        watcher = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func check() {
        guard autoDim, !isOn else { return }
        let left = Double(autoSeconds) - Self.idleSeconds
        let label = left > 0 ? Self.countdown(left) : ""
        if label != dimIn { dimIn = label }   // publish only changes: the menu bar redraws on each
        guard left <= 0, !Self.othersHoldDisplay() else { return }
        start(auto: true)
    }

    /// Whole seconds under a minute, then whole minutes, rounded up ("1m" until the last 60 s).
    static func countdown(_ seconds: Double) -> String {
        seconds < 60 ? "\(Int(seconds.rounded(.up)))s" : "\(Int((seconds / 60).rounded(.up)))m"
    }

    /// Seconds since the last mouse, trackpad or keyboard event. Needs no permission, and
    /// "Manter acordado" declaring activity does not reset it.
    static var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Another app keeps the display on (video, presentation, video call): leave its screen alone.
    static func othersHoldDisplay() -> Bool {
        var dict: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&dict) == kIOReturnSuccess,
              let byPid = dict?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let me = getpid()
        return byPid.contains { pid, list in
            pid.int32Value != me && list.contains {
                let type = $0[kIOPMAssertionTypeKey] as? String
                return type == kIOPMAssertionTypePreventUserIdleDisplaySleep || type == kIOPMAssertionTypeNoDisplaySleep
            }
        }
    }

    // MARK: - Darkening

    func start(auto: Bool = false) {
        guard !isOn else { return }
        isOn = true
        isAuto = auto
        holdDisplay()
        dimBuiltIn()
        cover(fadeIn: true)
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKey()
        NSCursor.hide(); cursorHidden = true
        // The click that started it, and the hand leaving the mouse, must not end it.
        armedAt = .now.addingTimeInterval(1.2)
        lastKeyIdle = Self.keyIdle
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                            .scrollWheel, .keyDown, .flagsChanged, .systemDefined]
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            guard Self.fromDevice(event) else { return event }   // let posted events through
            MainActor.assumeIsolated { self?.wake() }
            return nil
        }) { monitors.append(m) }
        // Mouse and trackpad while another app is in front (its keys come through `keyIdle`).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { if Self.fromDevice(event) { self?.wake() } }
        }) { monitors.append(m) }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        guardTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepDark() }
        }
    }

    /// One black window per screen, matching the screens there are now.
    private func cover(fadeIn: Bool) {
        let old = windows
        windows = NSScreen.screens.map { screen in
            let w = Cover(screen: screen)
            w.alphaValue = fadeIn ? 0 : 1
            w.orderFrontRegardless()
            return w
        }
        old.forEach { $0.orderOut(nil) }
        if fadeIn {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.6
                windows.forEach { $0.animator().alphaValue = 1 }
            }
        }
    }

    /// While dark: a key typed into another app ends it; anything that brightened the built-in
    /// display (automatic brightness) is undone.
    private func keepDark() {
        guard isOn else { return }
        // The counter only goes down when a key is pressed. While Folga has the keyboard the event
        // monitor sees keys (and ignores posted ones), so this is only for keys going elsewhere.
        let keys = Self.keyIdle
        defer { lastKeyIdle = keys }
        if !NSApp.isActive && Date.now >= armedAt && keys + 0.05 < lastKeyIdle { wake(); return }
        if let id = Self.builtIn, let now = Self.brightness(), now > 0.001, let setB = Self.setB { _ = setB(id, 0) }
    }

    /// Seconds since the last key press anywhere. Needs no permission.
    private static var keyIdle: Double {
        min(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown),
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .flagsChanged))
    }

    /// A real device: not an event an app or agent posted, nor one AppKit made up, and for the
    /// pointer, an actual move.
    nonisolated static func fromDevice(_ event: NSEvent) -> Bool {
        guard let cg = event.cgEvent else { return false }
        let pid = cg.getIntegerValueField(.eventSourceUnixProcessID)
        // Posted by a process of this user (an app, a script, an agent). Real devices come from the
        // system (kernel, WindowServer), which runs as other users.
        if pid > 0, ownerUID(Int32(pid)) == getuid() { return false }
        switch event.type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return event.deltaX != 0 || event.deltaY != 0
        default:
            return true
        }
    }

    /// Who runs a process; readable for system processes too. nil if it is gone.
    nonisolated private static func ownerUID(_ pid: Int32) -> uid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ucred.cr_uid
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        isAuto = false
        releaseDisplay()
        guardTimer?.invalidate(); guardTimer = nil
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        if cursorHidden { NSCursor.unhide(); cursorHidden = false }
        Self.restoreLeftover()
        let gone = windows; windows = []
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            gone.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { gone.forEach { $0.orderOut(nil) } })
    }

    private func wake() {
        guard isOn, Date.now >= armedAt else { return }
        stop()
    }

    /// A display came, went or changed: cover the new set and keep going.
    @objc private func screensChanged() {
        guard isOn else { return }
        cover(fadeIn: false)
        dimBuiltIn()
    }

    /// While dark, the display must not really sleep: that would start the screen saver and lock.
    private func holdDisplay() {
        if displayAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Folga: protetor de monitor" as CFString, &displayAssertion)
        }
        poke()
        poker = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poke() }
        }
    }

    private func poke() {
        IOPMAssertionDeclareUserActivity("Folga: protetor de monitor (atividade)" as CFString,
                                         kIOPMUserActiveLocal, &activityAssertion)
    }

    private func releaseDisplay() {
        poker?.invalidate(); poker = nil
        if displayAssertion != 0 { IOPMAssertionRelease(displayAssertion); displayAssertion = 0 }
        if activityAssertion != 0 { IOPMAssertionRelease(activityAssertion); activityAssertion = 0 }
    }

    // MARK: - Built-in display brightness (DisplayServices, the API behind the brightness keys)

    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getB: Get? = lib.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
    private static let setB: Set? = lib.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Set.self) }

    static var builtIn: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func brightness() -> Float? {
        guard let id = builtIn, let getB else { return nil }
        var v: Float = 0
        return getB(id, &v) == 0 ? v : nil
    }

    private func dimBuiltIn() {
        guard let id = Self.builtIn, let now = Self.brightness(), let setB = Self.setB else { return }
        // Keep the first saved value: dimming again (a display change) must not save the dark one.
        if UserDefaults.standard.object(forKey: Self.savedKey) == nil {
            UserDefaults.standard.set(Double(now), forKey: Self.savedKey)
        }
        _ = setB(id, 0)
    }

    /// Puts back the brightness saved before dimming, if any.
    static func restoreLeftover() {
        guard let saved = UserDefaults.standard.object(forKey: savedKey) as? Double else { return }
        UserDefaults.standard.removeObject(forKey: savedKey)
        if let id = builtIn, let setB { _ = setB(id, Float(saved)) }
    }
}

/// A black window over one whole screen, above everything (menu bar and Dock included).
private final class Cover: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { true }
}
