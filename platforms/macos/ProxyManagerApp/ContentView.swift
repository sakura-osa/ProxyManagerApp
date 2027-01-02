import SwiftUI
import AppKit

private enum SettingsChildSheet: String, Identifiable {
    case about
    case privacyHistory
    case dnsLeakCheck
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject var manager: ProxyManager
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var settings = AppSettings.shared
    /// Resolve the initial tab synchronously so the first frame is already the target
    /// (proxy details → status, privacy → dnsleak) with no intermediate default-tab flash.
    @State private var selectedTab: String = ContentView.resolveInitialTab()
    @State private var activeChildSheet: SettingsChildSheet?
    /// Drives keyboard focus into the newly selected tab content after a tab change.
    @FocusState private var tabContentFocused: Bool

    private static let tabOrder = ["proxies", "bypass", "status", "dnsleak", "general"]

    /// Prefer a pending deep-link tab, otherwise the user default; never leave "proxies" as a visible intermediate.
    private static func resolveInitialTab() -> String {
        if let requested = MainWindowBridge.pendingTab, tabOrder.contains(requested) {
            MainWindowBridge.pendingTab = nil
            return requested
        }
        let pref = AppSettings.shared.defaultTab
        if tabOrder.contains(pref) { return pref }
        return "proxies"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                settingsTab("proxies", title: L10n.t("tab_proxies"), icon: "network")
                    .keyboardShortcut("1", modifiers: .command)
                settingsTab("bypass", title: L10n.t("tab_bypass"), icon: "shield")
                    .keyboardShortcut("2", modifiers: .command)
                settingsTab("status", title: L10n.t("tab_status"), icon: "list.bullet.rectangle")
                    .keyboardShortcut("3", modifiers: .command)
                settingsTab("dnsleak", title: L10n.t("tab_dnsleak"), icon: "dot.radiowaves.left.and.right")
                    .keyboardShortcut("4", modifiers: .command)
                settingsTab("general", title: L10n.t("tab_general"), icon: "gearshape")
                    .keyboardShortcut("5", modifiers: .command)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            Group {
                switch selectedTab {
                case "bypass": BypassTab()
                case "status": StatusTab()
                case "dnsleak": DNSLeakTab()
                case "general": GeneralTab()
                default: ProxiesTab()
                }
            }
            // Identity keyed by tab so SwiftUI rebuilds content focus chain on switch.
            .id(selectedTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Allow the content region itself to accept focus so Tab can enter the page
            // after a tab change instead of remaining on the tab bar buttons.
            .focusable()
            .focused($tabContentFocused)
        }
        .id(settings.language)
        .frame(minWidth: 540, idealWidth: 620, minHeight: 520, idealHeight: 680)
        .environmentObject(manager)
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            // pendingTab may still be set if the window was already alive and a new open raced us.
            if let requested = MainWindowBridge.pendingTab, Self.tabOrder.contains(requested) {
                selectedTab = requested
                MainWindowBridge.pendingTab = nil
            }
            // Initial focus into content once the window is ready.
            DispatchQueue.main.async {
                tabContentFocused = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSettingsTab)) { note in
            if let tab = note.userInfo?["tab"] as? String, Self.tabOrder.contains(tab) {
                selectedTab = tab
                MainWindowBridge.pendingTab = nil
            }
        }
        .onChange(of: selectedTab) { _ in
            // Defer until the new tab's views are in the hierarchy, then rebuild the
            // AppKit key-view loop so Tab cycles content controls (not only tab buttons).
            tabContentFocused = false
            DispatchQueue.main.async {
                tabContentFocused = true
                NotificationCenter.default.post(name: .settingsTabDidChange, object: selectedTab)
            }
        }
        .onChange(of: settings.language) { _ in
            Task { await manager.refreshStatus() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showAboutSheet)) { _ in
            activeChildSheet = .about
        }
        .onReceive(NotificationCenter.default.publisher(for: .showPrivacyHistorySheet)) { _ in
            activeChildSheet = .privacyHistory
        }
        .onReceive(NotificationCenter.default.publisher(for: .showDNSLeakCheckSheet)) { _ in
            activeChildSheet = .dnsLeakCheck
        }
        .sheet(item: $activeChildSheet) { sheet in
            switch sheet {
            case .about:
                AboutView(manager: manager)
                    .frame(minWidth: 420, minHeight: 400)
            case .privacyHistory:
                PrivacyCheckHistoryView()
            case .dnsLeakCheck:
                DNSLeakCheckDialogView()
            }
        }
    }

    private func settingsTab(_ id: String, title: String, icon: String) -> some View {
        Button {
            selectedTab = id
        } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(selectedTab == id ? Color.accentColor.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selectedTab == id ? Color.accentColor : Color.primary)
        .focusable()
    }
}

// MARK: - Update controls

