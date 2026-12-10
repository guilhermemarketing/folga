import SwiftUI

// MARK: - Helpers

/// Local view state. (`@State` is a macro the Command Line Tools can't expand.)
final class Flag: ObservableObject { @Published var on = false }

private let byteFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    return f
}()

func bytes(_ n: Int64) -> String { byteFormatter.string(fromByteCount: n) }

/// Whole numbers for big values ("260 GB"), for the hero and the menu bar.
func bytesShort(_ n: Int64) -> String {
    let gb = Double(n) / 1e9
    guard gb >= 10 else { return bytes(n) }
    if gb >= 1000 { return (gb / 1000).formatted(.number.precision(.fractionLength(gb >= 10_000 ? 0 : 1))) + " TB" }
    return gb.formatted(.number.precision(.fractionLength(gb >= 100 ? 0 : 1))) + " GB"
}

extension AppReport {
    var tint: Color {
        switch id {
        case "chatgpt": Color(red: 0.06, green: 0.64, blue: 0.50)
        case "claude": Color(red: 0.85, green: 0.47, blue: 0.34)
        case "antigravity": Color(red: 0.26, green: 0.52, blue: 0.96)
        case "muse": Color(red: 0.00, green: 0.47, blue: 0.95)
        case "deepseek": Color(red: 0.30, green: 0.40, blue: 0.98)
        case "pnpm": Color(red: 0.96, green: 0.57, blue: 0.13)
        case "npm": Color(red: 0.80, green: 0.22, blue: 0.22)
        case "node": Color(red: 0.37, green: 0.63, blue: 0.31)
        case "uv": Color(red: 0.60, green: 0.36, blue: 0.86)
        case "bun": Color(red: 0.72, green: 0.56, blue: 0.40)
        case "docker": Color(red: 0.11, green: 0.39, blue: 0.93)
        case "huggingface": Color(red: 0.95, green: 0.65, blue: 0.10)
        case "browsers": Color(red: 0.18, green: 0.68, blue: 0.40)
        case "whisper": Color(red: 0.37, green: 0.36, blue: 0.90)
        case "rembg": Color(red: 0.90, green: 0.33, blue: 0.55)
        case "yarn": Color(red: 0.17, green: 0.53, blue: 0.75)
        case "deno": Color(red: 0.20, green: 0.70, blue: 0.60)
        case "homebrew": Color(red: 0.98, green: 0.69, blue: 0.25)
        case "xcode": Color(red: 0.08, green: 0.50, blue: 0.96)
        case "go": Color(red: 0.0, green: 0.68, blue: 0.84)
        case "rust": Color(red: 0.80, green: 0.36, blue: 0.20)
        case "gradle": Color(red: 0.01, green: 0.19, blue: 0.21)
        case "vscode": Color(red: 0.0, green: 0.48, blue: 0.80)
        case "cursor": Color(red: 0.55, green: 0.45, blue: 0.90)
        default: .gray
        }
    }

