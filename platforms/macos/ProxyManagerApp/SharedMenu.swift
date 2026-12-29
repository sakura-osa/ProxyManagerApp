import AppKit
import SwiftUI

// MARK: - Shared chrome (tray panel + floating NSMenu)

/// Layout constants shared by tray profile popover and floating AppKit profile submenu.
enum ProxyMenuChrome {
    static let submenuMinWidth: CGFloat = 180
    static let submenuMaxWidth: CGFloat = 280
    static let rowHorizontalPad: CGFloat = 12
    static let rowVerticalPad: CGFloat = 5
    static let checkColumnWidth: CGFloat = 16
    static let rowHeight: CGFloat = 22
    static var checkmarkIdle: Color { Color.primary }
}

// MARK: - Model

/// One enabled proxy profile as shown in menus.
struct SharedMenuProfile: Identifiable, Equatable {
    let id: String
    let title: String
    let checked: Bool
}

struct SharedMenuProfileSection: Equatable {
    let title: String
    let profiles: [SharedMenuProfile]
}

/// Snapshot of menu content derived from app state.
/// Tray and floating both read this so labels, checks, and sections stay in sync.
struct SharedMenuModel: Equatable {
    var profileSections: [SharedMenuProfileSection]
    var proxyOn: Bool
    var privacyTitle: String
    var privacyAbnormal: Bool
    var activeSummary: String

    /// Profile submenu width: longest title + trailing check column + padding.
    var profileSubmenuWidth: CGFloat {
        let font = NSFont.menuFont(ofSize: 0)
        let titles = profileSections.flatMap(\.profiles).map(\.title)
        let maxTitle = titles
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 80
        let w = maxTitle + ProxyMenuChrome.checkColumnWidth + ProxyMenuChrome.rowHorizontalPad * 2 + 16
        return min(max(w, ProxyMenuChrome.submenuMinWidth), ProxyMenuChrome.submenuMaxWidth)
    }

    @MainActor
    static func build(manager: ProxyManager) -> SharedMenuModel {
        build(manager: manager, privacy: .shared)
    }

    @MainActor
    static func build(
        manager: ProxyManager,
        privacy: PrivacyCheckHistoryStore
    ) -> SharedMenuModel {
        let pac = manager.profiles.filter { $0.kind == .pac && $0.enabled }
        let manual = manager.profiles.filter { $0.kind == .manual && $0.enabled }

        func title(for profile: ProxyProfile) -> String {
            let name = manager.localizedName(for: profile)
            return profile.kind == .manual
                ? "\(name) (\(L10n.t("type_manual")))"
                : name
        }

        func section(_ header: String, _ list: [ProxyProfile]) -> SharedMenuProfileSection? {
            guard !list.isEmpty else { return nil }
            return SharedMenuProfileSection(
                title: header,
                profiles: list.map {
                    SharedMenuProfile(
                        id: $0.id,
                        title: title(for: $0),
                        checked: manager.activePreset == $0.id
                    )
                }
            )
        }

        var sections: [SharedMenuProfileSection] = []
        if let s = section(L10n.t("section_auto"), pac) { sections.append(s) }
        if let s = section(L10n.t("section_manual"), manual) { sections.append(s) }

        let abnormal: Bool = {
            let r = privacy.latestOverallResult
            return r == "failed" || r == "error"
        }()

        let privacyTitle: String = {
            if abnormal {
                return "⚠️ \(L10n.t("privacy_status")): \(privacy.aggregateStatus)"
            }
            return "\(L10n.t("privacy_status")): \(privacy.aggregateStatus)"
        }()

        return SharedMenuModel(
            profileSections: sections,
            proxyOn: manager.activePreset != "none" || manager.externalProxy != nil,
            privacyTitle: privacyTitle,
            privacyAbnormal: abnormal,
            activeSummary: manager.activeSummary
        )
    }
}

// MARK: - Actions (single implementation for tray + floating)

@MainActor
enum SharedMenuAction {
    case applyProfile(String)
    case toggleProxy
    case openProxyDetails
    case openPrivacy
    case runDnsCheck
    case openWebRTC
    case checkUpdate
    case openSettings
    case hideFloating
}

