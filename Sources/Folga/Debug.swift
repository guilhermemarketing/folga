import SwiftUI
import ServiceManagement

/// Developer entry points: `--report` prints what the app sees,
/// `--snapshot <dir>` renders every screen to PNG.
@MainActor
enum Debug {
    static func handle(_ args: [String]) -> Bool {
        if args.contains("--report") { report(); return true }
        if args.contains("--clean-test") { cleanTest(); return true }
        if args.contains("--purge-test") { purgeTest(); return true }
        if args.contains("--awake-test") {
            let awake = KeepAwake()
            awake.addHalfHour()
            print("on \(awake.isOn) até \(awake.endsAt!) barra: \(awake.compactRemaining)")
            print([0, 45, 60, 61, 1799, 1800, 3540, 3600, 3601, 5400, 86400].map(KeepAwake.compact))
            RunLoop.main.run(until: .now.addingTimeInterval(6))
            awake.setOn(false)
            print("off \(awake.isOn)")
            // Duration chips and "Protetor ativo" (30 min of idleness, so nothing darkens).
            let state = { (label: String) in
                print("\(label): on \(awake.isOn) · sem limite \(awake.indefinite) · \(awake.minutes) min · fim \(awake.endsAt.map { "\($0)" } ?? "—") · protetor \(awake.protectorActive)")
            }
            let saved = awake.protector.autoSeconds
            awake.protector.autoSeconds = 1800
            awake.run(minutes: 120); state("chip 2 h")
            awake.run(minutes: nil); state("chip ∞")
            awake.setProtectorActive(true); state("protetor liga (já ∞)")
            awake.setProtectorActive(false); state("protetor desliga (∞ fica)")
            awake.setOn(false); state("desliga")
            awake.setProtectorActive(true); state("protetor liga (desligado)")
            awake.run(minutes: 60); state("chip 1 h com protetor")
            awake.setOn(false); state("desliga")
            awake.protector.autoSeconds = saved
            return true
        }
        if args.contains("--active-test") {   // 30 min of idleness, so the test never darkens the screen
            let awake = KeepAwake()
            let minutes = awake.protector.autoSeconds
            awake.protector.autoSeconds = 1800
            awake.setProtectorActive(true)
            print("ativo: on \(awake.isOn) · sem limite \(awake.indefinite) · fim \(awake.endsAt.map { "\($0)" } ?? "nenhum") · barra '\(awake.compactRemaining)'")
            RunLoop.main.run(until: .now.addingTimeInterval(4))
            print("barra de menus: lua · escurece em '\(awake.protector.dimIn)' · contagem 1800/75/59/0.4 s: \([1800, 75, 59, 0.4].map(ScreenProtector.countdown))")
            awake.setProtectorActive(false)
            print("depois de desligar: '\(awake.protector.dimIn)'")
            print("desligado: on \(awake.isOn) · sem limite \(awake.indefinite) · protetor ativo \(awake.protectorActive)")
            awake.protector.autoSeconds = minutes
            return true
        }
        if args.contains("--device-filter-test") {   // never darkens: only checks which events count
            let ps = Shell.run("ps", ["-axo", "pid=,comm="])?.output ?? ""
            let ws = ps.split(separator: "\n").first { $0.hasSuffix("/WindowServer") }
                .flatMap { Int64($0.split(separator: " ").first ?? "") } ?? -1
            func event(_ type: CGEventType, pid: Int64, dx: Int64 = 0) -> NSEvent {
                let e = type == .keyDown ? CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
                    : CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .left)!
                e.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
                e.setIntegerValueField(.mouseEventDeltaX, value: dx)
                return NSEvent(cgEvent: e)!
            }
            let me = Int64(getpid())
            let cases: [(String, NSEvent, Bool)] = [
                ("mouse real (pid 0) com movimento", event(.mouseMoved, pid: 0, dx: 3), true),
                ("mouse real sem movimento", event(.mouseMoved, pid: 0), false),
                ("mouse do WindowServer (pid \(ws))", event(.mouseMoved, pid: ws, dx: 2), true),
                ("mouse postado por um app (pid \(me))", event(.mouseMoved, pid: me, dx: 5), false),
                ("clique real", event(.leftMouseDown, pid: 0), true),
                ("clique postado por um app", event(.leftMouseDown, pid: me), false),
                ("tecla real", event(.keyDown, pid: 0), true),
                ("tecla postada por um app", event(.keyDown, pid: me), false),
            ]
            var ok = true
            for (name, e, want) in cases {
                let got = ScreenProtector.fromDevice(e)
                ok = ok && got == want
                print("\(got == want ? "ok " : "ERRO") \(name): \(got ? "acorda" : "ignora")")
            }
            print(ok ? "tudo certo" : "FALHOU")
            return true
        }
        if args.contains("--protector-probe") {   // reads only; never changes the brightness
            print("tela embutida: \(ScreenProtector.builtIn.map(String.init) ?? "nenhuma") · brilho: \(ScreenProtector.brightness().map { String(format: "%.2f", $0) } ?? "ilegível") · telas: \(NSScreen.screens.count) · parado há \(String(format: "%.0f", ScreenProtector.idleSeconds))s · outro app segura a tela: \(ScreenProtector.othersHoldDisplay())")
            return true
        }
        if args.contains("--login-status") { print(SMAppService.mainApp.status.rawValue); return true }
        if args.contains("--enable-login") {
            do { try SMAppService.mainApp.register(); print("ok \(SMAppService.mainApp.status.rawValue)") }
            catch { print("erro: \(error)") }
            return true
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            snapshot(to: URL(fileURLWithPath: args[i + 1])); return true
        }
        return false
    }

    private static func wait<T>(_ work: @escaping () async -> T) -> T {
        var out: T?
        Task { out = await work() }
        while out == nil { RunLoop.main.run(until: .now.addingTimeInterval(0.05)) }
        return out!
    }

    static func report() {
        if let d = DiskInfo.current() {
            print("Disco: disponível \(bytes(d.available)) · livre de fato \(bytes(d.free)) · purgável \(bytes(d.purgeable))")
        }
        let reports = wait { await Scanner.scan() }
        for r in reports {
            print("\(r.name): total \(bytes(r.total)) · app \(bytes(r.appSize)) · cache \(bytes(r.cacheSize)) (\(r.caches.count) itens) · conversas \(bytes(r.chatSize)) (\(r.chats.count)) · paradas 30d \(bytes(r.oldChats(days: 30).reduce(0) { $0 + $1.size })) (\(r.oldChats(days: 30).count))")
        }
    }

    /// Cleans everything the catalog allows, but only inside a fake FOLGA_HOME.
    static func cleanTest() {
        guard Scanner.isSandboxedHome else { print("FOLGA_HOME obrigatório"); return }
        let reports = wait { await Scanner.scan() }
        let r = Cleaner.clean(caches: reports.flatMap(\.caches), chats: reports.flatMap { $0.oldChats(days: 30) })
        print("deleted \(r.deleted) trashed \(r.trashed) failures \(r.failures)")
    }

    /// Exercises the purge pressure loop, only inside a fake FOLGA_HOME (ideally on another disk).
    /// FOLGA_PURGE_LIMIT_GB caps the reservation (default 3; 0 = down to the floor).
    /// FOLGA_PURGE_FORCE=1 presses even when nothing is purgeable, to test a nearly full disk.
    static func purgeTest() {
        guard Scanner.isSandboxedHome else { print("FOLGA_HOME obrigatório"); return }
        let env = ProcessInfo.processInfo.environment
        let gb = Double(env["FOLGA_PURGE_LIMIT_GB"] ?? "3") ?? 3
        let limit: Int64? = gb > 0 ? Int64(gb * 1e9) : nil
        try? FileManager.default.createDirectory(at: Purger.folder, withIntermediateDirectories: true)
        let before = DiskInfo.current(at: Purger.folder)!
        print("antes: livre \(bytes(before.free)) · purgável \(bytes(before.purgeable))")
        final class Low: @unchecked Sendable { var free = Int64.max }
        let low = Low()
        let r = Purger.run(limit: limit, force: env["FOLGA_PURGE_FORCE"] == "1", maxSeconds: 90) { p in
            low.free = min(low.free, p.free)
        }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: Purger.folder.path)) ?? []
        print("menor livre durante: \(bytes(low.free)) (reservado ≈ \(bytes(before.free - low.free)))")
        print(String(format: "depois: livre %@ · %.1fs · sobras: %@ · cancelado %@ · falhou %@",
                     bytes(r.freeAfter), r.seconds, left.isEmpty ? "nenhuma" : left.joined(separator: ","),
                     String(r.cancelled), String(r.failed)))
    }

    /// Runs inside the real app: opens the menu bar window, expands and collapses
    /// "Desenvolvimento", closes and reopens, and prints the gap under the menu bar each time.
    static func schedulePanelProbe(_ c: MenuController) {
        setvbuf(stdout, nil, _IOLBF, 0)
        func report(_ label: String) {
            print(String(format: "%@: vão sob a barra %.0f · altura %.0f", label, c.gapUnderMenuBar ?? -1, c.isShown ? NSApp.windows.first { $0 is FolgaPanel }!.frame.height : -1))
        }
        let steps: [(Double, () -> Void)] = [
            (5, { c.store.devExpanded = false; c.show() }),
            (1.5, { report("aberto, recolhido") }),
            (0.1, { c.store.devExpanded = true }),
            (1.5, { report("expandido") }),
            (0.1, { c.store.devExpanded = false }),
            (1.5, { report("recolhido de novo") }),
            (0.1, { c.close() }),
            (0.8, { c.show() }),
            (1.5, { report("fechado e reaberto") }),
            (0.1, { c.close(); exit(0) }),
        ]
        var delay = 0.0
        for (wait, step) in steps {
            delay += wait
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { step() } }
        }
    }

    @MainActor
    static func snapshot(to dir: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        glassEnabled = false
        let store = Store()
        let awake = KeepAwake()
        let updater = Updater()
        wait { await store.refresh() }
        while store.scanning || store.reports.isEmpty { RunLoop.main.run(until: .now.addingTimeInterval(0.1)) }
        let phases: [(String, Store.Phase)] = [
            ("overview", .overview), ("confirm", .confirm), ("cleaning", .cleaning),
            ("done", .done(Cleaner.Result(deleted: 2_400_000_000, trashed: 512_000_000, failures: 0))),
            ("purge-confirm", .purgeConfirm), ("purging", .purging),
            ("purge-done", .purgeDone(Purger.Result(freeBefore: 66_000_000_000, freeAfter: 104_000_000_000,
                                                    purgeableLeft: 6_500_000_000))),
        ]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            appearance == .aqua ? awake.setOn(false) : awake.addHalfHour()
            // light: nothing picked; dark: ChatGPT + Antigravity picked
            store.devExpanded = appearance == .darkAqua
            let darkPicks: Set<String> = ["chatgpt", "antigravity", "uv", "browsers"]
            for r in store.reports where store.isSelected(r) != (appearance == .darkAqua && darkPicks.contains(r.id)) {
                store.toggle(r)
            }
            // Dark: "Protetor ativo" on (30 min, so nothing darkens while rendering).
            let (savedAuto, savedSeconds) = (awake.protector.autoDim, awake.protector.autoSeconds)
            if appearance == .darkAqua { awake.protector.autoSeconds = 1800; awake.setProtectorActive(true) }
            defer {
                if appearance == .darkAqua {
                    awake.setProtectorActive(savedAuto); awake.protector.autoSeconds = savedSeconds
                }
            }
            for (name, phase) in phases + [("awake", .overview)] {
                store.phase = phase
                store.tab = name == "awake" ? .awake : .space
                let view = NSHostingView(rootView: RootView().environmentObject(store).environmentObject(awake).environmentObject(updater)
                    .environment(\.controlActiveState, .key)
                    .background(Color(nsColor: .windowBackgroundColor)))
                view.appearance = NSAppearance(named: appearance)
                view.frame.size = view.fittingSize
                let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = view
                RunLoop.main.run(until: .now.addingTimeInterval(0.6))
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                let suffix = appearance == .aqua ? "light" : "dark"
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: dir.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        print("ok")
    }
}