    var icon: NSImage {
        if let url = appURL { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    /// What gets cleaned, for the row's tooltip.
    var cleanHelp: String {
        let what: String = switch id {
        case "chatgpt", "claude", "antigravity", "muse", "deepseek":
            "Cache temporário (apagado) e conversas paradas (vão para o Lixo)."
        case "pnpm": "Cache de metadados e stores de versões antigas; depois roda pnpm store prune."
        case "npm": "Cache de pacotes e logs; pacotes do npx parados há 7+ dias."
        case "node": "Headers do node-gyp, cache do Corepack/nvm e engines do Prisma."
        case "uv": "Cache do uv e do pip. Ambientes e Pythons instalados ficam."
        case "bun": "Cache de pacotes do Bun."
        case "docker": "Imagens sem uso, contêineres parados e cache de build. Volumes nunca são apagados."
        case "huggingface": "Modelos e datasets baixados (exceto Whisper). São baixados de novo quando usados."
        case "browsers": "Versões antigas dos navegadores do Playwright e Puppeteer; a mais nova de cada fica."
        case "whisper": "Modelos Whisper (Hugging Face e openai-whisper)."
        case "rembg": "Modelos de remoção de fundo (rembg, u2net). São baixados de novo quando usados."
        case "yarn": "Cache de pacotes do Yarn (clássico e Berry)."
        case "deno": "Módulos baixados pelo Deno."
        case "homebrew": "Downloads guardados pelo Homebrew. O que está instalado fica."
        case "xcode": "DerivedData, cache do Xcode e dos simuladores, Swift Package Manager e CocoaPods. Archives e simuladores ficam."
        case "go": "Módulos baixados e cache de build do Go. São baixados e compilados de novo quando usados."
        case "rust": "Crates baixados e checkouts git do Cargo. Toolchains ficam."
        case "gradle": "Cache de dependências e builds do Gradle."
        case "vscode", "cursor": "Cache do editor, instaladores de extensões e versões antigas de extensões. Configurações e a versão em uso ficam."
        default: ""
        }
        return "\(what)\n\nNo disco: \(bytes(total)) (app \(bytes(appSize)) · cache \(bytes(cacheSize)) · conversas \(bytes(chatSize)))"
    }
}

/// The app's own icon, or the tool's symbol on a tinted tile.
struct ReportIcon: View {
    let report: AppReport
    let size: CGFloat

    var body: some View {
        if report.appURL == nil, let symbol = report.symbol {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(report.tint.gradient)
                .frame(width: size, height: size)
                .overlay(Image(systemName: symbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(.white))
        } else {
            Image(nsImage: report.icon).resizable().frame(width: size, height: size)
        }
    }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Group {
            switch store.phase {
            case .overview: HomeView()
            case .confirm: ConfirmView()
            case .cleaning: CleaningView()
            case .done(let result): DoneView(result: result)
            case .purgeConfirm: PurgeConfirmView()
            case .purging: PurgingView()
            case .purgeDone(let result): PurgeDoneView(result: result)
            }
        }
        .frame(width: panelWidth)
        .animation(.smooth(duration: 0.3), value: phaseKey)
    }

    private var phaseKey: Int {
        switch store.phase {
        case .overview: 0
        case .confirm: 1
        case .cleaning: 2
        case .done: 3
        case .purgeConfirm: 4
        case .purging: 5
        case .purgeDone: 6
        }
    }
}

/// Two sides: free up space, and keep the Mac awake.
struct HomeView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            TabSwitcher().padding(.horizontal, 14).padding(.top, 12)
            ZStack(alignment: .top) {
                switch store.tab {
                case .space: SpaceView().transition(.blurReplace)
                case .awake: AwakeView().transition(.blurReplace)
                }
            }
            Footer().padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 10)
        }
        .animation(.smooth(duration: 0.28), value: store.tab)
        .background {
            // ⌘1 / ⌘2 switch sides.
            Button("") { store.tab = .space }.keyboardShortcut("1").hidden()
            Button("") { store.tab = .awake }.keyboardShortcut("2").hidden()
        }
    }
}

struct TabSwitcher: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var awake: KeepAwake
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            tab(.space, "Espaço", "internaldrive.fill", badge: nil, tint: .accentColor)
            tab(.awake, "Acordado", awake.protectorActive ? "moon.zzz.fill" : "cup.and.saucer.fill",
                badge: awakeBadge, tint: awake.protectorActive ? moonTint : .accentColor)
        }
        .padding(3)
        .glassControl(Capsule(), interactive: false)
    }

    private var awakeBadge: String? {
        guard awake.isOn else { return nil }
        return awake.indefinite ? "∞" : awake.compactRemaining
    }

    private func tab(_ t: Store.Tab, _ title: String, _ symbol: String, badge: String?, tint: Color) -> some View {
        let on = store.tab == t
        return Button { store.tab = t } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(on ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
                Text(title)
                if let badge {
                    Text(badge).foregroundStyle(.secondary).monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            .font(.callout.weight(on ? .semibold : .medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if on {
                    Capsule().fill(.primary.opacity(0.1))
                        .matchedGeometryEffect(id: "selected", in: space)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Space

struct SpaceView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SpaceHero().padding(.horizontal, 4)
            if store.reports.isEmpty {
                VStack(spacing: 0) { ForEach(0..<3, id: \.self) { _ in RowPlaceholder() } }
                    .padding(.vertical, 6).platter()
            } else if store.aiReports.isEmpty && store.devReports.isEmpty {
                AllClean()
            } else {
                if !store.aiReports.isEmpty {
                    CleanSection(title: "Inteligência artificial", reports: store.aiReports, large: true)
                }
                if !store.devReports.isEmpty {
                    CleanSection(title: "Desenvolvimento", reports: store.devReports, large: false,
                                 expanded: $store.devExpanded)
                }
                ActionBar()
            }
        }
        .padding(.horizontal, 14).padding(.top, 14)
    }
}

struct SpaceHero: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if let disk = store.disk {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bytesShort(disk.available))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("disponíveis de \(bytesShort(disk.total))")
                        .font(.callout).foregroundStyle(.secondary)
                        .help(disk.name)
                    Spacer(minLength: 0)
                }
                // Only apps big enough to show up on the bar; the rest count as "used".
                let visible = store.installedAI.filter { $0.total * 200 >= disk.total }
                StorageBar(disk: disk, reports: visible)
                // Legend and purgeable chip share a line; names give way first when it is tight.
                ViewThatFits(in: .horizontal) {
                    legendRow(visible, names: true, disk: disk)
                    legendRow(visible, names: false, disk: disk)
                }
                .font(.caption)
            }
        }
    }
}

