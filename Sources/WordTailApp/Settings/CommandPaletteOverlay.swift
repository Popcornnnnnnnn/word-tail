import SwiftUI
import WordTailCore

struct CommandPaletteAction: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let shortcut: String?
    let keywords: String
    let perform: () -> Void
}

struct CommandPaletteOverlay: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var vm: SettingsViewModel
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool

    private var allActions: [CommandPaletteAction] {
        var list: [CommandPaletteAction] = SettingsSection.allCases.map { section in
            CommandPaletteAction(
                id: "nav.\(section.slug)",
                title: "Go to \(section.rawValue)",
                subtitle: "wordtail / \(section.slug)",
                symbol: section.symbol,
                shortcut: section.shortcutLabel,
                keywords: "section tab nav \(section.rawValue) \(section.slug)",
                perform: {
                    vm.selectSection(section)
                }
            )
        }

        list.append(
            CommandPaletteAction(
                id: "view.toggleSidebar",
                title: vm.isSidebarCollapsed ? "Unfold Sidebar" : "Fold Sidebar",
                subtitle: "Toggle split-view navigation rail",
                symbol: "sidebar.leading",
                shortcut: "⌃⌘S",
                keywords: "sidebar fold collapse hide show panel rail split",
                perform: {
                    vm.toggleSidebar()
                }
            )
        )

        for range in StatsTimeRange.allCases {
            list.append(
                CommandPaletteAction(
                    id: "range.\(range.rawValue)",
                    title: "KeyStats Range: \(range.rawValue)",
                    subtitle: "Switch KeyStats window to \(range.rawValue)",
                    symbol: "calendar",
                    shortcut: nil,
                    keywords: "keystats range period date \(range.rawValue)",
                    perform: {
                        vm.selectSection(.keyStats)
                        vm.keyStatsRange = range
                    }
                )
            )
        }

        if vm.keyStatsRange == .today {
            list.append(
                CommandPaletteAction(
                    id: "date.prev",
                    title: "Previous Day",
                    subtitle: "Step KeyStats Today view back 1 day",
                    symbol: "chevron.left",
                    shortcut: "[",
                    keywords: "previous day yesterday back date",
                    perform: {
                        vm.selectSection(.keyStats)
                        if vm.canStepStatsDateBackward { vm.stepStatsDate(byDays: -1) }
                    }
                )
            )
            list.append(
                CommandPaletteAction(
                    id: "date.next",
                    title: "Next Day",
                    subtitle: "Step KeyStats Today view forward 1 day",
                    symbol: "chevron.right",
                    shortcut: "]",
                    keywords: "next day tomorrow forward date",
                    perform: {
                        vm.selectSection(.keyStats)
                        if vm.canStepStatsDateForward { vm.stepStatsDate(byDays: 1) }
                    }
                )
            )
            if !vm.isSelectedDateToday {
                list.append(
                    CommandPaletteAction(
                        id: "date.today",
                        title: "Jump to Today",
                        subtitle: "Reset KeyStats date selector to today",
                        symbol: "clock.arrow.circlepath",
                        shortcut: nil,
                        keywords: "today reset date now",
                        perform: {
                            vm.selectSection(.keyStats)
                            vm.resetStatsDateToToday()
                        }
                    )
                )
            }
        }

        list.append(
            CommandPaletteAction(
                id: "engine.toggle",
                title: vm.isEnabled ? "Pause WordTail Completion" : "Enable WordTail Completion",
                subtitle: vm.isEnabled ? "Currently Active" : "Currently Paused",
                symbol: vm.isEnabled ? "pause.circle" : "play.circle",
                shortcut: nil,
                keywords: "enable disable pause resume autocomplete engine",
                perform: {
                    vm.isEnabled.toggle()
                }
            )
        )

        list.append(
            CommandPaletteAction(
                id: "tool.mouseCalibration",
                title: "Calibrate Mouse Travel…",
                subtitle: String(format: "Current factor %.2f×", vm.mouseCalibrationFactor),
                symbol: "ruler",
                shortcut: nil,
                keywords: "mouse calibration ruler marathon factor",
                perform: {
                    vm.showingMouseCalibrationSheet = true
                }
            )
        )

        list.append(
            CommandPaletteAction(
                id: "data.refresh",
                title: "Refresh Stats & Insights",
                subtitle: "Reload KeyStats and Typing Insights snapshots",
                symbol: "arrow.clockwise",
                shortcut: nil,
                keywords: "refresh reload sync stats insights",
                perform: {
                    vm.refreshKeyStats()
                    vm.refreshInsights()
                }
            )
        )

        return list
    }

    private var filteredActions: [CommandPaletteAction] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allActions }
        let tokens = trimmed.split(separator: " ").map(String.init)
        return allActions.filter { action in
            let haystack = "\(action.title) \(action.subtitle) \(action.keywords)".lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(scheme == .dark ? 0.48 : 0.18)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(">")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(LinearUI.accent)

                    TextField("Type a command or section…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .monospaced))
                        .focused($isSearchFocused)
                        .onSubmit { executeSelected() }

                    LinearKbd(label: "esc")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)

                Rectangle()
                    .fill(LinearUI.hairline(scheme))
                    .frame(height: 1)

                let matches = filteredActions
                if matches.isEmpty {
                    HStack {
                        Text("No matching commands")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 14)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 2) {
                                ForEach(Array(matches.enumerated()), id: \.element.id) { idx, item in
                                    let isSelected = idx == min(selectedIndex, matches.count - 1)
                                    Button {
                                        run(item)
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: item.symbol)
                                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                                .foregroundStyle(isSelected ? LinearUI.accent : .secondary)
                                                .frame(width: 15)

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.title)
                                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(item.subtitle)
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 8)

                                            if let shortcut = item.shortcut {
                                                LinearKbd(label: shortcut)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(height: 34)
                                        .background(
                                            isSelected ? LinearUI.hoverFill(scheme) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous)
                                                .stroke(isSelected ? LinearUI.hairline(scheme) : Color.clear, lineWidth: 1)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(item.id)
                                    .onHover { hovering in
                                        if hovering { selectedIndex = idx }
                                    }
                                }
                            }
                            .padding(6)
                        }
                        .frame(maxHeight: 280)
                        .onChange(of: selectedIndex) { _, newIdx in
                            let current = filteredActions
                            if newIdx >= 0, newIdx < current.count {
                                proxy.scrollTo(current[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }

                Rectangle()
                    .fill(LinearUI.hairline(scheme))
                    .frame(height: 1)

                HStack(spacing: 12) {
                    hintPair(keys: "↑↓", label: "navigate")
                    hintPair(keys: "↵", label: "run")
                    hintPair(keys: "⌘1–6", label: "sections")
                    Spacer()
                    hintPair(keys: "⌃⌘S", label: "sidebar")
                }
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(LinearUI.chromeBg(scheme))
            }
            .frame(width: 460)
            .background(LinearUI.cardBg(scheme), in: RoundedRectangle(cornerRadius: LinearUI.cardRadius + 1, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LinearUI.cardRadius + 1, style: .continuous)
                    .stroke(LinearUI.controlBorder(scheme), lineWidth: 1)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.55 : 0.16), radius: 18, x: 0, y: 10)
            .padding(.top, 58)
        }
        .onAppear {
            selectedIndex = 0
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.upArrow) {
            let count = filteredActions.count
            if count > 0 { selectedIndex = (selectedIndex - 1 + count) % count }
            return .handled
        }
        .onKeyPress(.downArrow) {
            let count = filteredActions.count
            if count > 0 { selectedIndex = (selectedIndex + 1) % count }
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private func hintPair(keys: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(label)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
    }

    private func executeSelected() {
        let matches = filteredActions
        guard !matches.isEmpty else { return }
        let idx = min(max(0, selectedIndex), matches.count - 1)
        run(matches[idx])
    }

    private func run(_ item: CommandPaletteAction) {
        dismiss()
        item.perform()
    }

    private func dismiss() {
        vm.isCommandPalettePresented = false
    }
}
