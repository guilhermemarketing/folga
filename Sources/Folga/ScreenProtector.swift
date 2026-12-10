import AppKit

/// Monitor protector: every screen goes black and the built-in display drops to minimum
/// brightness, while "Manter acordado" keeps the display from really sleeping. Nothing sleeps,
/// so the session never locks: moving the mouse or pressing a key brings everything back as it was,
/// as if the brightness had only been turned all the way down.
@MainActor
final class ScreenProtector: ObservableObject {
    @Published private(set) var isOn = false
    private var windows: [NSWindow] = []
    private var monitors: [Any] = []
    private var armedAt = Date.distantFuture
    private var cursorHidden = false

    /// Brightness to restore, saved on disk too, so a crash never leaves the screen dark.
    private static let savedKey = "protectorBrightness"

    init() { Self.restoreLeftover() }

    func start() {
        guard !isOn else { return }
        isOn = true
        dimBuiltIn()
        for screen in NSScreen.screens {
            let w = Cover(screen: screen)
            w.alphaValue = 0
            w.orderFrontRegardless()
            windows.append(w)
        }
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKey()
        NSCursor.hide(); cursorHidden = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.6
            windows.forEach { $0.animator().alphaValue = 1 }
        }
        // The click that started it, and the hand leaving the mouse, must not end it.
        armedAt = .now.addingTimeInterval(1.2)
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                            .leftMouseDragged, .scrollWheel, .keyDown, .flagsChanged]
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.wake() }
            return nil
        }) { monitors.append(m) }
        // Mouse moves while another app is in front (keys there would need Accessibility access).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.wake() }
        }) { monitors.append(m) }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func stop() {
        guard isOn else { return }
        isOn = false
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

    @objc private func screensChanged() { stop() }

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
        UserDefaults.standard.set(Double(now), forKey: Self.savedKey)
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