extension SpaceHero {
    func legendRow(_ visible: [AppReport], names: Bool, disk: DiskInfo) -> some View {
        HStack(spacing: names ? 8 : 5) {
            ForEach(visible) { r in
                if names { Legend(color: r.tint, label: r.name).fixedSize() }
                else { Circle().fill(r.tint).frame(width: 6, height: 6).help(r.name) }
            }
            Spacer(minLength: 4)
            if disk.purgeable >= Purger.enough { PurgeableChip(disk: disk) }
        }
    }
}

struct StorageBar: View {
    let disk: DiskInfo
    let reports: [AppReport]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let scale = w / CGFloat(max(disk.total, 1))
            let aiWidths = reports.map { max(CGFloat($0.total) * scale, $0.total > 0 ? 4 : 0) }
            let usedWidth = max(CGFloat(disk.used) * scale, aiWidths.reduce(0, +))
            HStack(spacing: 2) {
                ForEach(Array(reports.enumerated()), id: \.offset) { i, r in
                    Capsule().fill(r.tint.gradient).frame(width: aiWidths[i])
                }
                Capsule().fill(Color.secondary.opacity(0.4))
                    .frame(width: max(usedWidth - aiWidths.reduce(0, +) - CGFloat(reports.count) * 2, 0))
                if disk.purgeable >= Purger.enough {
                    Capsule().fill(purgeableTint.opacity(0.55))
                        .frame(width: max(CGFloat(disk.purgeable) * scale, 4))
                }
                Capsule().fill(Color.primary.opacity(0.07))
            }
        }
        .frame(height: 10)
        .animation(.smooth, value: disk.available)
    }
}

let purgeableTint = Color.teal

/// Space macOS counts as available but still holds. Opens the purge flow.
struct PurgeableChip: View {
    @EnvironmentObject var store: Store
    let disk: DiskInfo

