import AppKit
import SwiftUI

enum LinearUI {
    static let accent = Color(red: 0.37, green: 0.42, blue: 0.89) // Indigo accent (#5E6AD2)
    static let blue = Color(red: 0.25, green: 0.48, blue: 0.90)
    static let positive = Color(red: 0.17, green: 0.65, blue: 0.42)
    static let warning = Color(red: 0.86, green: 0.50, blue: 0.17)

    static let cardRadius: CGFloat = 5
    static let controlRadius: CGFloat = 4

    static func windowBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.051, green: 0.059, blue: 0.071)
            : Color(red: 0.961, green: 0.965, blue: 0.973)
    }

    static func sidebarBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.039, green: 0.045, blue: 0.055)
            : Color(red: 0.929, green: 0.935, blue: 0.949)
    }

    static func chromeBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.059, green: 0.067, blue: 0.082)
            : Color(red: 0.945, green: 0.951, blue: 0.961)
    }

    static func cardBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.075, green: 0.084, blue: 0.102)
            : Color.white
    }

    static func subtleFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.042)
    }

    static func hoverFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.09)
            : Color.black.opacity(0.07)
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.095)
    }

    static func controlBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.15)
            : Color.black.opacity(0.14)
    }
}

struct LinearCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var fillHeight: Bool = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
        .background(LinearUI.cardBg(scheme), in: RoundedRectangle(cornerRadius: LinearUI.cardRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: LinearUI.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LinearUI.cardRadius, style: .continuous)
                .stroke(LinearUI.hairline(scheme), lineWidth: 1)
        )
    }
}

/// Subgrid-style paired panel container that locks both header rows and equal-height card bodies across two columns.
struct SubgridCardPair<LeftHeader: View, RightHeader: View, LeftCard: View, RightCard: View>: View {
    let spacing: CGFloat
    @ViewBuilder let leftHeader: () -> LeftHeader
    @ViewBuilder let rightHeader: () -> RightHeader
    @ViewBuilder let leftCard: () -> LeftCard
    @ViewBuilder let rightCard: () -> RightCard

    init(
        spacing: CGFloat = 12,
        @ViewBuilder leftHeader: @escaping () -> LeftHeader,
        @ViewBuilder rightHeader: @escaping () -> RightHeader,
        @ViewBuilder leftCard: @escaping () -> LeftCard,
        @ViewBuilder rightCard: @escaping () -> RightCard
    ) {
        self.spacing = spacing
        self.leftHeader = leftHeader
        self.rightHeader = rightHeader
        self.leftCard = leftCard
        self.rightCard = rightCard
    }

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: spacing, verticalSpacing: 6) {
            GridRow(alignment: .bottom) {
                leftHeader()
                    .frame(maxWidth: .infinity, alignment: .bottomLeading)
                rightHeader()
                    .frame(maxWidth: .infinity, alignment: .bottomLeading)
            }
            GridRow(alignment: .top) {
                leftCard()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                rightCard()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

struct LinearSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }
}

struct LinearKbd: View {
    @Environment(\.colorScheme) private var scheme
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(LinearUI.subtleFill(scheme), in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .stroke(LinearUI.controlBorder(scheme), lineWidth: 1)
            )
    }
}

struct LinearSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? LinearUI.accent : Color.primary.opacity(0.16))
                    .frame(width: 30, height: 17)
                Circle()
                    .fill(Color.white)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.18), radius: 1, x: 0, y: 0.5)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
    }
}

