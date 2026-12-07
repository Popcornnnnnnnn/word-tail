import AppKit
import SwiftUI
import WordTailCore

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var vm: SettingsViewModel

    private var showSidebar: Bool {
        vm.isStaticShowcase || !vm.isSidebarCollapsed
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if showSidebar {
                    sidebar
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Rectangle()
                        .fill(LinearUI.hairline(scheme))
                        .frame(width: 1)
                }

                VStack(spacing: 0) {
                    workstationChromeBar
                    Rectangle()
                        .fill(LinearUI.hairline(scheme))
                        .frame(height: 1)
                    detailPane
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.easeOut(duration: 0.16), value: showSidebar)

            if vm.isCommandPalettePresented && !vm.isStaticShowcase {
                CommandPaletteOverlay(vm: vm)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: vm.isCommandPalettePresented)
        .frame(
            minWidth: vm.isStaticShowcase ? 940 : 780,
            idealWidth: 940,
            maxWidth: vm.isStaticShowcase ? 940 : .infinity,
            minHeight: vm.isStaticShowcase ? 650 : 560,
            idealHeight: 650,
            maxHeight: vm.isStaticShowcase ? 650 : .infinity
        )
        .background(LinearUI.windowBg(scheme))
        .sheet(isPresented: $vm.showingMouseCalibrationSheet) {
            MouseCalibrationSheet(vm: vm)
        }
    }

    private var workstationChromeBar: some View {
        HStack(spacing: 8) {
            LinearIconButton(
                symbol: "sidebar.leading",
                helpText: showSidebar ? "Fold Sidebar (⌃⌘S or ⌘\\)" : "Unfold Sidebar (⌃⌘S or ⌘\\)"
            ) {
                vm.toggleSidebar()
            }

            HStack(spacing: 6) {
                Text("wordtail")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("/")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Text(vm.selectedSection.slug)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)

                if !showSidebar {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(vm.isTrusted ? (vm.isEnabled ? LinearUI.positive : Color.secondary) : LinearUI.warning)
                            .frame(width: 5.5, height: 5.5)
                        Text(!vm.isTrusted ? "needs-access" : (vm.isEnabled ? "active" : "paused"))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(LinearUI.subtleFill(scheme), in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(LinearUI.hairline(scheme), lineWidth: 1)
                    )
                }
            }

            Spacer(minLength: 8)

            Button {
                guard !vm.isStaticShowcase else { return }
                vm.isCommandPalettePresented = true
            } label: {
                HStack(spacing: 6) {
                    Text(">")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(LinearUI.accent)
                    Text("Commands")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    LinearKbd(label: "⌘K")
                }
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(LinearUI.subtleFill(scheme), in: RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LinearUI.controlRadius, style: .continuous)
                        .stroke(LinearUI.hairline(scheme), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Open Command Palette (⌘K)")
        }
        .padding(.leading, showSidebar ? 12 : 76)
        .padding(.trailing, 14)
        .frame(height: 34)
        .background(LinearUI.chromeBg(scheme))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer().frame(height: 34)

            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text("WordTail")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    HStack(spacing: 4) {
                        Circle()
                            .fill(vm.isTrusted ? (vm.isEnabled ? LinearUI.positive : Color.secondary) : LinearUI.warning)
                            .frame(width: 5.5, height: 5.5)
                        Text(!vm.isTrusted ? "Needs Access" : (vm.isEnabled ? "Active" : "Paused"))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            VStack(spacing: 2) {
                ForEach(SettingsSection.allCases) { section in
                    SidebarRow(
                        title: section.rawValue,
                        symbol: section.symbol,
                        isSelected: vm.selectedSection == section,
                        shortcutHint: section.shortcutLabel
                    ) {
                        vm.selectSection(section)
                    }
                }
            }
            .padding(.horizontal, 7)

            Spacer()

            if !vm.isTrusted {
                Button {
                    vm.openAccessibilitySettings()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Grant Access")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(LinearUI.warning, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            } else if !vm.hasScreenCapturePermission {
                Button {
                    vm.requestScreenCapturePermissionAndOpenSettings()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Enable Auto-Align")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(LinearUI.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .help("Grant Screen Recording permission for automatic per-line sub-pixel alignment")
            }

            Rectangle()
                .fill(LinearUI.hairline(scheme))
                .frame(height: 1)

            HStack {
                Text("Enabled")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                LinearSwitch(isOn: $vm.isEnabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(width: 176)
        .background(LinearUI.sidebarBg(scheme))
    }

    @ViewBuilder
    private var detailPane: some View {
        let content = VStack(alignment: .leading, spacing: 20) {
            if let release = vm.availableRelease {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LinearUI.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("WordTail v\(release.version) is available")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(vm.isInstallingUpdate ? "Downloading, verifying signature & restarting…" : "Signed update ready to download and restart automatically.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        vm.reviewAvailableUpdateClicked()
                    } label: {
                        Text(vm.isInstallingUpdate ? "Updating…" : "Review Update…")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .frame(height: 26)
                            .background(LinearUI.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.isInstallingUpdate)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(LinearUI.accent.opacity(scheme == .dark ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(LinearUI.accent.opacity(0.32), lineWidth: 1)
                )
            }

            switch vm.selectedSection {
            case .keyStats:
                KeyStatsSettingsView(vm: vm)
            case .appStats:
                AppStatsSettingsView(vm: vm)
            case .insights:
                InsightsSettingsView(vm: vm)
            case .dictionary:
                DictionarySettingsView(vm: vm)
            case .preferences:
                PreferencesSettingsView(vm: vm)
            case .pro:
                ProSettingsView(
                    state: $vm.proUI,
                    callbacks: vm.proCallbacks,
                    isStaticShowcase: vm.isStaticShowcase
                )
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, vm.selectedSection == .appStats ? 10 : 20)

        if vm.isStaticShowcase {
            Color.clear
                .overlay(alignment: .topLeading) {
                    content
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        } else if vm.selectedSection == .appStats {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollEdgeFadeContainer(showsIndicators: false, topFadeHeight: 12, bottomFadeHeight: 20) {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    private var viewModel: SettingsViewModel!
    private var keyMonitor: Any?

    init(
        engine: TypingEngine,
        historyStore: UserHistoryStore,
        habitTracker: TypingHabitTracker,
        autoUpdater: AutoUpdateManager,
        currentApp: (name: String, bundleID: String)?,
        onStateChange: @escaping () -> Void
    ) {
        super.init(window: nil)
        self.viewModel = SettingsViewModel(
            engine: engine,
            historyStore: historyStore,
            habitTracker: habitTracker,
            autoUpdater: autoUpdater,
            currentApp: currentApp,
            onStateChange: onStateChange
        )
        let hostingController = NSHostingController(rootView: SettingsView(vm: viewModel))
        let window = NSWindow(contentViewController: hostingController)
        window.title = "WordTail"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 940, height: 650))
        window.minSize = NSSize(width: 780, height: 560)
        window.level = .normal
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.viewModel.refreshUpdateAndSyncStatus()
            }
        }
        installKeyboardShortcuts()
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    private func installKeyboardShortcuts() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let keyCode = event.keyCode
            let consumed = MainActor.assumeIsolated {
                guard let window = self.window, window.isKeyWindow else { return false }
                return self.handleKeyDown(flags: flags, chars: chars, keyCode: keyCode, in: window)
            }
            return consumed ? nil : event
        }
    }

    private func handleKeyDown(flags: NSEvent.ModifierFlags, chars: String, keyCode: UInt16, in window: NSWindow) -> Bool {
        // ⌘K: Toggle Command Palette
        if flags == .command && chars == "k" {
            viewModel.isCommandPalettePresented.toggle()
            return true
        }

        // ⌃⌘S or ⌘\: Fold / Unfold Sidebar
        if (flags == [.command, .control] && chars == "s") || (flags == .command && chars == "\\") {
            viewModel.toggleSidebar()
            return true
        }

        // ⌘1...⌘6: Jump directly to settings sections
        if flags == .command, let digit = Int(chars), digit >= 1, digit <= SettingsSection.allCases.count {
            viewModel.isCommandPalettePresented = false
            viewModel.selectSection(SettingsSection.allCases[digit - 1])
            return true
        }

        // Escape dismisses command palette
        if keyCode == 53 && viewModel.isCommandPalettePresented {
            viewModel.isCommandPalettePresented = false
            return true
        }

        // Bare [ and ] step KeyStats day when not typing in a text field
        if flags.isEmpty,
           !viewModel.isCommandPalettePresented,
           viewModel.selectedSection == .keyStats,
           viewModel.keyStatsRange == .today,
           !(window.firstResponder is NSTextView) {
            if chars == "[" {
                if viewModel.canStepStatsDateBackward { viewModel.stepStatsDate(byDays: -1) }
                return true
            }
            if chars == "]" {
                if viewModel.canStepStatsDateForward { viewModel.stepStatsDate(byDays: 1) }
                return true
            }
        }

        return false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(
        for currentApp: (name: String, bundleID: String)?,
        selectSection: SettingsSection? = nil,
        keyStatsRange: StatsTimeRange? = nil
    ) {
        viewModel.refresh(currentApp: currentApp)
        if let selectSection {
            viewModel.selectedSection = selectSection
        }
        if let keyStatsRange, viewModel.keyStatsRange != keyStatsRange {
            viewModel.keyStatsRange = keyStatsRange
        }
        showWindow(nil)
        window?.level = .normal
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refreshUpdateAndSyncStatus() {
        viewModel.refreshUpdateAndSyncStatus()
    }

    func refreshVisualAlignmentStatus() {
        viewModel.refreshVisualAlignmentStatus()
    }
}