    var body: some View {
        Button {
            store.purgeRisksAccepted = false
            store.phase = .purgeConfirm
        } label: {
            HStack(spacing: 4) {
                Circle().fill(purgeableTint.opacity(0.8)).frame(width: 6, height: 6)
                Text("\(bytesShort(disk.purgeable)) purgáveis").monospacedDigit().lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassControl(Capsule())
        .fixedSize()
        .help("O macOS já conta esse espaço como disponível, mas ainda guarda: arquivos do iCloud neste Mac, instantâneos locais do Time Machine e caches do sistema. \(bytes(disk.free)) estão livres de fato. Clique para liberar agora.")
    }
}

struct Legend: View {
    let color: Color
    let label: String
    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// A group of things to clean, with what each one can free and a select-all mark.
struct CleanSection: View {
    @EnvironmentObject var store: Store
    let title: String
    let reports: [AppReport]
    let large: Bool
    var expanded: Binding<Bool>? = nil

    var body: some View {
        let open = expanded?.wrappedValue ?? true
        let free = reports.reduce(0) { $0 + store.reclaimable($1, ignoringSelection: true) }
        let picked = reports.filter(store.isSelected).count
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { withAnimation(.smooth(duration: 0.25)) { expanded?.wrappedValue.toggle() } } label: {
                    HStack(spacing: 5) {
                        Text(title).font(.subheadline.weight(.semibold))
                        if expanded != nil {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(open ? 90 : 0))
                        }
                        if !open && picked > 0 {
                            Text("\(picked) escolhido\(picked > 1 ? "s" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Text(bytes(free)).font(.subheadline).foregroundStyle(.secondary)
                            .monospacedDigit().contentTransition(.numericText())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(expanded != nil)
                .help("Soma do que dá para liberar aqui agora")

                Button { store.setSelected(reports, picked < reports.count) } label: {
                    CheckMark(state: picked == 0 ? .off : picked == reports.count ? .on : .some, tint: .accentColor)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(picked < reports.count ? "Escolher todos" : "Tirar todos")
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, open ? 4 : 10)

            if open {
                VStack(spacing: 1) {
                    ForEach(reports) { CleanRow(report: $0, large: large) }
                }
                .padding(.horizontal, 4).padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .platter()
    }
}

struct CleanRow: View {
    @EnvironmentObject var store: Store
    let report: AppReport
    let large: Bool
    @StateObject private var hover = Flag()

    var body: some View {
        let picked = store.isSelected(report)
        let free = store.reclaimable(report, ignoringSelection: true)
        let locked = store.lockedCache(report)
        Button { withAnimation(.snappy(duration: 0.2)) { store.toggle(report) } } label: {
            HStack(spacing: 10) {
                ReportIcon(report: report, size: large ? 30 : 22)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(report.name).font(large ? .body.weight(.medium) : .callout).lineLimit(1)
                        if store.isRunning(report) {
                            Circle().fill(.green).frame(width: 5, height: 5).help("Aberto agora")
                        }
                    }
                    if locked > 0 {
                        Text("+\(bytes(locked)) se fechar o app")
                            .font(.caption).foregroundStyle(.orange).lineLimit(1)
                    } else if large {
                        Text("\(bytesShort(report.total)) no disco")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let note = report.note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(free > 0 ? bytes(free) : "—")
                        .font(large ? .body.weight(.medium) : .callout)
                        .monospacedDigit()
                        .foregroundStyle(free > 0 ? .primary : .tertiary)
                        .contentTransition(.numericText())
                }
                CheckMark(state: picked ? .on : .off, tint: report.tint)
            }
            .padding(.horizontal, 8).padding(.vertical, large ? 7 : 5)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(picked ? report.tint.opacity(0.13) : hover.on ? Color.primary.opacity(0.05) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .help(report.cleanHelp)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

struct RowPlaceholder: View {
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8).fill(.quaternary).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(.quaternary).frame(width: 80, height: 9)
                Capsule().fill(.quaternary).frame(width: 120, height: 7)
            }
            Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }
}

/// Nothing to clean anywhere.
struct AllClean: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 26)).foregroundStyle(.tint)
            Text("Tudo limpo").font(.headline)
            Text("Nenhum cache ou conversa antiga para liberar agora.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 22)
        .platter()
    }
}

/// The one button that matters: what you picked, and how much it frees.
struct ActionBar: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let amount = store.reclaimable
        let none = store.selectedReports.isEmpty
        Button { store.phase = .confirm } label: {
            HStack(spacing: 6) {
                if !none { Image(systemName: "sparkles") }
                Text(none ? "Toque no que quer limpar" : amount > 0 ? "Limpar \(bytes(amount))" : "Revisar")
                    .contentTransition(.numericText())
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
        }
        .prominentButton()
        .controlSize(.large)
        .disabled(none || (amount == 0 && store.blockedCache == 0))
        .animation(.snappy(duration: 0.2), value: amount)
    }
}

struct Footer: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updater: Updater

    var body: some View {
        HStack(spacing: 10) {
            if store.scanning {
                ProgressView().controlSize(.mini)
                Text("Medindo…")
            } else if let last = store.lastScan {
                Text("Atualizado \(last, format: .relative(presentation: .named))")
            }
            Spacer()
            Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).disabled(store.scanning)
                .keyboardShortcut("r")
                .help("Medir de novo (⌘R)")
            Menu {
                Toggle("Abrir ao iniciar sessão", isOn: $store.opensAtLogin)
                Divider()
                Button("Procurar atualizações…") { updater.check() }
                    .disabled(!updater.canCheck)
                Text("Folga \(Updater.version)")
                Divider()
                Button("Sair do Folga") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - Confirm (one step: what, how, go)

struct ConfirmView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: store.reclaimable > 0 ? "Limpar \(bytes(store.reclaimable))" : "Nada para limpar") {
                store.phase = .overview
            }

            VStack(spacing: 8) {
                ForEach(store.selectedReports.filter { store.reclaimable($0) > 0 || store.lockedCache($0) > 0 }) { r in
                    HStack(spacing: 9) {
                        ReportIcon(report: r, size: 20)
                        Text(r.name).lineLimit(1)
                        Spacer()
                        Text(store.reclaimable(r) > 0 ? bytes(store.reclaimable(r)) : "—").monospacedDigit()
                            .foregroundStyle(store.reclaimable(r) > 0 ? .primary : .tertiary)
                            .contentTransition(.numericText())
                    }
                    .font(.callout)
                }
            }
            .padding(12).platter()

            VStack(spacing: 0) {
                OptionRow(isOn: $store.includeCache, symbol: "trash", title: "Cache temporário",
                          note: "apagado; os apps recriam",
                          size: store.cacheTotal - (store.quitRunning ? 0 : store.blockedCache))
                Divider().padding(.leading, 40)
                OptionRow(isOn: $store.includeChats, symbol: "bubble.left.and.text.bubble.right",
                          title: "Conversas paradas há", note: "vão para o Lixo",
                          size: store.oldChatTotal) {
                    Picker("Paradas há", selection: $store.chatDays) {
                        Text("7 dias").tag(7)
                        Text("30 dias").tag(30)
                        Text("90 dias").tag(90)
                    }
                    .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                }
            }
            .platter()

            if store.includeCache && !store.blockingApps.isEmpty {
                RunningNotice()
            }

            HStack(spacing: 10) {
                Button { store.phase = .overview } label: { Text("Cancelar").frame(maxWidth: .infinity) }
                    .glassButton()
                // No keyboard shortcut on purpose: Enter never cleans.
                Button(role: .destructive) { Task { await store.clean() } } label: {
                    Text("Limpar agora").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .prominentButton().tint(.red)
                .disabled(store.reclaimable == 0)
            }
            .controlSize(.large)
        }
        .padding(16)
    }
}

struct OptionRow<Extra: View>: View {
    @Binding var isOn: Bool
    let symbol: String
    let title: String
    let note: String
    let size: Int64
    let extra: Extra

    init(isOn: Binding<Bool>, symbol: String, title: String, note: String, size: Int64,
         @ViewBuilder extra: () -> Extra = { EmptyView() }) {
        _isOn = isOn
        self.symbol = symbol; self.title = title; self.note = note; self.size = size
        self.extra = extra()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) { Text(title).lineLimit(1); extra }
                Text("\(size > 0 ? bytes(size) : "nada") · \(note)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 6)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }
}

struct RunningNotice: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let names = ListFormatter.localizedString(byJoining: store.blockingApps.map(\.name))
        let many = store.blockingApps.count > 1
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 18)).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Fechar e reabrir \(names)").font(.callout.weight(.medium))
                    Text("\(many ? "Estão abertos" : "Está aberto") e guarda\(many ? "m" : "") +\(bytes(store.blockedCache)) de cache.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Toggle("Fechar e reabrir", isOn: $store.quitRunning)
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            if store.quitRunning && store.blockingApps.contains(where: { $0.id == "claude" }) {
                Text("Tarefas em andamento no Claude serão interrompidas.")
                    .font(.caption).foregroundStyle(.orange).padding(.leading, 28)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.orange.opacity(0.1)))
    }
}