struct UpdateControls: View {
    @ObservedObject var settings: AppSettings
    var onCheckForUpdates: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let onCheckForUpdates {
                HStack(alignment: .top, spacing: 16) {
                    updateStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 8) {
                        Button(L10n.t("check_update"), action: onCheckForUpdates)
                            .keyboardShortcut("u", modifiers: [.command, .shift])
                            .disabled(settings.isCheckingUpdate)
                            .focusable()
                        if settings.isCheckingUpdate {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
            } else {
                updateStatus
            }

            HStack(spacing: 12) {
                Spacer(minLength: 0)
                if settings.isUpdateAvailable, settings.downloadAssetURL != nil {
                    Button(L10n.t("update_install")) {
                        Task { await settings.installUpdate() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(settings.isInstallingUpdate)
                    .focusable()

                    Button(L10n.t("update_skip")) {
                        settings.skipCurrentUpdate()
                    }
                    .disabled(settings.isInstallingUpdate)
                    .focusable()
                }

                if settings.isInstallingUpdate {
                    ProgressView(L10n.t("update_downloading"))
                        .controlSize(.small)
                }

                if let url = settings.updateURL {
                    Link(L10n.t("open_release_page"), destination: url)
                        .focusable()
                }
            }

            if settings.isUpdateAvailable, !settings.releaseNotes.isEmpty {
                DisclosureGroup(L10n.t("release_notes")) {
                    ScrollView {
                        Text(settings.releaseNotes)
                            .font(.caption)
                            .textSelection(.enabled)
                            .focusable()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                }
                .focusable()
            }
        }
    }

    private var updateStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !settings.updateMessage.isEmpty {
                Text(settings.updateMessage)
                    .font(.callout)
                    .textSelection(.enabled)
                    .focusable()
            }

            Text("\(L10n.t("update_last_checked")) \(settings.lastCheckedAt?.formatted(date: .abbreviated, time: .shortened) ?? L10n.t("update_never_checked"))")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let skipped = settings.skippedVersionText {
                HStack(spacing: 8) {
                    Text("\(L10n.t("update_skipped_label")) \(skipped)")
                    Spacer(minLength: 0)
                    Button(L10n.t("update_clear_skip")) {
                        settings.clearSkippedVersion()
                    }
                    .controlSize(.small)
                    .focusable()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Proxies

struct ProxiesTab: View {
    @EnvironmentObject var manager: ProxyManager
    @State private var selectedID: String?
    @State private var editingProfile: ProxyProfile?
    @State private var profileToDelete: ProxyProfile?
    @State private var pacTestMessage = ""
    @State private var pacTestColor: Color = .secondary
    @State private var isTestingPac = false
    private var selectedProfile: ProxyProfile? { manager.profiles.first { $0.id == selectedID } }

    var body: some View {
        // Table fills remaining height; action buttons stay at the bottom.
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("profiles_help"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)

            Table(manager.profiles, selection: $selectedID) {
                TableColumn("") { (profile: ProxyProfile) in
                    Image(systemName: manager.activePreset == profile.id ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(manager.activePreset == profile.id ? .blue : .secondary)
                }.width(28)
                TableColumn(L10n.t("column_enabled")) { (profile: ProxyProfile) in
                    Toggle("", isOn: Binding(
                        get: {
                            manager.profiles.first(where: { $0.id == profile.id })?.enabled ?? true
                        },
                        set: { newValue in
                            guard var updated = manager.profiles.first(where: { $0.id == profile.id }) else { return }
                            updated.enabled = newValue
                            manager.updateProfile(updated)
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .focusable()
                }.width(70)
                TableColumn(L10n.t("column_name")) { (profile: ProxyProfile) in Text(manager.localizedName(for: profile)) }
                    .width(min: 90, ideal: 120)
                TableColumn(L10n.t("column_type")) { (profile: ProxyProfile) in
                    Text(profile.kind.title).foregroundStyle(profile.kind == .pac ? .orange : .secondary)
                }.width(65)
                TableColumn(L10n.t("column_endpoint")) { (profile: ProxyProfile) in
                    Text(profile.endpoint.isEmpty ? L10n.t("not_configured") : profile.endpoint)
                        .font(.system(.body, design: .monospaced)).lineLimit(1)
                }
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .focusable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(TableDoubleClickInstaller {
                if let selectedProfile {
                    pacTestMessage = ""
                    editingProfile = selectedProfile
                }
            })

            HStack {
                Spacer(minLength: 0)
                Button(L10n.t("apply")) {
                    if let selectedID { manager.applyProfile(id: selectedID) }
                    WindowFocus.retainSettingsWindow()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedProfile == nil || manager.isBusy)
                .focusable()
                Button(L10n.t("profile_test_pac")) {
                    Task { await testSelectedPac() }
                }
                .disabled(selectedProfile?.kind != .pac || manager.isBusy || isTestingPac)
                .focusable()
                if isTestingPac {
                    ProgressView().controlSize(.small)
                }
                Button(L10n.t("add")) { editingProfile = .make() }
                    .keyboardShortcut("n", modifiers: .command)
                    .focusable()
                Button(L10n.t("delete"), role: .destructive) {
                    profileToDelete = selectedProfile
                }
                .disabled(selectedProfile == nil)
                .keyboardShortcut(.delete, modifiers: [])
                .focusable()
                Button(L10n.t("edit")) {
                    pacTestMessage = ""
                    editingProfile = selectedProfile
                }
                .disabled(selectedProfile == nil)
                .keyboardShortcut("e", modifiers: .command)
                .focusable()
                Button(L10n.t("move_up")) {
                    if let id = selectedID { manager.moveProfile(id: id, offset: -1) }
                }
                .disabled(selectedProfile == nil || manager.profiles.first?.id == selectedID)
                .focusable()
                Button(L10n.t("move_down")) {
                    if let id = selectedID { manager.moveProfile(id: id, offset: 1) }
                }
                .disabled(selectedProfile == nil || manager.profiles.last?.id == selectedID)
                .focusable()
                Button(L10n.t("duplicate")) {
                    if let id = selectedID, let copy = manager.duplicateProfile(id: id) {
                        selectedID = copy.id
                    }
                }
                .disabled(selectedProfile == nil)
                .keyboardShortcut("d", modifiers: .command)
                .focusable()
            }

            if !pacTestMessage.isEmpty {
                Text(pacTestMessage)
                    .font(.caption)
                    .foregroundStyle(pacTestColor)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if manager.isBusy {
                Label(L10n.t("proxy_change_in_progress"), systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Spacer(minLength: 0)
                Button(manager.activePreset == "none" ? L10n.t("enable_proxy") : L10n.t("turn_off_system_proxy")) {
                    if manager.activePreset == "none" {
                        if let profile = selectedProfile ?? manager.lastAppliedProfile {
                            manager.applyProfile(id: profile.id)
                        }
                    } else {
                        manager.unsetAll()
                    }
                    WindowFocus.retainSettingsWindow()
                }
                .buttonStyle(.borderedProminent)
                .disabled(manager.isBusy ||
                          (manager.activePreset == "none" && selectedProfile == nil && manager.lastAppliedProfile == nil))
                .focusable()
            }

            if !manager.proxyChangeMessage.isEmpty {
                Text(manager.proxyChangeMessage)
                    .font(.caption)
                    .foregroundStyle(manager.proxyChangeFailed ? Color.red : Color.secondary)
                    .textSelection(.enabled)
                    .focusable()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $editingProfile) { profile in
            ProxyProfileEditor(profile: profile) { updated in
                if manager.profiles.contains(where: { $0.id == updated.id }) {
                    manager.updateProfile(updated)
                } else {
                    manager.addProfile(updated)
                }
                selectedID = updated.id
            }
        }
        .confirmationDialog(
            L10n.t("delete_profile_confirmation"),
            isPresented: Binding(
                get: { profileToDelete != nil },
                set: { if !$0 { profileToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.t("delete"), role: .destructive) {
                guard let profileToDelete else { return }
                manager.deleteProfile(id: profileToDelete.id)
                if selectedID == profileToDelete.id { selectedID = nil }
                self.profileToDelete = nil
            }
            .focusable()
            Button(L10n.t("cancel"), role: .cancel) {
                profileToDelete = nil
            }
            .keyboardShortcut(.cancelAction)
            .focusable()
        }
        .onAppear {
            if manager.activePreset != "none" { selectedID = manager.activePreset }
        }
        .onChange(of: selectedID) { _ in pacTestMessage = "" }
    }

    @MainActor
    private func testSelectedPac() async {
        guard let profile = selectedProfile, profile.kind == .pac else { return }
        let testedProfileID = profile.id
        isTestingPac = true
        pacTestColor = .secondary
        pacTestMessage = L10n.t("profile_test_testing")
        let outcome = await PacTester.test(profile.endpoint)
        guard selectedID == testedProfileID else {
            isTestingPac = false
            return
        }
        pacTestMessage = outcome.message
        switch outcome {
        case .ok: pacTestColor = .green
        case .notPAC: pacTestColor = .orange
        default: pacTestColor = .red
        }
        isTestingPac = false
    }
}

private struct ProxyProfileEditor: View {
    private enum Field: Hashable {
        case name
        case endpoint
        case dnsServer
        case pacEvalURL
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State var profile: ProxyProfile
    @State private var validationError: String?
    @State private var pacTestMessage = ""
    @State private var pacTestColor: Color = .secondary
    @State private var isTestingPac = false
    @State private var automaticDnsDefault: String?
    @State private var evalURL = ""
    @State private var evalResult = ""
    @State private var evalColor: Color = .secondary
    @State private var isEvaluating = false
    let onSave: (ProxyProfile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("profile_editor_title")).font(.headline)
            Form {
                TextField(L10n.t("profile_name"), text: $profile.name)
                    .focused($focusedField, equals: .name)
                    .focusable()
                Picker(L10n.t("column_type"), selection: $profile.kind) {
                    ForEach(ProxyProfile.Kind.allCases) { kind in Text(kind.title).tag(kind) }
                }
                .focusable()
                TextField(
                    profile.kind == .manual ? L10n.t("profile_field_manual_endpoint") : L10n.t("profile_field_pac_url"),
                    text: $profile.endpoint,
                    prompt: Text(profile.kind == .manual ? "host:port" : "https://server/proxy.pac")
                )
                .font(.system(.body, design: .monospaced))
                .focused($focusedField, equals: .endpoint)
                .focusable()
                // Form leading label "DNS server"; all secondary controls sit in the trailing
                // column under the text field (hint, Use proxy host as DNS, its help).
                LabeledContent {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("", text: $profile.dnsServer)
                            .font(.system(.body, design: .monospaced))
                            .labelsHidden()
                            .focused($focusedField, equals: .dnsServer)
                            .focusable()
                        Text(L10n.t("profile_dns_optional_hint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if profile.kind == .manual {
                            Toggle(L10n.t("profile_use_proxy_host_as_dns"), isOn: Binding(
                                get: { profile.useProxyHostAsDNS },
                                set: { newValue in
                                    profile.useProxyHostAsDNS = newValue
                                    if newValue {
                                        if let host = Self.proxyHost(from: profile.endpoint) {
                                            profile.dnsServer = host
                                            automaticDnsDefault = host
                                        }
                                    } else {
                                        // Uncheck clears DNS so system DNS is left alone on apply.
                                        profile.dnsServer = ""
                                        automaticDnsDefault = nil
                                    }
                                }
                            ))
                            .focusable()
                            Text(L10n.t("profile_use_proxy_host_as_dns_help"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(L10n.t("profile_dns_optional"))
                }
            }
            if profile.kind == .pac {
                HStack(spacing: 8) {
                    if !pacTestMessage.isEmpty {
                        Text(pacTestMessage)
                            .font(.caption)
                            .foregroundStyle(pacTestColor)
                    }
                    Spacer(minLength: 0)
                    Button(L10n.t("profile_test_pac")) {
                        Task { await testPac() }
                    }
                    .disabled(isTestingPac)
                    .focusable()
                    if isTestingPac {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("pac_eval_section"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(L10n.t("pac_eval_url_placeholder"), text: $evalURL)
                        .font(.system(.body, design: .monospaced))
                        .focused($focusedField, equals: .pacEvalURL)
                        .onSubmit { Task { await evaluateURL() } }
                        .focusable()
                    HStack(alignment: .top) {
                        if !evalResult.isEmpty {
                            Text(evalResult)
                                .font(.caption)
                                .foregroundStyle(evalColor)
                                .textSelection(.enabled)
                                .focusable()
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button(L10n.t("pac_eval_button")) {
                            Task { await evaluateURL() }
                        }
                        .disabled(isEvaluating || profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .focusable()
                        if isEvaluating {
                            ProgressView().controlSize(.small)
                        }
                    }
                    Text(L10n.t("pac_eval_help"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if let problem = validationError {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button(L10n.t("cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .focusable()
                Button(L10n.t("save")) {
                    profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    profile.endpoint = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                    profile.dnsServer = profile.dnsServer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let problem = ProfileValidator.validate(profile) {
                        validationError = problem
                        return
                    }
                    validationError = nil
                    onSave(profile)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .focusable()
            }
        }
        .padding(20)
        .frame(width: 440)
        .onChange(of: profile.endpoint) { _ in
            pacTestMessage = ""
            updateDnsDefault()
        }
        .onChange(of: profile.kind) { newKind in
            if newKind == .manual {
                profile.useProxyHostAsDNS = true
            }
            updateDnsDefault()
        }
        .onChange(of: profile.dnsServer) { value in
            let dns = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let host = Self.proxyHost(from: profile.endpoint)
            // The checkbox represents an exact relationship, not whether the DNS
            // field was originally populated automatically. Keep it synchronized
            // when the user edits either field.
            profile.useProxyHostAsDNS = profile.kind == .manual && host != nil && dns == host
            automaticDnsDefault = profile.useProxyHostAsDNS ? host : nil
        }
        .onAppear {
            focusedField = .name
            updateDnsDefault()
            if profile.kind == .pac {
                if evalURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Default test URL so the dialog shows an evaluation result immediately.
                    evalURL = "https://www.google.com/"
                }
                if !profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Task { await evaluateURL() }
                }
            }
        }
        .onChange(of: profile.endpoint) { _ in
            if profile.kind == .manual, profile.useProxyHostAsDNS,
               let host = Self.proxyHost(from: profile.endpoint) {
                profile.dnsServer = host
                automaticDnsDefault = host
            }
        }
    }

    private static func proxyHost(from endpoint: String) -> String? {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.lastIndex(of: ":") else { return nil }
        let host = String(trimmed[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return host.isEmpty ? nil : host
    }

    private func updateDnsDefault() {
        guard profile.kind == .manual else {
            automaticDnsDefault = nil
            return
        }
        guard let host = Self.proxyHost(from: profile.endpoint) else {
            profile.useProxyHostAsDNS = false
            automaticDnsDefault = nil
            return
        }
        let currentDNS = profile.dnsServer.trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.useProxyHostAsDNS {
            if currentDNS.isEmpty || currentDNS == host {
                profile.dnsServer = host
                automaticDnsDefault = host
            } else {
                // A custom DNS address means the proxy-host DNS option is off.
                profile.useProxyHostAsDNS = false
                automaticDnsDefault = nil
            }
        } else {
            automaticDnsDefault = nil
        }
    }

    @MainActor
    private func testPac() async {
        isTestingPac = true
        pacTestColor = .secondary
        pacTestMessage = L10n.t("profile_test_testing")
        let outcome = await PacTester.test(profile.endpoint)
        pacTestMessage = outcome.message
        switch outcome {
        case .ok: pacTestColor = .green
        case .notPAC: pacTestColor = .orange
        default: pacTestColor = .red
        }
        isTestingPac = false
    }

    @MainActor
    private func evaluateURL() async {
        isEvaluating = true
        evalColor = .secondary
        evalResult = L10n.t("pac_eval_running")
        let outcome = await PacEvaluate.evaluate(pacURL: profile.endpoint, forURL: evalURL)
        evalResult = outcome.message
        switch outcome {
        case .result: evalColor = .green
        case .needURL, .needPAC: evalColor = .orange
        case .failed: evalColor = .red
        }
        isEvaluating = false
    }
}

// MARK: - Bypass

struct BypassTab: View {
    @EnvironmentObject var manager: ProxyManager
    @State private var newEntry = ""

    private var indexed: [IndexedDomain] {
        manager.bypassDomains.enumerated().map { IndexedDomain(index: $0.offset, domain: $0.element) }
    }

    var body: some View {
        // Table fills remaining height; add / apply controls stay at the bottom.
        VStack(alignment: .leading, spacing: 10) {
            Table(indexed) {
                TableColumn(L10n.t("domain_cidr")) { (row: IndexedDomain) in
                    Text(row.domain).font(.system(.body, design: .monospaced))
                }
                TableColumn("") { (row: IndexedDomain) in
                    Button(role: .destructive) {
                        if manager.bypassDomains.indices.contains(row.index) {
                            manager.bypassDomains.remove(at: row.index)
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.t("delete"))
                    .focusable()
                }
                .width(40)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .focusable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                TextField(L10n.t("new_domain_cidr"), text: $newEntry)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addDomain() }
                    .focusable()
                Button(L10n.t("add")) {
                    addDomain()
                }
                .keyboardShortcut("n", modifiers: .command)
                .focusable()
            }

            HStack {
                Spacer(minLength: 0)
                Button(L10n.t("apply_bypass")) {
                    manager.applyBypass()
                    WindowFocus.retainSettingsWindow()
                }
                .buttonStyle(.borderedProminent)
                .disabled(manager.isBusy)
                .focusable()
                Button(L10n.t("reset_defaults")) {
                    manager.bypassDomains = ProxyManager.defaultBypassDomains
                }
                .focusable()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func addDomain() {
        let value = newEntry.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        manager.bypassDomains.append(value)
        newEntry = ""
    }
}

private struct IndexedDomain: Identifiable {
    var id: Int { index }
    let index: Int
    let domain: String
}

// MARK: - Status

struct StatusTab: View {
    @EnvironmentObject var manager: ProxyManager

    private var autoLines: [String] {
        manager.statusLines.filter { $0.hasPrefix("[\(L10n.t("status_auto"))]") }
    }
    private var manualLines: [String] {
        manager.statusLines.filter {
            $0.hasPrefix("[http]") || $0.hasPrefix("[https]") || $0.hasPrefix("[socks]")
        }
    }
    private var otherLines: [String] {
        manager.statusLines.filter {
            $0.hasPrefix("[\(L10n.t("status_bypass"))]") ||
                $0.hasPrefix("[\(L10n.t("status_dns"))]") || $0.hasPrefix("  ")
        }
    }

    var body: some View {
        // Auto / Manual stay compact; Bypass & DNS area expands so Refresh stays at the bottom.
        VStack(spacing: 12) {
            statusSection(title: L10n.t("section_status_auto"), lines: autoLines)
            statusSection(title: L10n.t("section_status_manual"), lines: manualLines)
            statusSection(
                title: L10n.t("section_status_other"),
                lines: otherLines,
                expands: true
            )
            if !manager.lastMessage.isEmpty {
                Text(manager.lastMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
            HStack {
                Spacer(minLength: 0)
                Button(L10n.t("refresh")) {
                    Task { await manager.refreshStatus() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .focusable()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func statusSection(title: String, lines: [String], expands: Bool = false) -> some View {
        GroupBox(title) {
            if expands {
                ScrollView {
                    statusLines(lines)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                statusLines(lines)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: expands ? .infinity : nil, alignment: .top)
    }

    @ViewBuilder
    private func statusLines(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if lines.isEmpty {
                Text("—")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .focusable()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - General

struct GeneralTab: View {
    @EnvironmentObject private var manager: ProxyManager
    @Environment(\.openWindow) private var openWindow
    private var selectableLogLevels: [LogLevel] { LogLevel.allCases.filter { $0 != .off } }
    @ObservedObject private var settings = AppSettings.shared
    @State private var repoIsPrivate: Bool? = nil
    @State private var checkingRepo = false
    @State private var helperInstallationProblem = PrivilegedHelperClient.installationProblem
    @State private var isRegisteringHelper = false
    @State private var helperRegistrationError = ""
    @State private var isOpenErrorPresented = false
    @State private var openErrorTitle = ""
    @State private var openErrorMessage = ""
    @State private var showFloatingMenuPicker = false

    private var floatingMenuSummary: String {
        let set = settings.floatingMenuItemIdSet
        let defaults = Set(SharedMenuItemId.floatingDefaults)
        if set == defaults { return L10n.t("floating_menu_default") }
        if set.count == SharedMenuItemId.allCases.count { return L10n.t("floating_menu_all") }
        if set.isEmpty { return L10n.t("floating_menu_none") }
        return L10n.t("floating_menu_custom")
    }

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .focusable()

                Picker(L10n.t("default_tab"), selection: $settings.defaultTab) {
                    Text(L10n.t("tab_proxies")).tag("proxies")
                    Text(L10n.t("tab_bypass")).tag("bypass")
                    Text(L10n.t("tab_status")).tag("status")
                    Text(L10n.t("tab_dnsleak")).tag("dnsleak")
                    Text(L10n.t("tab_general")).tag("general")
                }
                .pickerStyle(.menu)
                .focusable()

                // Floating context menu = configurable subset of tray items (tray order fixed).
                LabeledContent(L10n.t("floating_menu_items")) {
                    Button {
                        showFloatingMenuPicker = true
                    } label: {
                        HStack {
                            Text(floatingMenuSummary).lineLimit(1)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.down").font(.caption)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: 220, alignment: .trailing)
                    .focusable()
                    .popover(isPresented: $showFloatingMenuPicker, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Button(L10n.t("floating_menu_default")) {
                                settings.restoreFloatingMenuItemDefaults()
                            }
                            .focusable()
                            Divider()
                            ForEach(SharedMenuItemId.allCases) { item in
                                Toggle(item.settingsLabel, isOn: Binding(
                                    get: { settings.floatingMenuItemIdSet.contains(item) },
                                    set: { _ in settings.toggleFloatingMenuItem(item) }
                                ))
                                .focusable()
                            }
                            Divider()
                            Button(L10n.t("floating_menu_all")) {
                                settings.floatingMenuItemIds = SharedMenuItemId.allCases.map(\.rawValue)
                            }
                            .focusable()
                        }
                        .padding(12)
                        .frame(minWidth: 240)
                    }
                }
                .help(L10n.t("floating_menu_items_help"))
            }

            Section {
                Toggle(L10n.t("launch_at_login"), isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.launchAtLogin = $0 }
                ))
                .focusable()
                if !settings.launchAtLoginMessage.isEmpty {
                    Text(settings.launchAtLoginMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .focusable()
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("privileged_helper_description"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(L10n.t(settings.privilegedHelperStatus.messageKey))
                        .foregroundStyle(settings.privilegedHelperStatus == .enabled ? Color.green : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if settings.privilegedHelperStatus != .enabled {
                        Text(L10n.t("privileged_helper_setup_steps"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .focusable()
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                HStack {
                    Spacer(minLength: 0)
                    if settings.privilegedHelperStatus == .approvalRequired {
                        Button(L10n.t("privileged_helper_open_settings")) {
                            PrivilegedHelperClient.openApprovalSettings()
                        }
                        .focusable()
                    } else {
                        Button(L10n.t(isRegisteringHelper ? "privileged_helper_registering" : "privileged_helper_register")) {
                            registerPrivilegedHelper()
                        }
                        .disabled(isRegisteringHelper || settings.privilegedHelperStatus == .enabled ||
                                  settings.privilegedHelperStatus == .unavailable ||
                                  helperInstallationProblem != nil)
                        .focusable()
                    }
                    if isRegisteringHelper {
                        ProgressView().controlSize(.small)
                    }
                }
                if !helperRegistrationError.isEmpty {
                    Text(helperRegistrationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .focusable()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: {
                Text(L10n.t("privileged_helper_title"))
            }

            Section {
                Toggle(L10n.t("menu_show_floating"), isOn: $settings.showFloatingWindow)
                    .focusable()
                Toggle(L10n.t("menu_always_on_top"), isOn: $settings.floatingAlwaysOnTop)
                    .disabled(!settings.showFloatingWindow)
                    .focusable()
            } header: {
                Text(L10n.t("window_section"))
            }

            // Mirrors Windows Settings → Updates structure.
            Section {
                HStack {
                    Text("\(L10n.t("current_version")): \(AppSettings.appVersion)")
                    Spacer()
                    Button(L10n.t("check_update")) {
                        Task { await settings.checkForUpdates(silent: false) }
                    }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                    .disabled(settings.isCheckingUpdate)
                    .focusable()
                    if settings.isCheckingUpdate {
                        ProgressView().controlSize(.small)
                    }
                }
                UpdateControls(settings: settings)
            } header: {
                Text(L10n.t("section_current_version"))
            }

            Section {
                Toggle(L10n.t("auto_update"), isOn: $settings.autoCheckUpdates)
                    .focusable()
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(L10n.t("auto_install_updates"), isOn: $settings.autoInstallUpdates)
                        .disabled(!settings.autoCheckUpdates)
                        .focusable()
                    Text(L10n.t("auto_install_updates_help"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if settings.autoCheckUpdates {
                    HStack {
                        Text(L10n.t("update_schedule"))
                        Spacer()
                        Picker("", selection: $settings.autoCheckInterval) {
                            ForEach(UpdateCheckInterval.allCases) { interval in
                                Text(interval.title).tag(interval)
                            }
                        }
                        .labelsHidden()
                        .frame(minWidth: 110)
                        .focusable()
                        DatePicker(
                            "",
                            selection: Binding(
                                get: {
                                    Calendar.current.date(
                                        bySettingHour: settings.autoCheckHour,
                                        minute: settings.autoCheckMinute,
                                        second: 0,
                                        of: Date()
                                    ) ?? Date()
                                },
                                set: { newDate in
                                    let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                                    settings.autoCheckHour = comps.hour ?? 9
                                    settings.autoCheckMinute = comps.minute ?? 0
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .frame(width: 90)
                        .focusable()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField(L10n.t("github_repo"), text: $settings.githubRepo)
                        .onSubmit {
                            settings.githubRepo = settings.githubRepo.trimmingCharacters(in: .whitespacesAndNewlines)
                                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            Task { await checkRepoPrivacy() }
                        }
                        .focusable()
                    Text("\(L10n.t("default_repository"))\(ReleaseContract.defaultRepository)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                }
                if repoIsPrivate != false {
                    VStack(alignment: .leading, spacing: 4) {
                        SecureField(L10n.t("github_token"), text: $settings.githubToken)
                            .focusable()
                        Text(L10n.t("github_token_help"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } header: {
                Text(L10n.t("section_automatic_updates"))
            }

            // Log level sits in the section above Support (near Open Log File).
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(L10n.t("log_level"), selection: $settings.logLevel) {
                        ForEach(selectableLogLevels, id: \.rawValue) { level in
                            Text(verbatim: level.displayName).tag(level)
                        }
                        Text(verbatim: LogLevel.off.displayName).tag(LogLevel.off)
                    }
                    .focusable()
                    Text(L10n.t("log_level_help"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                HStack {
                    Spacer(minLength: 0)
                    Button(L10n.t("open_log_file")) {
                        openLogFile()
                    }
                    .focusable()
                    Button(L10n.t("open_config_folder")) {
                        openConfigFolder()
                    }
                    .focusable()
                    Button(L10n.t("privacy_history_button")) {
                        NotificationCenter.default.post(name: .showPrivacyHistorySheet, object: nil)
                    }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .focusable()
                }
            } header: {
                Text(L10n.t("support_section"))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.automatic)
        .alert(openErrorTitle, isPresented: $isOpenErrorPresented) {
            Button(L10n.t("ok"), role: .cancel) {}
                .keyboardShortcut(.defaultAction)
                .focusable()
        } message: {
            Text(openErrorMessage)
        }
        .onAppear {
            refreshHelperStatus()
            settings.refreshLaunchAtLoginStatus()
        }
        .onChange(of: settings.privilegedHelperStatus) { status in
            if status == .enabled || status == .approvalRequired {
                helperInstallationProblem = nil
                helperRegistrationError = ""
            } else {
                refreshHelperStatus()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshHelperStatus()
            settings.refreshLaunchAtLoginStatus()
        }
        .onAppear { Task { await checkRepoPrivacy() } }
    }

    private func openLogFile() {
        AppLog.info("Opened log file from Settings")
        if !NSWorkspace.shared.open(AppLog.logFileURL) {
            let directory = AppLog.logFileURL.deletingLastPathComponent()
            let revealed = NSWorkspace.shared.selectFile(
                AppLog.logFileURL.path,
                inFileViewerRootedAtPath: directory.path
            )
            if revealed { return }
            openErrorTitle = L10n.t("logs_open_error_title")
            openErrorMessage = L10n.t("logs_open_error_message")
            isOpenErrorPresented = true
        }
    }

    private func openConfigFolder() {
        manager.saveConfigNow()
        AppLog.info("Opened config folder from Settings")
        let directoryURL = ConfigStore.dataDirectory
        if !FileManager.default.fileExists(atPath: directoryURL.path)
            || !NSWorkspace.shared.open(directoryURL) {
            openErrorTitle = L10n.t("config_folder_open_error_title")
            openErrorMessage = L10n.t("config_folder_open_error_message")
            isOpenErrorPresented = true
        }
    }

    private func registerPrivilegedHelper() {
        isRegisteringHelper = true
        helperRegistrationError = ""
        defer { isRegisteringHelper = false }
        if let problem = PrivilegedHelperClient.installationProblem {
            helperRegistrationError = problem
            return
        }
        do {
            try PrivilegedHelperClient.reregister()
            refreshHelperStatus()
            if settings.privilegedHelperStatus == .approvalRequired {
                PrivilegedHelperClient.openApprovalSettings()
            }
        } catch {
            refreshHelperStatus()
            if settings.privilegedHelperStatus == .approvalRequired {
                PrivilegedHelperClient.openApprovalSettings()
            } else if settings.privilegedHelperStatus != .enabled {
                helperRegistrationError = "\(L10n.t("privileged_helper_registration_failed"))\n\(error.localizedDescription)"
            }
        }
    }

    private func refreshHelperStatus() {
        settings.refreshPrivilegedHelperStatus()
        if settings.privilegedHelperStatus == .enabled || settings.privilegedHelperStatus == .approvalRequired {
            helperInstallationProblem = nil
            helperRegistrationError = ""
        } else {
            helperInstallationProblem = PrivilegedHelperClient.installationProblem
            if let helperInstallationProblem {
                helperRegistrationError = helperInstallationProblem
            } else if helperRegistrationError == L10n.t("privileged_helper_install_location") {
                helperRegistrationError = ""
            }
        }
    }

    private func checkRepoPrivacy() async {
        let repo = settings.githubRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        if repo.isEmpty {
            await MainActor.run { repoIsPrivate = nil }
            return
        }
        await MainActor.run { checkingRepo = true }
        defer { Task { @MainActor in checkingRepo = false } }
        // Probe GitHub API without token: public repos return 200 with private=false; private return 404.
        guard let url = URL(string: "https://api.github.com/repos/\(repo)") else {
            await MainActor.run { repoIsPrivate = nil }
            return
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("ProxyManagerApp/\(AppSettings.appVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse {
                if http.statusCode == 200 {
                    // Could parse JSON for "private", but 200 without auth implies public (or we have no token and it succeeded).
                    await MainActor.run { repoIsPrivate = false }
                } else if http.statusCode == 404 || http.statusCode == 401 || http.statusCode == 403 {
                    await MainActor.run { repoIsPrivate = true }
                } else {
                    await MainActor.run { repoIsPrivate = nil }
                }
            }
        } catch {
            await MainActor.run { repoIsPrivate = nil }
        }
    }
}


// MARK: - Table double-click (AppKit)

/// SwiftUI `Table` does not expose double-click. Install `doubleAction` on the underlying `NSTableView`.
private struct TableDoubleClickInstaller: NSViewRepresentable {
    var action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(from: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.action = action
        context.coordinator.install(from: nsView)
    }

    final class Coordinator: NSObject {
        var action: () -> Void
        private weak var tableView: NSTableView?
        private var attempts = 0

        init(action: @escaping () -> Void) {
            self.action = action
        }

        func install(from view: NSView) {
            attempts = 0
            schedule(from: view)
        }

        private func schedule(from view: NSView) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                if let table = Self.findTableView(from: view) {
                    self.tableView = table
                    table.target = self
                    table.doubleAction = #selector(self.doubleClicked(_:))
                    return
                }
                self.attempts += 1
                if self.attempts < 20 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        self.schedule(from: view)
                    }
                }
            }
        }

        @objc private func doubleClicked(_ sender: Any?) {
            action()
        }

        private static func findTableView(from view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            var current: NSView? = view.superview
            while let c = current {
                if let table = c as? NSTableView { return table }
                if let found = findTableViewDescending(c) { return found }
                current = c.superview
            }
            if let root = view.window?.contentView {
                return findTableViewDescending(root)
            }
            return nil
        }

        private static func findTableViewDescending(_ root: NSView) -> NSTableView? {
            if let table = root as? NSTableView { return table }
            for child in root.subviews {
                if let found = findTableViewDescending(child) { return found }
            }
            return nil
        }
    }
}