struct LinearSlider: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var value: Double
    let range: ClosedRange<Double>
    var showZeroTick: Bool = true
    var step: Double = 0.05

    @State private var isDragging: Bool = false
    @State private var dragRejected: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let span = range.upperBound - range.lowerBound
            let progress = min(max((value - range.lowerBound) / span, 0), 1)
            let zeroProgress = min(max((0.0 - range.lowerBound) / span, 0), 1)
            let thumbX = progress * w
            let zeroX = zeroProgress * w

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.09))
                    .frame(height: 3)

                if showZeroTick && range.contains(0) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.22))
                        .frame(width: 1, height: 7)
                        .offset(x: zeroX - 0.5)
                }

                if showZeroTick && range.contains(0) {
                    let fillStart = min(zeroX, thumbX)
                    let fillW = max(1, abs(thumbX - zeroX))
                    Capsule(style: .continuous)
                        .fill(LinearUI.accent)
                        .frame(width: fillW, height: 3)
                        .offset(x: fillStart)
                } else {
                    Capsule(style: .continuous)
                        .fill(LinearUI.accent)
                        .frame(width: max(3, thumbX), height: 3)
                }

                Circle()
                    .fill(Color.white)
                    .frame(width: 12, height: 12)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(scheme == .dark ? 0.35 : 0.18), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.15), radius: 2, x: 0, y: 1)
                    .scaleEffect(isDragging ? 1.12 : 1.0)
                    .offset(x: thumbX - 6)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { drag in
                        if dragRejected { return }
                        if !isDragging {
                            let dx = abs(drag.translation.width)
                            let dy = abs(drag.translation.height)
                            if dy > dx * 1.2 {
                                dragRejected = true
                                return
                            }
                            isDragging = true
                        }
                        let frac = min(max(drag.location.x / w, 0), 1)
                        let raw = range.lowerBound + frac * span
                        let snapped = step > 0 ? (raw / step).rounded() * step : raw
                        let clamped = min(max(snapped, range.lowerBound), range.upperBound)
                        let cleaned = (clamped * 100.0).rounded() / 100.0
                        let next = cleaned == 0 ? 0.0 : cleaned
                        if abs(value - next) > 1e-6 {
                            value = next
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        dragRejected = false
                    }
            )
        }
        .frame(height: 18)
    }
}