@MainActor
enum SharedMenuActions {
    static func perform(_ action: SharedMenuAction, manager: ProxyManager) {
        switch action {
        case .applyProfile(let id):
            manager.applyProfile(id: id)

        case .toggleProxy:
            manager.toggleProxy()

        case .openProxyDetails:
            NSApp.activate(ignoringOtherApps: true)
            bringMainWindow()
            NotificationCenter.default.post(
                name: .openSettingsTab,
                object: nil,
                userInfo: ["tab": "status"]
            )

        case .openPrivacy:
            NSApp.activate(ignoringOtherApps: true)
            bringMainWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NotificationCenter.default.post(
                    name: .openSettingsTab,
                    object: nil,
                    userInfo: ["tab": "dnsleak"]
                )
            }

        case .runDnsCheck:
            let proxyActive = manager.activePreset != "none" || manager.externalProxy != nil
            if proxyActive {
                NSApp.activate(ignoringOtherApps: true)
                var brought = false
                for w in NSApp.windows
                    where w.identifier?.rawValue == "dnsleakcheck" || w.title == "DNS Leak Check" {
                    w.makeKeyAndOrderFront(nil)
                    brought = true
                    break
                }
                if !brought {
                    NotificationCenter.default.post(name: .showDNSLeakCheckSheet, object: nil)
                }
            } else {
                DnsLeakChecker.runFromTray(proxyActive: false)
            }

        case .openWebRTC:
            AppSettings.shared.openWebRTCTest()

        case .checkUpdate:
            MenuActions.checkForUpdates()

        case .openSettings:
            NSApp.activate(ignoringOtherApps: true)
            bringMainWindow()

        case .hideFloating:
            AppSettings.shared.showFloatingWindow = false
        }
    }

    private static func bringMainWindow() {
        for w in NSApp.windows where w.identifier?.rawValue == "main" {
            w.makeKeyAndOrderFront(nil)
            return
        }
        // Settings window may not exist yet; tab notification still helps once it opens.
        NotificationCenter.default.post(
            name: .openSettingsTab,
            object: nil,
            userInfo: ["tab": "general", "open": true]
        )
    }
}

// MARK: - AppKit menu (floating context menu)

@MainActor
enum SharedNSMenu {
    /// Floating window context menu — subset of tray, same profile row layout.
    static func buildFloating(manager: ProxyManager) -> NSMenu {
        let model = SharedMenuModel.build(manager: manager)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let target = SharedNSMenuTarget(manager: manager)
        objc_setAssociatedObject(
            menu,
            &SharedNSMenuTarget.assocKey,
            target,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )

        if !model.profileSections.isEmpty {
            let root = NSMenuItem(title: L10n.t("proxy_profiles"), action: nil, keyEquivalent: "")
            root.submenu = buildProfileSubmenu(model: model, target: target)
            menu.addItem(root)
            menu.addItem(.separator())
        }

        add(
            menu,
            title: L10n.t(model.proxyOn ? "turn_off_system_proxy" : "turn_on_system_proxy"),
            action: #selector(SharedNSMenuTarget.toggleProxy(_:)),
            target: target
        )
        menu.addItem(.separator())

        add(menu, title: model.privacyTitle, action: #selector(SharedNSMenuTarget.openPrivacy(_:)), target: target)
        menu.addItem(.separator())

        add(menu, title: L10n.t("run_dns_test"), action: #selector(SharedNSMenuTarget.runDnsCheck(_:)), target: target)
        add(menu, title: L10n.t("webrtc_menu"), action: #selector(SharedNSMenuTarget.openWebRTC(_:)), target: target)
        menu.addItem(.separator())

        add(menu, title: L10n.t("check_update"), action: #selector(SharedNSMenuTarget.checkUpdate(_:)), target: target)
        add(menu, title: L10n.t("settings"), action: #selector(SharedNSMenuTarget.openSettings(_:)), target: target)
        menu.addItem(.separator())

        add(menu, title: L10n.t("floating_hide"), action: #selector(SharedNSMenuTarget.hideFloating(_:)), target: target)

        return menu
    }

    private static func buildProfileSubmenu(
        model: SharedMenuModel,
        target: SharedNSMenuTarget
    ) -> NSMenu {
        let sub = NSMenu()
        sub.autoenablesItems = false
        let width = model.profileSubmenuWidth

        for (index, section) in model.profileSections.enumerated() {
            if index > 0 { sub.addItem(.separator()) }
            let header = NSMenuItem(title: section.title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            sub.addItem(header)
            for profile in section.profiles {
                let item = NSMenuItem(
                    title: "",
                    action: #selector(SharedNSMenuTarget.applyProfile(_:)),
                    keyEquivalent: ""
                )
                item.target = target
                item.representedObject = profile.id
                item.view = SharedProfileMenuItemView(
                    title: profile.title,
                    checked: profile.checked,
                    width: width
                )
                sub.addItem(item)
            }
        }
        return sub
    }

    private static func add(
        _ menu: NSMenu,
        title: String,
        action: Selector,
        target: SharedNSMenuTarget
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        menu.addItem(item)
    }
}

@MainActor
final class SharedNSMenuTarget: NSObject {
    static var assocKey: UInt8 = 0
    weak var manager: ProxyManager?

    init(manager: ProxyManager) {
        self.manager = manager
    }

    @objc func applyProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let manager else { return }
        SharedMenuActions.perform(.applyProfile(id), manager: manager)
    }

    @objc func toggleProxy(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.toggleProxy, manager: manager)
    }

    @objc func openPrivacy(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openPrivacy, manager: manager)
    }

    @objc func runDnsCheck(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.runDnsCheck, manager: manager)
    }

    @objc func openWebRTC(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openWebRTC, manager: manager)
    }

    @objc func checkUpdate(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.checkUpdate, manager: manager)
    }

    @objc func openSettings(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openSettings, manager: manager)
    }

