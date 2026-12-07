import SwiftUI
import WordTailCore

struct WordHeatmapCard: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("WordTailHeatmapTheme") private var heatmapThemeRaw: String = HeatmapTheme.indigo.rawValue

    let snapshot: WordHeatmapSnapshot
    @Binding var metric: WordHeatmapMetric
    @Binding var selectedBundleID: String?
    @Binding var hideCommonWords: Bool
    let isStaticShowcase: Bool
    let onPinWord: (String) -> Void

    @State private var hoveredEntry: WordHeatmapEntry?
    @State private var selectedWordID: String?
    @State private var showAppFilterPopover: Bool = false

    private var theme: HeatmapTheme {
        HeatmapTheme(rawValue: heatmapThemeRaw) ?? .indigo
    }

    private var selectedEntry: WordHeatmapEntry? {
        guard let selectedWordID else { return nil }
        return snapshot.entries.first { $0.id == selectedWordID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerRow

            LinearCard {
                if snapshot.isEmpty {
                    emptyStateView
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        WordHeatmapFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                            ForEach(snapshot.entries) { entry in
                                wordTile(entry)
                            }
                        }

                        if let detail = selectedEntry, !isStaticShowcase {
                            Rectangle()
                                .fill(LinearUI.hairline(scheme))
                                .frame(height: 1)

                            selectedWordInspector(detail)
                        }

                        footerRow
                            .padding(.top, 1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 11)
                    .padding(.bottom, 9)
                }
            }
        }
        .onChange(of: snapshot.metric) { _, _ in
            hoveredEntry = nil
            selectedWordID = nil
        }
        .onChange(of: snapshot.selectedBundleID) { _, _ in
            hoveredEntry = nil
            selectedWordID = nil
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            LinearSectionHeader(title: "Word Heatmap")

            if let hovered = hoveredEntry {
                Text(hoverReadout(for: hovered))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.color)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(summaryReadout)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 6)

            LinearSegmentedChoices(
                options: WordHeatmapMetric.allCases.map { ($0.rawValue, $0) },
                selection: $metric
            )

            if metric.supportsAppFilter && !snapshot.availableApps.isEmpty {
                appFilterButton
            }

            HStack(spacing: 4) {
                ForEach(HeatmapTheme.allCases) { item in
                    Button {
                        heatmapThemeRaw = item.rawValue
                    } label: {
                        Circle()
                            .fill(item.color)
                            .frame(width: 9.5, height: 9.5)
                            .overlay(
                                Circle()
                                    .stroke(theme == item ? Color.primary.opacity(0.65) : Color.clear, lineWidth: 1.5)
                                    .padding(-2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("\(item.rawValue) theme")
                }
            }
            .padding(.leading, 2)
        }
    }

    private var appFilterButton: some View {
        let selectedName = snapshot.selectedBundleID.flatMap { bid in
            snapshot.availableApps.first { $0.bundleID == bid }?.displayName
        } ?? "All Apps"

        return Button {
            guard !isStaticShowcase else { return }
            showAppFilterPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(selectedName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 108, alignment: .leading)
                if !isStaticShowcase {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(LinearUI.subtleFill(scheme), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(LinearUI.controlBorder(scheme), lineWidth: 1)
            )
            .fixedSize()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showAppFilterPopover, arrowEdge: .bottom) {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 2) {
                    LinearPopoverMenuItem(
                        title: "All Apps",
                        icon: "square.grid.2x2",
                        isSelected: selectedBundleID == nil
                    ) {
                        selectedBundleID = nil
                        showAppFilterPopover = false
                    }
                    Divider().padding(.vertical, 2)
                    ForEach(snapshot.availableApps.prefix(20)) { app in
                        LinearPopoverMenuItem(
                            title: app.displayName,
                            detail: formattedCount(app.totalUses),
                            isSelected: selectedBundleID == app.bundleID
                        ) {
                            selectedBundleID = app.bundleID
                            showAppFilterPopover = false
                        }
                    }
                }
                .padding(6)
            }
            .frame(minWidth: 220, maxHeight: 300)
        }
    }

    @ViewBuilder
    private func wordTile(_ entry: WordHeatmapEntry) -> some View {
        let fill = theme.heatColor(forIntensity: entry.intensity, scheme: scheme)
        let strongFill = theme.needsLightText(intensity: entry.intensity, scheme: scheme)
        let primaryText: Color = strongFill ? .white : Color.primary.opacity(0.90)
        let isHovered = hoveredEntry?.id == entry.id
        let isSelected = selectedWordID == entry.id
        let badgeText = compactBadge(entry.heatValue, suffix: snapshot.metric == .charsSaved ? "c" : "")

        Button {
            guard !isStaticShowcase else { return }
            withAnimation(.easeOut(duration: 0.14)) {
                selectedWordID = (selectedWordID == entry.id) ? nil : entry.id
            }
        } label: {
            HStack(spacing: 5) {
                if entry.isCustom {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(strongFill ? Color.white.opacity(0.78) : Color.primary.opacity(0.45))
                }

                Text(entry.word)
                    .font(.system(size: 11.5, weight: entry.intensity >= 0.45 ? .semibold : .medium))
                    .foregroundStyle(primaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(badgeText)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(strongFill ? Color.white : Color.primary.opacity(0.84))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(
                        strongFill
                            ? Color.black.opacity(0.24)
                            : Color.black.opacity(scheme == .dark ? 0.30 : 0.08),
                        in: Capsule()
                    )
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8)
            .frame(height: 27)
            .frame(maxWidth: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(
                        (isHovered || isSelected) ? theme.color : LinearUI.hairline(scheme),
                        lineWidth: (isHovered || isSelected) ? 1.5 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            guard !isStaticShowcase else { return }
            if inside {
                hoveredEntry = entry
            } else if hoveredEntry?.id == entry.id {
                hoveredEntry = nil
            }
        }
        .help(tooltipText(for: entry))
    }

    private func selectedWordInspector(_ entry: WordHeatmapEntry) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.word)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    if entry.isCustom {
                        LinearKbd(label: "Pinned")
                    }
                    Text("\(formattedCount(entry.totalUses))× typed · \(formattedCount(entry.tabAccepts)) Tabs · \(formattedCount(entry.charsSaved)) chars saved · \(String(format: "%.1f%%", entry.sharePercent))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if !entry.topApps.isEmpty {
                    HStack(spacing: 5) {
                        Text("Top apps:")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                        ForEach(entry.topApps) { app in
                            Text("\(app.displayName) \(formattedCount(app.count))")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(LinearUI.subtleFill(scheme), in: Capsule())
                        }
                    }
                }
            }

            Spacer(minLength: 6)

            if !entry.isCustom {
                LinearActionButton(title: "Pin Word", icon: "pin") {
                    onPinWord(entry.word)
                }
            }

            LinearIconButton(symbol: "xmark", helpText: "Close word details") {
                withAnimation(.easeOut(duration: 0.14)) {
                    selectedWordID = nil
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var footerRow: some View {
        HStack(spacing: 8) {
            if snapshot.metric == .allWords {
                Button {
                    guard !isStaticShowcase else { return }
                    hideCommonWords.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: hideCommonWords ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 10))
                            .foregroundStyle(hideCommonWords ? LinearUI.accent : .secondary)
                        Text(
                            hideCommonWords && snapshot.filteredCommonWordCount > 0
                                ? "Hide common (\(snapshot.filteredCommonWordCount))"
                                : "Hide common"
                        )
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("Hide high-frequency English function words (the, and, for, that…)")
            } else {
                Text("Top \(snapshot.entries.count) of \(snapshot.totalUniqueWords) words · Click any tile to inspect")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            HeatScaleLegend(theme: theme)
        }
    }

    private var emptyStateView: some View {
        HStack(spacing: 10) {
            if snapshot.metric == .allWords && snapshot.hideCommonWords && snapshot.filteredCommonWordCount > 0 {
                Text("Only common English words recorded so far (\(snapshot.filteredCommonWordCount) hidden).")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                if !isStaticShowcase {
                    LinearActionButton(title: "Show Common Words", icon: "eye") {
                        hideCommonWords = false
                    }
                }
            } else {
                Text(emptyMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
    }

    private var emptyMessage: String {
        switch snapshot.metric {
        case .allWords:
            return "Your most frequently typed and Tab-completed English words will heat up here automatically."
        case .tabAccepted:
            return "Words you complete with Tab will build a completion heatmap here."
        case .charsSaved:
            return "Words that save you the most keystrokes via Tab completion will appear here."
        }
    }

    private var summaryReadout: String {
        guard !snapshot.isEmpty else {
            return "Builds automatically as you type in English"
        }
        switch snapshot.metric {
        case .allWords:
            if snapshot.selectedBundleID != nil {
                return "\(formattedCount(snapshot.totalHeatValue)) uses · \(snapshot.totalUniqueWords) words"
            }
            if snapshot.availableApps.count > 1 {
                return "\(formattedCount(snapshot.totalHeatValue)) uses · \(snapshot.totalUniqueWords) words · \(snapshot.availableApps.count) apps"
            }
            return "\(formattedCount(snapshot.totalHeatValue)) uses · \(snapshot.totalUniqueWords) words"
        case .tabAccepted:
            return "\(formattedCount(snapshot.totalHeatValue)) Tabs · \(snapshot.totalUniqueWords) words"
        case .charsSaved:
            return "\(formattedCount(snapshot.totalHeatValue)) chars saved · \(snapshot.totalUniqueWords) words"
        }
    }

    private func hoverReadout(for entry: WordHeatmapEntry) -> String {
        let pct = String(format: "%.1f%%", entry.sharePercent)
        var parts: [String] = []
        switch snapshot.metric {
        case .allWords:
            parts.append("\(entry.word): \(formattedCount(entry.totalUses))× (\(pct))")
            if entry.charsSaved > 0 {
                parts.append("\(formattedCount(entry.charsSaved))c saved")
            }
        case .tabAccepted:
            parts.append("\(entry.word): \(formattedCount(entry.tabAccepts)) Tabs (\(pct))")
            if entry.charsSaved > 0 {
                parts.append("\(formattedCount(entry.charsSaved))c saved")
            }
        case .charsSaved:
            parts.append("\(entry.word): \(formattedCount(entry.charsSaved)) chars saved (\(pct))")
            if entry.tabAccepts > 0 {
                parts.append("\(formattedCount(entry.tabAccepts)) Tabs")
            }
        }
        if let topApp = entry.topApps.first, snapshot.selectedBundleID == nil {
            parts.append(topApp.displayName)
        }
        return parts.joined(separator: " · ")
    }

    private func tooltipText(for entry: WordHeatmapEntry) -> String {
        var lines = [
            "\(entry.word) — \(formattedCount(entry.totalUses)) uses (\(String(format: "%.1f%%", entry.sharePercent)))"
        ]
        if entry.tabAccepts > 0 || entry.charsSaved > 0 {
            lines.append("Tab accepts: \(formattedCount(entry.tabAccepts)) · Chars saved: \(formattedCount(entry.charsSaved))")
        }
        if !entry.topApps.isEmpty {
            let apps = entry.topApps.map { "\($0.displayName) (\($0.count))" }.joined(separator: ", ")
            lines.append("Top apps: \(apps)")
        }
        return lines.joined(separator: "\n")
    }

    private func compactBadge(_ value: Int, suffix: String) -> String {
        let base: String
        if value >= 1_000_000 {
            base = String(format: "%.1fM", Double(value) / 1_000_000.0)
        } else if value >= 10_000 {
            base = "\(value / 1_000)k"
        } else if value >= 1_000 {
            base = String(format: "%.1fk", Double(value) / 1_000.0)
        } else {
            base = "\(value)"
        }
        return suffix.isEmpty ? base : "\(base)\(suffix)"
    }

    private static let decimalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        return f
    }()

    private func formattedCount(_ value: Int) -> String {
        Self.decimalFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

/// Architectural flow layout for word heat tiles: packs tiles into uniform rows and gently justifies
/// full rows edge-to-edge so the heatmap reads like a crisp tiled matrix without truncating words.
private struct WordHeatmapFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 5
    var verticalSpacing: CGFloat = 5
    var justifyFillThreshold: CGFloat = 0.62

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var naturalWidth: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? 680
        let rows = computeRows(subviews: subviews, maxWidth: maxWidth)
        let totalHeight = rows.enumerated().reduce(CGFloat(0)) { acc, pair in
            acc + pair.element.height + (pair.offset > 0 ? verticalSpacing : 0)
        }
        return CGSize(width: maxWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let maxWidth = bounds.width
        let rows = computeRows(subviews: subviews, maxWidth: maxWidth)
        var cursorY = bounds.minY

        for (rowIdx, row) in rows.enumerated() {
            let count = row.items.count
            let isLastRow = (rowIdx == rows.count - 1)
            let totalNatural = row.naturalWidth
            let shouldJustify = count >= 2
                && totalNatural > 0
                && (!isLastRow || totalNatural >= maxWidth * justifyFillThreshold)
            let extraSpace = shouldJustify ? max(0, maxWidth - totalNatural) : 0
            let perItemBonus = shouldJustify ? extraSpace / CGFloat(count) : 0

            var cursorX = bounds.minX
            for item in row.items {
                let targetWidth = min(maxWidth, item.size.width + perItemBonus)
                subviews[item.index].place(
                    at: CGPoint(x: cursorX, y: cursorY),
                    proposal: ProposedViewSize(width: targetWidth, height: row.height)
                )
                cursorX += targetWidth + horizontalSpacing
            }
            cursorY += row.height + verticalSpacing
        }
    }

    private func computeRows(subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        guard !subviews.isEmpty else { return [] }
        var rows: [Row] = []
        var current = Row()

        for index in subviews.indices {
            let ideal = subviews[index].sizeThatFits(.unspecified)
            let clampedW = min(maxWidth, ideal.width)
            let size = CGSize(width: clampedW, height: ideal.height)
            let projectedWidth = current.items.isEmpty
                ? size.width
                : current.naturalWidth + horizontalSpacing + size.width

            if !current.items.isEmpty && projectedWidth > maxWidth {
                rows.append(current)
                current = Row(items: [(index, size)], naturalWidth: size.width, height: size.height)
            } else {
                current.items.append((index, size))
                current.naturalWidth = projectedWidth
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