struct LinearActionButton: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let icon: String?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(0.88))
            .padding(.horizontal, 8)
            .frame(height: 23)
            .background(hovered ? LinearUI.hoverFill(scheme) : LinearUI.subtleFill(scheme), in: RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous)
                    .stroke(LinearUI.controlBorder(scheme), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct ScrollFadeOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ScrollFadeContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Softly fades the top and bottom edges of a scroll view only while clipped content extends beyond them.
struct ScrollEdgeFadeContainer<Content: View>: View {
    var showsIndicators: Bool = true
    var topFadeHeight: CGFloat = 16
    var bottomFadeHeight: CGFloat = 26
    @ViewBuilder let content: () -> Content

    @State private var topOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        let topFadeOpacity = min(1.0, max(0.0, topOffset / 14.0))
        let remaining = contentHeight - (topOffset + viewportHeight)
        let bottomFadeOpacity = contentHeight > viewportHeight + 4
            ? min(1.0, max(0.0, remaining / 16.0))
            : 0.0
        let topStop = viewportHeight > 0 ? min(0.20, topFadeHeight / viewportHeight) : 0.001
        let bottomStop = viewportHeight > 0 ? max(topStop + 0.01, min(0.999, 1.0 - bottomFadeHeight / viewportHeight)) : 0.999

        GeometryReader { outer in
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                content()
                    .background(
                        GeometryReader { inner in
                            Color.clear
                                .preference(
                                    key: ScrollFadeOffsetKey.self,
                                    value: max(0, -inner.frame(in: .named("ScrollEdgeFadeSpace")).minY)
                                )
                                .preference(
                                    key: ScrollFadeContentHeightKey.self,
                                    value: inner.size.height
                                )
                        }
                    )
            }
            .coordinateSpace(name: "ScrollEdgeFadeSpace")
            .onPreferenceChange(ScrollFadeOffsetKey.self) { val in
                if abs(val - topOffset) > 0.5 { topOffset = val }
            }
            .onPreferenceChange(ScrollFadeContentHeightKey.self) { val in
                if abs(val - contentHeight) > 0.5 { contentHeight = val }
            }
            .onAppear {
                viewportHeight = outer.size.height
            }
            .onChange(of: outer.size.height) { _, newVal in
                viewportHeight = newVal
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(1.0 - topFadeOpacity), location: 0.0),
                        .init(color: .black, location: max(0.001, topStop)),
                        .init(color: .black, location: min(0.999, bottomStop)),
                        .init(color: .black.opacity(1.0 - bottomFadeOpacity), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }
}

struct LinearSegmentedChoices<T: Hashable>: View {
    @Environment(\.colorScheme) private var scheme
    let options: [(label: String, value: T)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let active = (selection == opt.value)
                Button {
                    withAnimation(.easeOut(duration: 0.12)) {
                        selection = opt.value
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(active ? .primary : .secondary)
                        .padding(.horizontal, 8.5)
                        .frame(height: 20)
                        .background(
                            active
                                ? (scheme == .dark ? Color.white.opacity(0.14) : Color.white)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .stroke(active ? LinearUI.controlBorder(scheme) : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .fixedSize()
        .background(LinearUI.subtleFill(scheme), in: RoundedRectangle(cornerRadius: LinearUI.controlRadius + 1, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LinearUI.controlRadius + 1, style: .continuous)
                .stroke(LinearUI.hairline(scheme), lineWidth: 1)
        )
    }
}

struct LinearIconButton: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    let helpText: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovered ? .primary : .secondary)
                .frame(width: 23, height: 23)
                .background(hovered ? LinearUI.hoverFill(scheme) : .clear, in: RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

struct LinearMetricTile: View {
    @Environment(\.colorScheme) private var scheme
    let label: String
    let value: String
    let subtitle: String
    var icon: String? = nil
    var accentColor: Color = LinearUI.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .tracking(0.45)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .tracking(-0.3)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(subtitle)
                .font(.system(size: 10, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .background(LinearUI.cardBg(scheme), in: RoundedRectangle(cornerRadius: LinearUI.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LinearUI.cardRadius, style: .continuous)
                .stroke(LinearUI.hairline(scheme), lineWidth: 1)
        )
    }
}

struct SidebarRow: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let symbol: String
    let isSelected: Bool
    var shortcutHint: String? = nil
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let fillColor: Color = {
            if isSelected {
                return scheme == .dark ? LinearUI.hoverFill(scheme) : LinearUI.cardBg(scheme)
            }
            return hovered ? LinearUI.subtleFill(scheme) : Color.clear
        }()

        Button(action: action) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(isSelected ? LinearUI.accent : Color.clear)
                    .frame(width: 2, height: 14)

                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? LinearUI.accent : .secondary)
                    .frame(width: 15)

                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let shortcutHint {
                    Text(shortcutHint)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(isSelected ? .secondary : .tertiary)
                        .opacity((hovered || isSelected) ? 0.95 : 0.6)
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 8)
            .frame(height: 26)
            .background(fillColor, in: RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous)
                    .stroke(isSelected ? LinearUI.hairline(scheme) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct LinearPopoverMenuItem: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var icon: String? = nil
    var nsImage: NSImage? = nil
    var detail: String? = nil
    var isSelected: Bool = false
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let fg: Color = {
            if isDestructive { return Color(red: 0.85, green: 0.26, blue: 0.24) }
            if isSelected { return LinearUI.accent }
            return .primary
        }()

        Button(action: action) {
            HStack(spacing: 8) {
                if let nsImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isDestructive ? fg : (isSelected ? LinearUI.accent : .secondary))
                        .frame(width: 16)
                }

                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if let detail {
                    Text(detail)
                        .font(.system(size: 10.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(LinearUI.accent)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                (hovered || isSelected) ? LinearUI.subtleFill(scheme) : Color.clear,
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
