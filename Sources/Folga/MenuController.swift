import AppKit
import Combine
import SwiftUI

/// The menu bar item and its window. Replaces SwiftUI's MenuBarExtra, which resized its window
/// around the bottom edge: collapsing "Desenvolvimento" left a gap under the menu bar.
/// Here the window's top is always pinned right under the status item.
@MainActor
final class MenuController: NSObject, NSApplicationDelegate {
    let store = Store()
    let awake = KeepAwake()
    let updater = Updater()

    private var item: NSStatusItem!
    private var panel: FolgaPanel!
    private var hosting: SizingHostingView<AnyView>!
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var bag = Set<AnyCancellable>()

    static let width: CGFloat = panelWidth

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading

        let root = RootView().environmentObject(store).environmentObject(awake).environmentObject(updater)
        hosting = SizingHostingView(rootView: AnyView(root))
        hosting.onResize = { [weak self] in self?.fitToContent() }
        panel = FolgaPanel(content: hosting)

        Publishers.CombineLatest4(store.$disk, awake.$isOn, awake.$compactRemaining, awake.$indefinite)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, _ in self?.updateButton() }
            .store(in: &bag)
        awake.protector.$autoDim.combineLatest(awake.protector.$dimIn)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &bag)
        updateButton()
    }

    // MARK: - Status item

    private func updateButton() {
        guard let button = item?.button else { return }
        // Moon + time to darken + free space: "Protetor ativo". Cup + countdown: awake for a while.
        // Drive + free space: idle.
        let free = store.disk.map { bytesShort($0.available) } ?? ""
        let symbol = awake.protectorActive ? "moon.fill" : awake.isOn ? "cup.and.saucer.fill" : "internaldrive"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Folga")
        image?.isTemplate = true
        button.image = image
        let text = awake.protectorActive ? [awake.protector.dimIn, free].filter { !$0.isEmpty }.joined(separator: " · ")
            : awake.indefinite ? "∞" : awake.isOn ? awake.compactRemaining : free
        button.title = text.isEmpty ? "" : " " + text
        button.toolTip = awake.indefinite ? "Folga · Protetor ativo (clique direito para desligar)" : "Folga"
    }

    /// Left click opens the window; right click (or ⌃-click) opens the quick menu.
    @objc private func clicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { quickMenu() } else { toggle() }
    }

    private func quickMenu() {
        if isShown { close() }
        let menu = NSMenu()
        let active = NSMenuItem(title: "Protetor ativo · escurece após \(ScreenProtector.long(awake.protector.autoSeconds)) parado",
                                action: #selector(toggleProtector), keyEquivalent: "")
        active.state = awake.protectorActive ? .on : .off
        active.image = NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: nil)
        menu.addItem(active)
        menu.addItem(NSMenuItem(title: "Escurecer agora", action: #selector(darkenNow), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Abrir o Folga", action: #selector(toggle), keyEquivalent: ""))
        menu.items.forEach { $0.target = self }
        // Attach just for this click, so the menu opens where status menus do; left click stays ours.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func toggleProtector() { awake.setProtectorActive(!awake.protectorActive) }

    @objc private func darkenNow() { awake.protectScreen() }

    // MARK: - Window

    var isShown: Bool { panel?.isVisible == true }

    @objc func toggle() { isShown ? close() : show() }

    func show() {
        store.refreshIfStale()
        fitToContent()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Esc closes from the main screen; elsewhere it means "back" (handled by the view).
            guard let self, event.keyCode == 53, case .overview = self.store.phase else { return event }
            self.close()
            return nil
        }
    }

    func close() {
        panel.orderOut(nil)
        item.button?.highlight(false)
        [clickMonitor, keyMonitor].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        clickMonitor = nil
        keyMonitor = nil
        if case .done = store.phase { store.phase = .overview }
    }

    /// Size to the SwiftUI content, top edge glued under the status item.
    func fitToContent() {
        guard let panel, let buttonWindow = item.button?.window, let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let height = ceil(hosting.fittingSize.height)
        let anchor = buttonWindow.frame
        let top = anchor.minY - 4
        var x = anchor.midX - Self.width / 2
        x = min(max(x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - Self.width - 8)
        let frame = NSRect(x: x, y: top - height, width: Self.width, height: height)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
    }

    /// Distance between the menu bar and the window's top, for the --panel-probe check.
    var gapUnderMenuBar: CGFloat? {
        guard let anchor = item.button?.window?.frame, isShown else { return nil }
        return anchor.minY - panel.frame.maxY
    }
}

/// Borderless, rounded, translucent window like the system's menu bar windows.
final class FolgaPanel: NSPanel {
    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: MenuController.width, height: 400),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        isMovable = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        content.translatesAutoresizingMaskIntoConstraints = false
        if #available(macOS 26, *) {
            // Liquid Glass, like the system's own menu bar extras.
            let glass = NSGlassEffectView()
            glass.cornerRadius = 22
            let holder = NSView()
            holder.addSubview(content)
            Self.pin(content, to: holder)
            glass.contentView = holder
            contentView = glass
        } else {
            let glass = NSVisualEffectView()
            glass.material = .popover
            glass.state = .active
            glass.blendingMode = .behindWindow
            glass.maskImage = Self.roundedMask(radius: 12)
            glass.addSubview(content)
            Self.pin(content, to: glass)
            contentView = glass
        }
    }

    private static func pin(_ view: NSView, to parent: NSView) {
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            view.topAnchor.constraint(equalTo: parent.topAnchor),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    override var canBecomeKey: Bool { true }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Tells the controller whenever the SwiftUI content wants a different size.
final class SizingHostingView<Content: View>: NSHostingView<Content> {
    var onResize: (() -> Void)?

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in self?.onResize?() }
    }
}