// MARK: - Cleaning / Done

struct CleaningView: View {
    @StateObject private var spin = Flag()

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().stroke(.primary.opacity(0.08), lineWidth: 6)
                Circle().trim(from: 0, to: 0.28)
                    .stroke(Color.accentColor.gradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(spin.on ? 360 : 0))
                    .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spin.on)
                Image(systemName: "sparkles").font(.system(size: 22)).foregroundStyle(.tint)
                    .symbolEffect(.pulse)
            }
            .frame(width: 64, height: 64)
            Text("Liberando espaço…").font(.headline)
            Text("Leva alguns segundos.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, minHeight: 240)
        .onAppear { spin.on = true }
    }
}

struct DoneView: View {
    @EnvironmentObject var store: Store
    let result: Cleaner.Result
    @StateObject private var shown = CountUp()

    var body: some View {
        let main = result.deleted > 0 || result.trashed == 0 ? result.deleted : result.trashed
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 46)).foregroundStyle(.green.gradient)
                .symbolEffect(.bounce, value: shown.value > 0)
            Text(bytes(shown.value))
                .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText(value: Double(shown.value)))
            Text(result.deleted > 0 || result.trashed == 0 ? "liberados" : "no Lixo")
                .font(.headline).foregroundStyle(.secondary)
            VStack(spacing: 2) {
                if result.trashed > 0 && result.deleted > 0 {
                    Text("Mais \(bytes(result.trashed)) de conversas no Lixo.")
                }
                if result.trashed > 0 { Text("Esvazie o Lixo para liberar esse espaço.") }
                if result.failures > 0 { Text("\(result.failures) itens estavam em uso e ficaram.") }
                if let disk = store.disk { Text("Agora: \(bytesShort(disk.available)) disponíveis.") }
            }
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .padding(.top, 2)

            Button { store.phase = .overview } label: { Text("Pronto").frame(width: 120) }
                .prominentButton().controlSize(.large).keyboardShortcut(.defaultAction)
                .padding(.top, 8)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.smooth(duration: 1.1)) { shown.value = main }
        }
    }
}