    @objc func hideFloating(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.hideFloating, manager: manager)
    }
}

// MARK: - Shared profile row (AppKit) — floating NSMenuItem.view

/// Title leading, checkmark on the far trailing edge. Used by floating context submenu.
final class SharedProfileMenuItemView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let checkView = NSImageView()
    private let rowWidth: CGFloat

    init(title: String, checked: Bool, width: CGFloat) {
        self.rowWidth = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: ProxyMenuChrome.rowHeight))
        wantsLayer = true

        titleLabel.stringValue = title
        titleLabel.isEditable = false
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.font = NSFont.menuFont(ofSize: 0)
        titleLabel.textColor = .labelColor
        addSubview(titleLabel)

        let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        checkView.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        checkView.contentTintColor = .labelColor
        checkView.imageScaling = .scaleProportionallyUpOrDown
        checkView.isHidden = !checked
        addSubview(checkView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: rowWidth, height: ProxyMenuChrome.rowHeight)
    }

    override func layout() {
        super.layout()
        let hPad = ProxyMenuChrome.rowHorizontalPad
        let checkW = ProxyMenuChrome.checkColumnWidth
        let h = bounds.height
        if abs(bounds.width - rowWidth) > 0.5 {
            setFrameSize(NSSize(width: rowWidth, height: max(h, ProxyMenuChrome.rowHeight)))
        }
        let w = max(bounds.width, rowWidth)
        titleLabel.frame = NSRect(
            x: hPad,
            y: 2,
            width: max(0, w - hPad * 2 - checkW - 4),
            height: max(h - 4, 16)
        )
        checkView.frame = NSRect(
            x: w - hPad - checkW,
            y: (h - checkW) / 2,
            width: checkW,
            height: checkW
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        if enclosingMenuItem?.isHighlighted == true {
            NSColor.selectedContentBackgroundColor.setFill()
            bounds.fill()
            titleLabel.textColor = .selectedMenuItemTextColor
            checkView.contentTintColor = .selectedMenuItemTextColor
        } else {
            titleLabel.textColor = .labelColor
            checkView.contentTintColor = .labelColor
        }
        super.draw(dirtyRect)
    }
}

// MARK: - Shared profile row (SwiftUI) — tray popover

/// Same layout contract as `SharedProfileMenuItemView`: name leading, check trailing.
struct SharedProfileMenuRow: View {
    let title: String
    let checked: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Text(title)
                    .foregroundStyle(hovering ? Color(nsColor: .selectedMenuItemTextColor) : Color.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark")
                    .font(.body.weight(.medium))
                    .foregroundStyle(
                        hovering
                            ? Color(nsColor: .selectedMenuItemTextColor)
                            : ProxyMenuChrome.checkmarkIdle
                    )
                    .opacity(checked ? 1 : 0)
                    .frame(width: ProxyMenuChrome.checkColumnWidth, alignment: .trailing)
            }
            .padding(.horizontal, ProxyMenuChrome.rowHorizontalPad)
            .padding(.vertical, ProxyMenuChrome.rowVerticalPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(hovering ? Color(nsColor: .controlAccentColor) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Tray cascading profile panel driven by `SharedMenuModel`.
struct SharedProfileSubmenuPanel: View {
    let model: SharedMenuModel
    let onSelect: (String) -> Void
    let onHoverChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(model.profileSections.enumerated()), id: \.offset) { index, section in
                if index > 0 {
                    Divider().padding(.vertical, 4)
                }
                Text(section.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, ProxyMenuChrome.rowHorizontalPad)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                ForEach(section.profiles) { profile in
                    SharedProfileMenuRow(
                        title: profile.title,
                        checked: profile.checked,
                        action: { onSelect(profile.id) }
                    )
                }
            }
        }
        .padding(.vertical, 4)
        .frame(width: model.profileSubmenuWidth, alignment: .leading)
        .onHover(perform: onHoverChange)
    }
}
