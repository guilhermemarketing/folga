import SwiftUI

// MARK: - Awake side
//
// One dial (tap to turn on/off), one row of durations, and the monitor protector.

struct AwakeView: View {
    @EnvironmentObject var awake: KeepAwake

    var body: some View {
        VStack(spacing: 14) {
            AwakeDial().padding(.top, 4)
            DurationChips()
            ProtectorCard(protector: awake.protector)
        }
        .padding(.horizontal, 14).padding(.top, 14)
    }
}

func duration(_ minutes: Int) -> String {
    let h = minutes / 60, m = minutes % 60
    if h == 0 { return "\(m) min" }
    return m == 0 ? "\(h) h" : "\(h)h\(String(format: "%02d", m))"
}

struct AwakeDial: View {
    @EnvironmentObject var awake: KeepAwake

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let tint = awake.protectorActive ? moonTint : Color.accentColor
            let fraction = progress(at: context.date)
            Button { withAnimation(.smooth(duration: 0.4)) { awake.setOn(!awake.isOn) } } label: {
                ZStack {
                    Circle().stroke(.primary.opacity(0.07), lineWidth: 11)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(AngularGradient(colors: [tint.opacity(0.55), tint], center: .center,
                                                startAngle: .degrees(0), endAngle: .degrees(360 * max(fraction, 0.01))),
                                style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: tint.opacity(awake.isOn ? 0.45 : 0), radius: 10)
                        .animation(.smooth(duration: 0.6), value: fraction)
                    VStack(spacing: 3) {
                        Image(systemName: awake.symbol)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(awake.isOn ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.secondary))
                            .symbolEffect(.bounce, value: awake.isOn)
                        Text(big(at: context.date))
                            .font(.system(size: awake.isOn && !awake.indefinite ? 26 : 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(small)
                            .font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 18)
                }
                .frame(width: 168, height: 168)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(awake.isOn ? "Clique para desligar" : "Clique para manter o Mac acordado por \(duration(awake.minutes))")
            .frame(maxWidth: .infinity)
        }
    }

    private func progress(at now: Date) -> Double {
        guard awake.isOn else { return 0 }
        guard let end = awake.endsAt else { return 1 }
        return min(max(end.timeIntervalSince(now) / Double(awake.minutes * 60), 0), 1)
    }

    private func big(at now: Date) -> String {
        guard awake.isOn else { return "Desligado" }
        guard let end = awake.endsAt else { return "Sem limite" }
        let left = max(Int(end.timeIntervalSince(now)), 0)
        return String(format: "%d:%02d:%02d", left / 3600, left % 3600 / 60, left % 60)
    }

    private var small: String {
        if awake.protectorActive { return "Protetor ativo" }
        guard awake.isOn else { return "Toque para manter\no Mac acordado" }
        guard let end = awake.endsAt else { return "até você desligar" }
        return "até \(end.formatted(date: .omitted, time: .shortened))"
    }
}

/// Picking a length turns it on right away; the current one is highlighted.
struct DurationChips: View {
    @EnvironmentObject var awake: KeepAwake
    private let choices: [Int?] = [30, 60, 120, 240, 480, nil]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(choices.enumerated()), id: \.offset) { _, m in
                Chip(title: m.map(short) ?? "∞", selected: isCurrent(m),
                     tint: awake.protectorActive ? moonTint : .accentColor) {
                    withAnimation(.smooth(duration: 0.35)) { awake.run(minutes: m) }
                }
                .help(m.map { "Manter acordado por \(duration($0))" } ?? "Manter acordado até desligar")
            }
        }
        .glassGroup(spacing: 6)
    }

    private func short(_ m: Int) -> String { m < 60 ? "\(m) min" : "\(m / 60) h" }

    private func isCurrent(_ m: Int?) -> Bool {
        guard awake.isOn else { return false }
        if let m { return !awake.indefinite && awake.minutes == m }
        return awake.indefinite
    }
}

/// Darken now, or let it happen by itself when the Mac sits idle.
struct ProtectorCard: View {
    @EnvironmentObject var awake: KeepAwake
    @ObservedObject var protector: ScreenProtector

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(moonTint.gradient)
                    Image(systemName: "moon.zzz.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Protetor de monitor").font(.body.weight(.semibold))
                    Text("Escurece a tela sem bloquear. O Mac segue trabalhando; mexa no mouse para voltar.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)

            Button { awake.protectScreen() } label: {
                Label("Escurecer agora", systemImage: "moon.fill")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .glassButton().controlSize(.large)
            .padding(.horizontal, 12)
            .help("Escurece todas as telas agora, sem bloquear a sessão.")

            Divider().padding(.horizontal, 12).padding(.top, 12)

            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Escurecer sozinho").font(.callout.weight(.medium))
                        Text(protector.autoDim
                             ? "Após \(ScreenProtector.long(protector.autoSeconds)) parado · Mac acordado sem limite"
                             : "Quando o Mac fica parado. Não durante vídeos e chamadas.")
                            .font(.caption).foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    Spacer(minLength: 4)
                    Toggle("Protetor ativo", isOn: Binding(get: { protector.autoDim },
                                                          set: { on in withAnimation(.smooth) { awake.setProtectorActive(on) } }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .tint(moonTint)
                }
                // Picking a time also turns it on.
                HStack(spacing: 4) {
                    ForEach(ScreenProtector.autoChoices, id: \.self) { s in
                        Chip(title: ScreenProtector.short(s), selected: protector.autoSeconds == s,
                             tint: moonTint, small: true, filled: protector.autoDim) {
                            withAnimation(.smooth(duration: 0.3)) {
                                protector.autoSeconds = s
                                if !protector.autoDim { awake.setProtectorActive(true) }
                            }
                        }
                        .help("Escurecer após \(ScreenProtector.long(s)) sem mouse nem teclado")
                    }
                }
                .glassGroup(spacing: 4)
            }
            .padding(12)
            .help("Liga o Manter acordado sem limite e escurece a tela sozinho depois desse tempo sem mouse nem teclado, sem bloquear. Não escurece se outro app mantém a tela ligada, como um vídeo ou uma chamada. Atalho: clique direito no ícone da barra de menus.")
        }
        .platter()
    }
}