// MARK: - Purgeable space

struct PurgeConfirmView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Espaço purgável") { store.phase = .overview }

            if let disk = store.disk {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Até \(bytesShort(disk.purgeable))")
                        .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("O macOS já conta esse espaço como disponível e o libera sozinho quando o disco enche. Liberar agora só vale para ter espaço livre de fato, por exemplo antes de copiar algo grande.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 2)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("O que pode acontecer").font(.subheadline.weight(.semibold))
                Risk("icloud.and.arrow.up", "Arquivos do iCloud Drive (Documentos e Mesa) podem sair deste Mac e ficar só na nuvem. Voltam a ser baixados quando abertos, com internet.")
                Risk("clock.arrow.circlepath", "Instantâneos locais do Time Machine são apagados.")
                Risk("externaldrive.badge.exclamationmark", "O disco fica quase cheio por alguns minutos. Salve o que estiver aberto.")
                Risk("arrow.triangle.2.circlepath", "Caches do sistema voltam com o uso.")
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.orange.opacity(0.1)))

            Toggle("Li e entendo os riscos", isOn: $store.purgeRisksAccepted)
                .toggleStyle(.checkbox).font(.callout)

            HStack(spacing: 10) {
                Button { store.phase = .overview } label: { Text("Cancelar").frame(maxWidth: .infinity) }
                    .glassButton()
                Button(role: .destructive) { Task { await store.purge() } } label: {
                    Text("Liberar agora").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .prominentButton().tint(.red)
                .disabled(!store.purgeRisksAccepted)
            }
            .controlSize(.large)
        }
        .padding(16)
    }
}

struct Risk: View {
    let symbol: String
    let text: String
    init(_ symbol: String, _ text: String) { self.symbol = symbol; self.text = text }

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.orange)
        }
        .font(.caption)
    }
}

struct PurgingView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 14) {
            let fraction = store.purgeProgress?.fraction ?? 0
            ZStack {
                Circle().stroke(.primary.opacity(0.08), lineWidth: 6)
                Circle().trim(from: 0, to: max(fraction, 0.02))
                    .stroke(purgeableTint.gradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.smooth, value: fraction)
                Text("\(Int(fraction * 100))%").font(.system(.callout, design: .rounded).weight(.semibold))
                    .monospacedDigit().contentTransition(.numericText())
            }
            .frame(width: 64, height: 64)
            Text("Liberando espaço purgável…").font(.headline)
            if let p = store.purgeProgress {
                Text("Livre: \(bytes(p.free)) · ainda purgável: \(bytes(p.purgeable))")
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            Text("O disco fica quase cheio por um tempo. Evite salvar arquivos até terminar.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Parar") { store.cancelPurge() }.glassButton()
        }
        .padding(26)
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

struct PurgeDoneView: View {
    @EnvironmentObject var store: Store
    let result: Purger.Result

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: result.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 46)).foregroundStyle(result.failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.green.gradient))
            Text(result.failed ? "Não deu para liberar" : "+\(bytes(result.gained))")
                .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
            if !result.failed { Text("livres de fato").font(.headline).foregroundStyle(.secondary) }
            VStack(spacing: 2) {
                if result.cancelled { Text("Interrompido antes do fim.") }
                if !result.failed && result.purgeableLeft >= Purger.enough {
                    Text("O macOS manteve \(bytes(result.purgeableLeft)) purgáveis.")
                }
                if let disk = store.disk { Text("Agora: \(bytesShort(disk.free)) livres de fato.") }
            }
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)

            Button { store.phase = .overview } label: { Text("Pronto").frame(width: 120) }
                .prominentButton().controlSize(.large).keyboardShortcut(.defaultAction)
                .padding(.top, 8)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
    }
}
