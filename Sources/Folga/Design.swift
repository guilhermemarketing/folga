import SwiftUI

// MARK: - Design language
//
// Liquid Glass (macOS 26+) is for things you touch: tabs, chips, buttons, the window itself.
// Content sits on quiet platters so numbers stay readable. Before macOS 26 the same shapes
// fall back to materials and soft fills, so the layout never changes.

let panelWidth: CGFloat = 360
let moonTint = Color(red: 0.45, green: 0.42, blue: 0.95)

/// Off only for `--snapshot`: glass needs a live window to draw, so offscreen renders use the fallback.
nonisolated(unsafe) var glassEnabled = true

extension View {
    /// Glass for a control, in any shape. `tint` colors it (selected chip, primary action).
    @ViewBuilder
    func glassControl<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(macOS 26, *), glassEnabled {
            glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(shape.fill(tint.map { AnyShapeStyle($0.opacity(0.28)) } ?? AnyShapeStyle(.quaternary)))
        }
    }

    /// A quiet surface that groups rows.
    func platter(_ radius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.primary.opacity(0.07), lineWidth: 0.5))
    }

    /// Main action of a screen.
    @ViewBuilder
    func prominentButton() -> some View {
        if #available(macOS 26, *), glassEnabled { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    /// Secondary action.
    @ViewBuilder
    func glassButton() -> some View {
        if #available(macOS 26, *), glassEnabled { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }

    /// Groups glass shapes so they blend and morph together (macOS 26+).
    @ViewBuilder
    func glassGroup(spacing: CGFloat = 8) -> some View {
        if #available(macOS 26, *), glassEnabled { GlassEffectContainer(spacing: spacing) { self } } else { self }
    }
}

/// The selection mark at the end of a row: empty, partly or fully picked.
struct CheckMark: View {
    enum Level { case off, some, on }
    let state: Level
    let tint: Color

    var body: some View {
        ZStack {
            Circle().strokeBorder(.tertiary, lineWidth: 1.5)
                .opacity(state == .off ? 1 : 0)
            Circle().fill(tint.gradient)
                .opacity(state == .off ? 0 : 1)
            Image(systemName: state == .some ? "minus" : "checkmark")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.white)
                .opacity(state == .off ? 0 : 1)
                .scaleEffect(state == .off ? 0.4 : 1)
        }
        .frame(width: 18, height: 18)
        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: state)
    }
}

/// A round glass button with one symbol (back, close).
struct RoundButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassControl(Circle())
    }
}

/// Header of a secondary screen: back button and title.
struct ScreenHeader: View {
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            RoundButton(symbol: "chevron.left", action: back)
                .keyboardShortcut(.cancelAction)
            Text(title).font(.headline)
                .contentTransition(.numericText())
            Spacer()
        }
    }
}

/// A capsule choice (durations, filters). Selected ones take the tint.
struct Chip: View {
    let title: String
    let selected: Bool
    var tint: Color = .accentColor
    var small = false
    /// Off: the choice is kept but not in use, so it is outlined instead of filled.
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font((small ? Font.caption : .callout).weight(selected ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(selected && filled ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity)
                .padding(.vertical, small ? 5 : 7)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassControl(Capsule(), tint: selected && filled ? tint : nil)
        .overlay(Capsule().strokeBorder(.primary.opacity(selected && !filled ? 0.4 : 0), lineWidth: 1))
        .animation(.snappy(duration: 0.2), value: selected)
    }
}

/// Counts up from zero to `value` when it appears.
final class CountUp: ObservableObject { @Published var value: Int64 = 0 }
