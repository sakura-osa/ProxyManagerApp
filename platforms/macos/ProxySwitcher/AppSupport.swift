import Foundation
import ServiceManagement
import AppKit
import Security
import UserNotifications

// MARK: - Language / L10n

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁體中文"
        case .japanese: return "日本語"
        }
    }
}

enum L10n {
    /// Safe from any context: reads language from UserDefaults (same key AppSettings writes).
    private static var lang: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: "language") ?? AppLanguage.english.rawValue
        return AppLanguage(rawValue: raw) ?? .english
    }

    static func t(_ key: String) -> String {
        let language = lang
        return strings[key]?[language] ?? strings[key]?[.english] ?? key
    }

    /// Localized format string with `%@` / `%d` placeholders (word order can differ per language).
    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), arguments: args)
    }

    // key -> [language: text]
    private static let strings: [String: [AppLanguage: String]] = [
        "app_name": [
            .english: AppBrand.name,
            .simplifiedChinese: AppBrand.name,
            .traditionalChinese: AppBrand.name
        ],
        "menu_proxy_details": [
            .english: "Proxy Details…",
            .simplifiedChinese: "代理详情…",
            .traditionalChinese: "代理詳情…",
            .japanese: "プロキシ詳細…"
        ],
        "turn_on_format": [
            .english: "Turn On “%@”",
            .simplifiedChinese: "启用“%@”",
            .traditionalChinese: "啟用「%@」",
            .japanese: "「%@」をオンにする"
        ],
        "proxy_error_apply_failed": [
            .english: "Could not apply proxy settings.",
            .simplifiedChinese: "无法应用代理设置。",
            .traditionalChinese: "無法套用代理設定。",
            .japanese: "プロキシ設定を適用できませんでした。"
        ],
        "proxy_error_cancelled": [
            .english: "Administrator authorization was cancelled. Nothing was changed.",
            .simplifiedChinese: "已取消管理员授权，未做任何更改。",
            .traditionalChinese: "已取消管理員授權，未做任何變更。",
            .japanese: "管理者承認がキャンセルされました。変更はありません。"
        ],
        "status_dns_automatic": [
            .english: "(automatic)",
            .simplifiedChinese: "（自动）",
            .traditionalChinese: "（自動）",
            .japanese: "（自動）"
        ],
        "update_last_checked": [
            .english: "Last checked:",
            .simplifiedChinese: "最近检查时间：",
            .traditionalChinese: "最近檢查時間：",
            .japanese: "最終確認:"
        ],
        "update_never_checked": [
            .english: "never",
            .simplifiedChinese: "从未",
            .traditionalChinese: "從未",
            .japanese: "なし"
        ],
        "update_skipped_label": [
            .english: "Skipped version:",
            .simplifiedChinese: "忽略更新版本：",
            .traditionalChinese: "略過的版本：",
            .japanese: "スキップしたバージョン:"
        ],
        "update_clear_skip": [
            .english: "Clear Skipped Version",
            .simplifiedChinese: "清空跳过的版本",
            .traditionalChinese: "清除略過的版本",
            .japanese: "スキップしたバージョンをクリア"
        ],
        "update_skip_cleared": [
            .english: "Skipped version cleared.",
            .simplifiedChinese: "已清空跳过的版本。",
            .traditionalChinese: "已清除略過的版本。",
            .japanese: "スキップしたバージョンをクリアしました。"
        ],
        "profile_test_pac": [
            .english: "Test PAC URL",
            .simplifiedChinese: "测试 PAC 地址",
            .traditionalChinese: "測試 PAC 位址",
            .japanese: "PAC URL をテスト"
        ],
        "profile_test_testing": [
            .english: "Testing…",
            .simplifiedChinese: "正在测试…",
            .traditionalChinese: "正在測試…",
            .japanese: "テスト中…"
        ],
        "profile_test_need_url": [
            .english: "Enter an absolute http(s) URL first.",
            .simplifiedChinese: "请先输入完整的 http(s) 地址。",
            .traditionalChinese: "請先輸入完整的 http(s) 位址。",
            .japanese: "まず絶対 http(s) URL を入力してください。"
        ],
        "profile_test_http": [
            .english: "Server answered HTTP %d.",
            .simplifiedChinese: "服务器返回 HTTP %d。",
            .traditionalChinese: "伺服器回應 HTTP %d。",
            .japanese: "サーバーが HTTP %d を返しました。"
        ],
        "profile_test_ok": [
            .english: "OK: reachable and looks like a PAC file.",
            .simplifiedChinese: "正常：可以访问，内容像 PAC 文件。",
            .traditionalChinese: "正常：可以存取，內容像 PAC 檔案。",
            .japanese: "OK: 到達可能で PAC ファイルのようです。"
        ],
        "profile_test_not_pac": [
            .english: "Reachable, but the content does not look like a PAC file.",
            .simplifiedChinese: "可以访问，但内容不像 PAC 文件。",
            .traditionalChinese: "可以存取，但內容不像 PAC 檔案。",
            .japanese: "到達可能ですが、内容は PAC ファイルのようではありません。"
        ],
        "profile_test_failed": [
            .english: "Failed: %@",
            .simplifiedChinese: "失败：%@",
            .traditionalChinese: "失敗：%@",
            .japanese: "失敗: %@"
        ],
        "profile_test_timeout": [
            .english: "timed out",
            .simplifiedChinese: "超时",
            .traditionalChinese: "逾時",
            .japanese: "タイムアウト"
        ],
        "floating_unknown": [
            .english: "Unknown",
            .simplifiedChinese: "未知",
            .traditionalChinese: "未知",
            .japanese: "不明"
        ],
        "state_mixed": [
            .english: "PAC + manual",
            .simplifiedChinese: "混合模式",
            .traditionalChinese: "混合模式",
            .japanese: "混在"
        ],
        "state_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动代理",
            .traditionalChinese: "手動代理",
            .japanese: "手動"
        ],
        "floating_hide": [
            .english: "Hide Floating Window",
            .simplifiedChinese: "隐藏浮动窗口",
            .traditionalChinese: "隱藏浮動視窗",
            .japanese: "フローティングを非表示"
        ],
        "menu_show_floating": [
            .english: "Show Floating Window",
            .simplifiedChinese: "显示浮动窗口",
            .traditionalChinese: "顯示浮動視窗",
            .japanese: "フローティングウィンドウを表示"
        ],
        "menu_always_on_top": [
            .english: "Always On Top",
            .simplifiedChinese: "始终置顶",
            .traditionalChinese: "永遠置頂",
            .japanese: "常に最前面"
        ],
        "tab_proxies": [
            .english: "Proxies",
            .simplifiedChinese: "代理",
            .traditionalChinese: "代理",
            .japanese: "プロキシ"
        ],
        "tab_endpoints": [
            .english: "Endpoints",
            .simplifiedChinese: "节点",
            .traditionalChinese: "節點",
            .japanese: "エンドポイント"
        ],
        "tab_bypass": [
            .english: "Bypass",
            .simplifiedChinese: "旁路",
            .traditionalChinese: "旁路",
            .japanese: "バイパス"
        ],
        "tab_status": [
            .english: "Status",
            .simplifiedChinese: "状态",
            .traditionalChinese: "狀態",
            .japanese: "状態"
        ],
        "tab_general": [
            .english: "General",
            .simplifiedChinese: "通用",
            .traditionalChinese: "一般",
            .japanese: "一般"
        ],
        "tab_dnsleak": [
            .english: "DNS Leak",
            .simplifiedChinese: "DNS 泄漏",
            .traditionalChinese: "DNS 洩漏",
            .japanese: "DNS リーク"
        ],
        "default_tab": [
            .english: "Default Settings tab",
            .simplifiedChinese: "默认设置页",
            .traditionalChinese: "預設設定頁",
            .japanese: "デフォルト設定タブ"
        ],
        "dns_blacklist": [
            .english: "Blacklist countries (leak if listed)",
            .simplifiedChinese: "黑名单国家/地区（出现则判定泄漏）",
            .traditionalChinese: "黑名單國家/地區（出現則判定洩漏）",
            .japanese: "ブラックリストの国（リストにあればリーク）"
        ],
        "run_dns_test": [
            .english: "DNS Leak Check…",
            .simplifiedChinese: "DNS 泄漏检查…",
            .traditionalChinese: "DNS 洩漏檢查…",
            .japanese: "DNS リークチェック…"
        ],
        "open_in_browser": [
            .english: "Open in Browser",
            .simplifiedChinese: "在浏览器中打开",
            .traditionalChinese: "在瀏覽器中開啟",
            .japanese: "ブラウザーで開く"
        ],
        "dns_leak_detected": [
            .english: "Possible DNS leak — blacklisted region detected",
            .simplifiedChinese: "可能存在 DNS 泄漏 — 检测到黑名单地区",
            .traditionalChinese: "可能存在 DNS 洩漏 — 偵測到黑名單地區",
            .japanese: "DNS リークの可能性 — ブラックリスト地域を検出"
        ],
        "dns_no_leak": [
            .english: "No blacklisted region found in results",
            .simplifiedChinese: "结果中未发现黑名单地区",
            .traditionalChinese: "結果中未發現黑名單地區",
            .japanese: "結果にブラックリスト地域はありません"
        ],
        "dns_test_running": [
            .english: "Loading browserleaks DNS page…",
            .simplifiedChinese: "正在加载 browserleaks DNS 页面…",
            .traditionalChinese: "正在載入 browserleaks DNS 頁面…",
            .japanese: "browserleaks DNS ページを読み込み中…"
        ],
        "section_auto": [
            .english: "Automatic (PAC)",
            .simplifiedChinese: "自动代理 (PAC)",
            .traditionalChinese: "自動代理 (PAC)",
            .japanese: "自動 (PAC)"
        ],
        "section_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动代理",
            .traditionalChinese: "手動代理",
            .japanese: "手動"
        ],
        "apply": [
            .english: "Apply",
            .simplifiedChinese: "应用",
            .traditionalChinese: "套用",
            .japanese: "適用"
        ],
        "unset_all": [
            .english: "Unset All",
            .simplifiedChinese: "清除全部",
            .traditionalChinese: "清除全部",
            .japanese: "すべて解除"
        ],
        "unset_all_proxies": [
            .english: "Off",
            .simplifiedChinese: "关闭",
            .traditionalChinese: "關閉",
            .japanese: "Off"
        ],
        "about": [
            .english: "About…",
            .simplifiedChinese: "关于…",
            .traditionalChinese: "關於…",
            .japanese: "About…"
        ],
        "section_status_auto": [
            .english: "Automatic Proxy (PAC)",
            .simplifiedChinese: "自动代理 (PAC)",
            .traditionalChinese: "自動代理 (PAC)",
            .japanese: "Automatic Proxy (PAC)"
        ],
        "section_status_manual": [
            .english: "Manual Proxy (HTTP / HTTPS / SOCKS)",
            .simplifiedChinese: "手动代理 (HTTP / HTTPS / SOCKS)",
            .traditionalChinese: "手動代理 (HTTP / HTTPS / SOCKS)",
            .japanese: "Manual Proxy (HTTP / HTTPS / SOCKS)"
        ],
        "section_status_other": [
            .english: "Bypass & DNS",
            .simplifiedChinese: "旁路与 DNS",
            .traditionalChinese: "旁路與 DNS",
            .japanese: "Bypass & DNS"
        ],
        "dns_need_proxy": [
            .english: "No proxy is active. Set a proxy before running the DNS leak test.",
            .simplifiedChinese: "当前未启用代理。请先设置代理再进行 DNS 泄漏测试。",
            .traditionalChinese: "目前未啟用代理。請先設定代理再進行 DNS 洩漏測試。",
            .japanese: "No proxy is active. Set a proxy before running the DNS leak test."
        ],
        "unset_manual": [
            .english: "Unset Manual",
            .simplifiedChinese: "清除手动",
            .traditionalChinese: "清除手動",
            .japanese: "Unset Manual"
        ],
        "unset_pac": [
            .english: "Unset PAC",
            .simplifiedChinese: "清除 PAC",
            .traditionalChinese: "清除 PAC",
            .japanese: "Unset PAC"
        ],
        "settings": [
            .english: "Settings…",
            .simplifiedChinese: "设置…",
            .traditionalChinese: "設定…",
            .japanese: "Settings…"
        ],
        "quit": [
            .english: "Quit \(AppBrand.name)",
            .simplifiedChinese: "退出 \(AppBrand.name)",
            .traditionalChinese: "結束 \(AppBrand.name)",
            .japanese: "Quit \\(AppBrand.name)"
        ],
        "refresh": [
            .english: "Refresh Status",
            .simplifiedChinese: "刷新状态",
            .traditionalChinese: "重新整理狀態",
            .japanese: "Refresh Status"
        ],
        "language": [
            .english: "Language",
            .simplifiedChinese: "语言",
            .traditionalChinese: "語言",
            .japanese: "言語"
        ],
        "launch_at_login": [
            .english: "Start at login",
            .simplifiedChinese: "开机时启动",
            .traditionalChinese: "開機時啟動",
            .japanese: "Start at login"
        ],
        "auto_update": [
            .english: "Automatically check for updates",
            .simplifiedChinese: "自动检查更新",
            .traditionalChinese: "自動檢查更新",
            .japanese: "Automatically check for updates"
        ],
        "check_update": [
            .english: "Check for Updates…",
            .simplifiedChinese: "检查更新…",
            .traditionalChinese: "檢查更新…",
            .japanese: "Check for Updates…"
        ],
        "update_available": [
            .english: "Update available",
            .simplifiedChinese: "有可用更新",
            .traditionalChinese: "有可用更新",
            .japanese: "Update available"
        ],
        "up_to_date": [
            .english: "You’re up to date",
            .simplifiedChinese: "已是最新版本",
            .traditionalChinese: "已是最新版本",
            .japanese: "You’re up to date"
        ],
        "select_then_apply": [
            .english: "Select a proxy, then press Apply. The window stays open.",
            .simplifiedChinese: "选择代理后点击“应用”。窗口不会关闭。",
            .traditionalChinese: "選擇代理後點擊「套用」。視窗不會關閉。",
            .japanese: "Select a proxy, then press Apply. The window stays open."
        ],
        "save_config": [
            .english: "Save Config",
            .simplifiedChinese: "保存配置",
            .traditionalChinese: "儲存設定",
            .japanese: "Save Config"
        ],
        "github_repo": [
            .english: "GitHub repository (owner/name)",
            .simplifiedChinese: "GitHub 仓库 (owner/name)",
            .traditionalChinese: "GitHub 儲存庫 (owner/name)",
            .japanese: "GitHub リポジトリ"
        ],
        "github_token": [
            .english: "GitHub personal access token (private repo)",
            .simplifiedChinese: "GitHub 个人访问令牌（私有仓库）",
            .traditionalChinese: "GitHub 個人存取權杖（私有儲存庫）",
            .japanese: "GitHub トークン"
        ],
        "current_version": [
            .english: "Current version",
            .simplifiedChinese: "当前版本",
            .traditionalChinese: "目前版本",
            .japanese: "Current version"
        ],
        "no_proxy": [
            .english: "No proxy",
            .simplifiedChinese: "无代理",
            .traditionalChinese: "無代理",
            .japanese: "No proxy"
        ],
        "type_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动",
            .traditionalChinese: "手動",
            .japanese: "Manual"
        ],
        "type_pac": [
            .english: "PAC",
            .simplifiedChinese: "PAC",
            .traditionalChinese: "PAC",
            .japanese: "PAC"
        ],
        "profile_mixed": [
            .english: "Mixed",
            .simplifiedChinese: "混合",
            .traditionalChinese: "混合",
            .japanese: "Mixed"
        ],
        "profile_hosted": [
            .english: "Hosted",
            .simplifiedChinese: "托管",
            .traditionalChinese: "託管",
            .japanese: "Hosted"
        ],
        "profile_hosted_mac": [
            .english: "Hosted Mac",
            .simplifiedChinese: "Mac 托管",
            .traditionalChinese: "Mac 託管",
            .japanese: "Hosted Mac"
        ],
        "profile_paid": [
            .english: "Paid",
            .simplifiedChinese: "付费",
            .traditionalChinese: "付費",
            .japanese: "Paid"
        ],
        "profile_tun": [
            .english: "TUN",
            .simplifiedChinese: "TUN",
            .traditionalChinese: "TUN",
            .japanese: "TUN"
        ],
        "profiles_help": [
            .english: "Profiles are editable. Initial presets are ordinary profiles and can be changed or removed.",
            .simplifiedChinese: "配置可以编辑。初始预设也是普通配置，可以修改或删除。",
            .traditionalChinese: "設定檔可編輯。初始預設也是一般設定檔，可以修改或刪除。",
            .japanese: "Profiles are editable. Initial presets are ordinary profiles and can be changed or removed."
        ],
        "column_name": [
            .english: "Name",
            .simplifiedChinese: "名称",
            .traditionalChinese: "名稱",
            .japanese: "Name"
        ],
        "column_type": [
            .english: "Type",
            .simplifiedChinese: "类型",
            .traditionalChinese: "類型",
            .japanese: "Type"
        ],
        "column_endpoint": [
            .english: "Endpoint",
            .simplifiedChinese: "地址",
            .traditionalChinese: "端點",
            .japanese: "Endpoint"
        ],
        "not_configured": [
            .english: "(not configured)",
            .simplifiedChinese: "（未配置）",
            .traditionalChinese: "（未設定）",
            .japanese: "(not configured)"
        ],
        "add": [
            .english: "Add",
            .simplifiedChinese: "添加",
            .traditionalChinese: "新增",
            .japanese: "追加"
        ],
        "edit": [
            .english: "Edit",
            .simplifiedChinese: "编辑",
            .traditionalChinese: "編輯",
            .japanese: "編集"
        ],
        "delete": [
            .english: "Delete",
            .simplifiedChinese: "删除",
            .traditionalChinese: "刪除",
            .japanese: "削除"
        ],
        "profile_editor_title": [
            .english: "Proxy Profile",
            .simplifiedChinese: "代理配置",
            .traditionalChinese: "代理設定檔",
            .japanese: "Proxy Profile"
        ],
        "profile_name": [
            .english: "Name",
            .simplifiedChinese: "名称",
            .traditionalChinese: "名稱",
            .japanese: "Name"
        ],
        "profile_dns_optional": [
            .english: "DNS server (optional)",
            .simplifiedChinese: "DNS 服务器（可选）",
            .traditionalChinese: "DNS 伺服器（選填）",
            .japanese: "DNS server (optional)"
        ],
        "cancel": [
            .english: "Cancel",
            .simplifiedChinese: "取消",
            .traditionalChinese: "取消",
            .japanese: "キャンセル"
        ],
        "save": [
            .english: "Save",
            .simplifiedChinese: "保存",
            .traditionalChinese: "儲存",
            .japanese: "保存"
        ],
        "domain_cidr": [
            .english: "Domain / CIDR",
            .simplifiedChinese: "域名 / CIDR",
            .traditionalChinese: "網域 / CIDR",
            .japanese: "Domain / CIDR"
        ],
        "new_domain_cidr": [
            .english: "new domain or CIDR",
            .simplifiedChinese: "新域名或 CIDR",
            .traditionalChinese: "新網域或 CIDR",
            .japanese: "new domain or CIDR"
        ],
        "apply_bypass": [
            .english: "Apply Bypass List",
            .simplifiedChinese: "应用旁路列表",
            .traditionalChinese: "套用旁路清單",
            .japanese: "Apply Bypass List"
        ],
        "reset_defaults": [
            .english: "Reset to Defaults",
            .simplifiedChinese: "恢复默认值",
            .traditionalChinese: "重設為預設值",
            .japanese: "デフォルトに戻す"
        ],
        "update_install": [
            .english: "Install Update",
            .simplifiedChinese: "安装更新",
            .traditionalChinese: "安裝更新",
            .japanese: "Install Update"
        ],
        "update_skip": [
            .english: "Skip This Version",
            .simplifiedChinese: "跳过此版本",
            .traditionalChinese: "略過此版本",
            .japanese: "Skip This Version"
        ],
        "update_downloading": [
            .english: "Downloading and preparing update…",
            .simplifiedChinese: "正在下载并准备更新…",
            .traditionalChinese: "正在下載並準備更新…",
            .japanese: "Downloading and preparing update…"
        ],
        "open_release_page": [
            .english: "Open release page",
            .simplifiedChinese: "打开发行页面",
            .traditionalChinese: "開啟版本發布頁面",
            .japanese: "Open release page"
        ],
        "release_notes": [
            .english: "Release notes",
            .simplifiedChinese: "发行说明",
            .traditionalChinese: "版本說明",
            .japanese: "リリースノート"
        ],
        "default_repository": [
            .english: "Default: ",
            .simplifiedChinese: "默认：",
            .traditionalChinese: "預設：",
            .japanese: "Default: "
        ],
        "github_token_help": [
            .english: "Classic PAT with repo scope. Stored in Keychain. Required for private releases.",
            .simplifiedChinese: "需要具有 repo 权限的经典 PAT。令牌存储在钥匙串中；访问私有发行版时需要。",
            .traditionalChinese: "需要具備 repo 權限的傳統 PAT。權杖儲存在鑰匙圈中；存取私人版本時需要。",
            .japanese: "Classic PAT with repo scope. Stored in Keychain. Required for private releases."
        ],
        "about_description": [
            .english: "Switch PAC and manual proxies, DNS and bypass rules from the menu bar.",
            .simplifiedChinese: "在菜单栏中切换 PAC 和手动代理、DNS 及旁路规则。",
            .traditionalChinese: "在選單列切換 PAC 與手動代理、DNS 及旁路規則。",
            .japanese: "Switch PAC and manual proxies, DNS and bypass rules from the menu bar."
        ],
        "ok": [
            .english: "OK",
            .simplifiedChinese: "确定",
            .traditionalChinese: "好",
            .japanese: "OK"
        ],
        "dns_test_description": [
            .english: "Test page:",
            .simplifiedChinese: "测试页面：",
            .traditionalChinese: "測試頁面：",
            .japanese: "Test page:"
        ],
        "dns_test_explanation": [
            .english: "A possible leak is reported if a blacklisted country or region appears in the results.",
            .simplifiedChinese: "如果结果中出现黑名单国家或地区，则报告为可能泄漏。",
            .traditionalChinese: "如果結果中出現黑名單國家或地區，則會回報可能洩漏。",
            .japanese: "A possible leak is reported if a blacklisted country or region appears in the results."
        ],
        "dns_test_url": [
            .english: "Test URL",
            .simplifiedChinese: "测试网址",
            .traditionalChinese: "測試網址",
            .japanese: "Test URL"
        ],
        "dns_blacklist_placeholder": [
            .english: "cn, jp, china, japan",
            .simplifiedChinese: "cn, jp, china, japan",
            .traditionalChinese: "cn, jp, china, japan",
            .japanese: "cn, jp, china, japan"
        ],
        "dns_matched_terms": [
            .english: "Matched: ",
            .simplifiedChinese: "匹配项：",
            .traditionalChinese: "符合項目：",
            .japanese: "Matched: "
        ],
        "dns_result_leak_title": [
            .english: "Possible DNS leak",
            .simplifiedChinese: "可能存在 DNS 泄漏",
            .traditionalChinese: "可能存在 DNS 洩漏",
            .japanese: "Possible DNS leak"
        ],
        "dns_result_clear_title": [
            .english: "No DNS leak detected",
            .simplifiedChinese: "未检测到 DNS 泄漏",
            .traditionalChinese: "未偵測到 DNS 洩漏",
            .japanese: "No DNS leak detected"
        ],
        "dns_result_unknown_title": [
            .english: "DNS check needs attention",
            .simplifiedChinese: "DNS 检查需要注意",
            .traditionalChinese: "DNS 檢查需要留意",
            .japanese: "DNS check needs attention"
        ],
        "dns_result_clear_detail": [
            .english: "No blacklisted country or region was found in the results.",
            .simplifiedChinese: "结果中未发现黑名单国家或地区。",
            .traditionalChinese: "結果中未發現黑名單國家或地區。",
            .japanese: "No blacklisted country or region was found in the results."
        ],
        "dns_result_leak_detail": [
            .english: "A blacklisted country or region was found in the results.",
            .simplifiedChinese: "结果中发现黑名单国家或地区。",
            .traditionalChinese: "結果中發現黑名單國家或地區。",
            .japanese: "A blacklisted country or region was found in the results."
        ],
        "dns_invalid_url": [
            .english: "Invalid test URL",
            .simplifiedChinese: "测试网址无效",
            .traditionalChinese: "測試網址無效",
            .japanese: "Invalid test URL"
        ],
        "dns_load_failed": [
            .english: "Load failed: ",
            .simplifiedChinese: "加载失败：",
            .traditionalChinese: "載入失敗：",
            .japanese: "Load failed: "
        ],
        "dns_scrape_failed": [
            .english: "Could not read test results: ",
            .simplifiedChinese: "无法读取测试结果：",
            .traditionalChinese: "無法讀取測試結果：",
            .japanese: "Could not read test results: "
        ],
        "dns_api_invalid_url": [
            .english: "Invalid DNS test API URL",
            .simplifiedChinese: "DNS 测试 API 网址无效",
            .traditionalChinese: "DNS 測試 API 網址無效",
            .japanese: "Invalid DNS test API URL"
        ],
        "dns_http_error": [
            .english: "DNS test service returned HTTP ",
            .simplifiedChinese: "DNS 测试服务返回 HTTP ",
            .traditionalChinese: "DNS 測試服務回傳 HTTP ",
            .japanese: "DNS test service returned HTTP "
        ],
        "dns_alert_title": [
            .english: "DNS Leak Check",
            .simplifiedChinese: "DNS 泄漏检查",
            .traditionalChinese: "DNS 洩漏檢查",
            .japanese: "DNS Leak Check"
        ],
        "dns_possible_leak": [
            .english: "Possible DNS leak detected",
            .simplifiedChinese: "检测到可能的 DNS 泄漏",
            .traditionalChinese: "偵測到可能的 DNS 洩漏",
            .japanese: "Possible DNS leak detected"
        ],
        "dns_blacklist_label": [
            .english: "Blacklist: ",
            .simplifiedChinese: "黑名单：",
            .traditionalChinese: "黑名單：",
            .japanese: "Blacklist: "
        ],
        "dns_open_interactive_prompt": [
            .english: "Open the interactive browser test?",
            .simplifiedChinese: "要打开交互式浏览器测试吗？",
            .traditionalChinese: "要開啟互動式瀏覽器測試嗎？",
            .japanese: "Open the interactive browser test?"
        ],
        "yes": [
            .english: "Yes",
            .simplifiedChinese: "是",
            .traditionalChinese: "是",
            .japanese: "Yes"
        ],
        "no": [
            .english: "No",
            .simplifiedChinese: "否",
            .traditionalChinese: "否",
            .japanese: "No"
        ],
        "profile_name_required": [
            .english: "Name is required.",
            .simplifiedChinese: "必须填写名称。",
            .traditionalChinese: "必須填寫名稱。",
            .japanese: "Name is required."
        ],
        "profile_pac_invalid": [
            .english: "PAC URL must be an absolute http(s) or file URL.",
            .simplifiedChinese: "PAC 网址必须是绝对 http(s) 或 file 网址。",
            .traditionalChinese: "PAC 網址必須是絕對 http(s) 或 file 網址。",
            .japanese: "PAC URL must be an absolute http(s) or file URL."
        ],
        "profile_manual_invalid": [
            .english: "Manual proxy must look like host:port.",
            .simplifiedChinese: "手动代理格式应为 host:port。",
            .traditionalChinese: "手動代理格式應為 host:port。",
            .japanese: "Manual proxy must look like host:port."
        ],
        "profile_dns_invalid": [
            .english: "DNS must be a valid IP address.",
            .simplifiedChinese: "DNS 必须是有效的 IP 地址。",
            .traditionalChinese: "DNS 必須是有效的 IP 位址。",
            .japanese: "DNS must be a valid IP address."
        ],
        "profile_validation_name_required": [
            .english: "Profile name is required.",
            .simplifiedChinese: "必须填写配置名称。",
            .traditionalChinese: "必須填寫設定檔名稱。",
            .japanese: "Profile name is required."
        ],
        "profile_validation_endpoint_required": [
            .english: "Set a PAC URL and/or a manual proxy (host:port).",
            .simplifiedChinese: "请设置 PAC 网址和/或手动代理（host:port）。",
            .traditionalChinese: "請設定 PAC 網址和/或手動代理（host:port）。",
            .japanese: "Set a PAC URL and/or a manual proxy (host:port)."
        ],
        "profile_validation_proxy_invalid": [
            .english: "Manual proxy must look like host:port.",
            .simplifiedChinese: "手动代理格式应为 host:port。",
            .traditionalChinese: "手動代理格式應為 host:port。",
            .japanese: "Manual proxy must look like host:port."
        ],
        "profile_validation_dns_invalid": [
            .english: "DNS must be a valid IP address.",
            .simplifiedChinese: "DNS 必须是有效的 IP 地址。",
            .traditionalChinese: "DNS 必須是有效的 IP 位址。",
            .japanese: "DNS must be a valid IP address."
        ],
        "update_login_item_error": [
            .english: "Login item error: ",
            .simplifiedChinese: "登录项错误：",
            .traditionalChinese: "登入項目錯誤：",
            .japanese: "Login item error: "
        ],
        "update_skipped_version": [
            .english: "Skipped version ",
            .simplifiedChinese: "已跳过版本 ",
            .traditionalChinese: "已略過版本 ",
            .japanese: "Skipped version "
        ],
        "update_repo_not_set": [
            .english: " is not set.",
            .simplifiedChinese: "未设置。",
            .traditionalChinese: "未設定。",
            .japanese: " is not set."
        ],
        "update_not_found": [
            .english: "Release not found (404). Private repository requires a token with repo scope.",
            .simplifiedChinese: "未找到发行版 (404)。私有仓库需要具有 repo 权限的令牌。",
            .traditionalChinese: "找不到版本發布 (404)。私人儲存庫需要具備 repo 權限的權杖。",
            .japanese: "Release not found (404). Private repository requires a token with repo scope."
        ],
        "update_auth_failed": [
            .english: "GitHub authentication failed (",
            .simplifiedChinese: "GitHub 身份验证失败（",
            .traditionalChinese: "GitHub 驗證失敗（",
            .japanese: "GitHub authentication failed ("
        ],
        "update_check_token_hint": [
            .english: "). Check the token and its scopes.",
            .simplifiedChinese: "）。请检查令牌和权限范围。",
            .traditionalChinese: "）。請檢查權杖及其權限範圍。",
            .japanese: "). Check the token and its scopes."
        ],
        "update_http_error": [
            .english: "GitHub returned HTTP ",
            .simplifiedChinese: "GitHub 返回 HTTP ",
            .traditionalChinese: "GitHub 回傳 HTTP ",
            .japanese: "GitHub returned HTTP "
        ],
        "update_invalid_tag": [
            .english: "Release tag is not a valid version: ",
            .simplifiedChinese: "发行标签不是有效版本：",
            .traditionalChinese: "版本發布標籤不是有效版本：",
            .japanese: "Release tag is not a valid version: "
        ],
        "update_no_package": [
            .english: "No downloadable update package is available.",
            .simplifiedChinese: "没有可下载的更新包。",
            .traditionalChinese: "沒有可下載的更新套件。",
            .japanese: "No downloadable update package is available."
        ],
        "update_installing": [
            .english: "Installing version ",
            .simplifiedChinese: "正在安装版本 ",
            .traditionalChinese: "正在安裝版本 ",
            .japanese: "Installing version "
        ],
        "update_restart_notice": [
            .english: ". The app will restart.",
            .simplifiedChinese: "。应用即将重新启动。",
            .traditionalChinese: "。應用程式即將重新啟動。",
            .japanese: ". The app will restart."
        ],
        "update_failed": [
            .english: "Update failed: ",
            .simplifiedChinese: "更新失败：",
            .traditionalChinese: "更新失敗：",
            .japanese: "更新に失敗しました"
        ],
        "update_notification_title": [
            .english: "ProxyManagerApp update available",
            .simplifiedChinese: "ProxyManagerApp 有可用更新",
            .traditionalChinese: "ProxyManagerApp 有可用更新",
            .japanese: "ProxyManagerApp update available"
        ],
        "update_notification_body": [
            .english: "Version ",
            .simplifiedChinese: "版本 ",
            .traditionalChinese: "版本 ",
            .japanese: "Version "
        ],
        "update_ready_to_install": [
            .english: " is ready to install.",
            .simplifiedChinese: " 已可安装。",
            .traditionalChinese: " 已可安裝。",
            .japanese: " is ready to install."
        ],
        "update_download_failed": [
            .english: "Download failed (HTTP ",
            .simplifiedChinese: "下载失败 (HTTP ",
            .traditionalChinese: "下載失敗 (HTTP ",
            .japanese: "Download failed (HTTP "
        ],
        "update_invalid_archive": [
            .english: "The downloaded release archive could not be extracted.",
            .simplifiedChinese: "无法解压下载的发行压缩包。",
            .traditionalChinese: "無法解壓下載的版本發布壓縮檔。",
            .japanese: "The downloaded release archive could not be extracted."
        ],
        "update_invalid_bundle": [
            .english: "The release does not contain the expected app: ",
            .simplifiedChinese: "发行包中不包含预期的应用：",
            .traditionalChinese: "版本發布中不包含預期的應用程式：",
            .japanese: "The release does not contain the expected app: "
        ],
        "update_invalid_version": [
            .english: "Downloaded app version is not newer than the installed version: ",
            .simplifiedChinese: "下载的应用版本不高于当前已安装版本：",
            .traditionalChinese: "下載的應用程式版本不高於目前已安裝版本：",
            .japanese: "Downloaded app version is not newer than the installed version: "
        ],
        "update_install_location": [
            .english: "The update could not be staged. Check available disk space and permissions.",
            .simplifiedChinese: "无法暂存更新。请检查可用磁盘空间和权限。",
            .traditionalChinese: "無法準備更新。請檢查可用磁碟空間及權限。",
            .japanese: "The update could not be staged. Check available disk space and permissions."
        ],
        "update_read_only_volume": [
            .english: "Move the app out of the mounted disk image before installing updates.",
            .simplifiedChinese: "安装更新前，请将应用移出已挂载的磁盘映像。",
            .traditionalChinese: "安裝更新前，請將應用程式移出已掛載的磁碟映像。",
            .japanese: "Move the app out of the mounted disk image before installing updates."
        ],
        "update_checksum_missing": [
            .english: "The release has no valid SHA-256 checksum file; installation was refused.",
            .simplifiedChinese: "发行版没有有效的 SHA-256 校验文件，已拒绝安装。",
            .traditionalChinese: "版本發布沒有有效的 SHA-256 checksum 檔案，已拒絕安裝。",
            .japanese: "The release has no valid SHA-256 checksum file; installation was refused."
        ],
        "update_checksum_mismatch": [
            .english: "The downloaded archive does not match its SHA-256 checksum and was rejected.",
            .simplifiedChinese: "下载压缩包的 SHA-256 校验值不匹配，已拒绝该文件。",
            .traditionalChinese: "下載壓縮檔的 SHA-256 checksum 不符，已拒絕該檔案。",
            .japanese: "The downloaded archive does not match its SHA-256 checksum and was rejected."
        ],
        "config_safe_mode": [
            .english: "Safe mode: repeated startup failures; using defaults where needed. Previous files are kept under corrupt/ if quarantined.",
            .simplifiedChinese: "安全模式：多次启动失败；必要时使用默认值。已隔离的旧文件保存在 corrupt/ 目录。",
            .traditionalChinese: "安全模式：多次啟動失敗；必要時使用預設值。已隔離的舊檔案保存在 corrupt/ 目錄。",
            .japanese: "Safe mode: repeated startup failures; using defaults where needed. Previous files are kept under corrupt/ if quarantined."
        ],
        "status_auto": [
            .english: "Auto",
            .simplifiedChinese: "自动",
            .traditionalChinese: "自動",
            .japanese: "Auto"
        ],
        "status_bypass": [
            .english: "Bypass",
            .simplifiedChinese: "旁路",
            .traditionalChinese: "旁路",
            .japanese: "Bypass"
        ],
        "status_dns": [
            .english: "DNS",
            .simplifiedChinese: "DNS",
            .traditionalChinese: "DNS",
            .japanese: "DNS"
        ],
        "status_enabled": [
            .english: "Enabled",
            .simplifiedChinese: "已启用",
            .traditionalChinese: "已啟用",
            .japanese: "Enabled"
        ],
        "status_disabled": [
            .english: "Disabled",
            .simplifiedChinese: "已停用",
            .traditionalChinese: "已停用",
            .japanese: "Disabled"
        ],
        "status_empty": [
            .english: "(empty)",
            .simplifiedChinese: "（空）",
            .traditionalChinese: "（空）",
            .japanese: "(empty)"
        ],
        "status_no_network": [
            .english: "No active network services detected",
            .simplifiedChinese: "未检测到活动网络服务",
            .traditionalChinese: "未偵測到作用中的網路服務",
            .japanese: "No active network services detected"
        ],
        "status_loading": [
            .english: "Loading…",
            .simplifiedChinese: "正在加载…",
            .traditionalChinese: "正在載入…",
            .japanese: "Loading…"
        ],
        "profile_deleted_summary": [
            .english: "Custom proxy (profile deleted)",
            .simplifiedChinese: "自定义代理（配置已删除）",
            .traditionalChinese: "自訂代理（設定檔已刪除）",
            .japanese: "Custom proxy (profile deleted)"
        ],
        "error": [
            .english: "Error",
            .simplifiedChinese: "错误",
            .traditionalChinese: "錯誤",
            .japanese: "エラー"
        ],
        "proxy_error_invalid_address": [
            .english: "Invalid proxy address (expected HOST:PORT)",
            .simplifiedChinese: "代理地址无效（应为 HOST:PORT）",
            .traditionalChinese: "代理位址無效（格式應為 HOST:PORT）",
            .japanese: "Invalid proxy address (expected HOST:PORT)"
        ],
        "proxy_error_no_services": [
            .english: "No active network services found",
            .simplifiedChinese: "未找到活动网络服务",
            .traditionalChinese: "找不到作用中的網路服務",
            .japanese: "No active network services found"
        ],
        "proxy_error_empty_pac": [
            .english: "PAC URL cannot be empty",
            .simplifiedChinese: "PAC 网址不能为空",
            .traditionalChinese: "PAC 網址不可為空",
            .japanese: "PAC URL cannot be empty"
        ],
        "proxy_switched": [
            .english: "Proxy Switched",
            .simplifiedChinese: "代理已切换",
            .traditionalChinese: "代理已切換",
            .japanese: "Proxy Switched"
        ],
        "proxy_cleared": [
            .english: "Proxy Cleared",
            .simplifiedChinese: "代理已清除",
            .traditionalChinese: "代理已清除",
            .japanese: "Proxy Cleared"
        ],
        "proxy_all_disabled": [
            .english: "All proxies disabled",
            .simplifiedChinese: "所有代理均已停用",
            .traditionalChinese: "所有代理均已停用",
            .japanese: "All proxies disabled"
        ],
        "config_quarantined": [
            .english: "Quarantined unreadable file: ",
            .simplifiedChinese: "已隔离无法读取的文件：",
            .traditionalChinese: "已隔離無法讀取的檔案：",
            .japanese: "Quarantined unreadable file: "
        ],
        "config_restored": [
            .english: "Restored from backup: ",
            .simplifiedChinese: "已从备份恢复：",
            .traditionalChinese: "已從備份還原：",
            .japanese: "Restored from backup: "
        ],
        "config_imported": [
            .english: "Imported from legacy location: ",
            .simplifiedChinese: "已从旧位置导入：",
            .traditionalChinese: "已從舊位置匯入：",
            .japanese: "Imported from legacy location: "
        ],
        "config_newer_schema": [
            .english: " uses a newer configuration schema (",
            .simplifiedChinese: " 使用较新的配置架构（",
            .traditionalChinese: " 使用較新的設定檔結構（",
            .japanese: " uses a newer configuration schema ("
        ],
        "config_schema_loaded": [
            .english: "); loaded without changing its format.",
            .simplifiedChinese: "）；已加载且未更改其格式。",
            .traditionalChinese: "）；已載入且未變更其格式。",
            .japanese: "); loaded without changing its format."
        ],
    ]
}

final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AppNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - App-wide settings (language, update, login)

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: "language") }
    }
    /// Floating status pill (Windows "Show Floating Window" / "Always On Top").
    @Published var showFloatingWindow: Bool {
        didSet { defaults.set(showFloatingWindow, forKey: "showFloatingWindow") }
    }
    @Published var floatingAlwaysOnTop: Bool {
        didSet { defaults.set(floatingAlwaysOnTop, forKey: "floatingAlwaysOnTop") }
    }
    @Published var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates") }
    }
    /// GitHub "owner/repo" used for release checks, e.g. "sakura-osa/ProxyManagerApp"
    @Published var githubRepo: String {
        didSet { defaults.set(githubRepo, forKey: "githubRepo") }
    }
    /// Personal access token (classic) with `repo` scope — required for private repos.
    /// Stored in Keychain, not UserDefaults.
    @Published var githubToken: String = "" {
        didSet { KeychainHelper.set(githubToken, forKey: "githubToken") }
    }
    @Published var updateMessage: String = ""
    @Published var updateURL: URL? = nil
    @Published var downloadAssetURL: URL? = nil
    @Published var checksumAssetURL: URL? = nil
    @Published var releaseNotes: String = ""
    @Published var latestVersion: String? = nil
    @Published var isUpdateAvailable = false
    /// When the last successful release check happened (shown in Settings, like Windows "Last Checked").
    @Published var lastCheckedAt: Date? = nil
    /// Version the user chose to skip; automatic checks stop announcing it until it is cleared.
    @Published private(set) var skippedVersionText: String? = nil
    @Published var isCheckingUpdate = false
    @Published var isInstallingUpdate = false

    /// Default Settings tab: proxies | endpoints | bypass | status | general | dnsleak
    @Published var defaultTab: String {
        didSet { defaults.set(defaultTab, forKey: "defaultTab") }
    }
    /// Comma/space separated country codes or names to treat as DNS leak (e.g. cn, jp, china)
    @Published var dnsLeakBlacklist: String {
        didSet { defaults.set(dnsLeakBlacklist, forKey: "dnsLeakBlacklist") }
    }
    @Published var dnsLeakTestURL: String {
        didSet { defaults.set(dnsLeakTestURL, forKey: "dnsLeakTestURL") }
    }

    private let defaults = UserDefaults.standard

    /// Reads the version stamped into the app bundle from the release tag.
    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }

    private init() {
        let langRaw = defaults.string(forKey: "language") ?? AppLanguage.english.rawValue
        language = AppLanguage(rawValue: langRaw) ?? .english
        // Off by default on macOS: an always-on-top window appearing after an upgrade would surprise people.
        showFloatingWindow = defaults.object(forKey: "showFloatingWindow") as? Bool ?? false
        floatingAlwaysOnTop = defaults.object(forKey: "floatingAlwaysOnTop") as? Bool ?? true
        autoCheckUpdates = defaults.object(forKey: "autoCheckUpdates") as? Bool ?? true
        lastCheckedAt = defaults.object(forKey: "lastUpdateCheck") as? Date
        skippedVersionText = defaults.string(forKey: "skippedVersion")
        // The retired ProxySwitcher repository is migrated to the unified one; custom values are kept.
        let storedRepo = defaults.string(forKey: "githubRepo") ?? ""
        githubRepo = (storedRepo.isEmpty || storedRepo == ReleaseContract.legacyRepository)
            ? ReleaseContract.defaultRepository : storedRepo
        githubToken = KeychainHelper.get("githubToken") ?? ""
        defaultTab = defaults.string(forKey: "defaultTab") ?? "proxies"
        dnsLeakBlacklist = defaults.string(forKey: "dnsLeakBlacklist") ?? "cn, jp, china, japan"
        dnsLeakTestURL = defaults.string(forKey: "dnsLeakTestURL") ?? "https://browserleaks.com/dns"
    }

    // MARK: Login item (macOS 13+)
    var launchAtLogin: Bool {
        get {
            SMAppService.mainApp.status == .enabled
        }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                objectWillChange.send()
            } catch {
                updateMessage = L10n.t("update_login_item_error") + error.localizedDescription
            }
        }
    }

    // MARK: GitHub releases

    private var skippedVersion: String? {
        get { defaults.string(forKey: "skippedVersion") }
        set { defaults.set(newValue, forKey: "skippedVersion") }
    }

    /// Remembers the offered version so silent checks stop announcing it (a manual check still shows it).
    func skipCurrentUpdate() {
        guard let version = latestVersion else { return }
        skippedVersion = version
        skippedVersionText = version
        isUpdateAvailable = false
        updateMessage = "\(L10n.t("update_skipped_version"))\(version)."
    }

    /// Windows "Clean Skipped Version": announce the skipped release again.
    func clearSkippedVersion() {
        skippedVersion = nil
        skippedVersionText = nil
        updateMessage = L10n.t("update_skip_cleared")
    }

    private func githubRequest(_ url: URL, accept: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.setValue("\(AppBrand.name)/\(Self.appVersion)", forHTTPHeaderField: "User-Agent")
        let token = githubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    func checkForUpdates(silent: Bool = false) async {
        // Silent (automatic) checks run at most once a day, like the Windows app.
        if silent, let last = defaults.object(forKey: "lastUpdateCheck") as? Date,
           Date().timeIntervalSince(last) < 24 * 3600 {
            return
        }

        let repo = githubRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repo.isEmpty, repo.contains("/") else {
            if !silent { updateMessage = L10n.t("github_repo") + L10n.t("update_repo_not_set") }
            return
        }

        isCheckingUpdate = true
        defer { isCheckingUpdate = false }

        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }

        do {
            let req = githubRequest(url, accept: "application/vnd.github+json")

            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                if !silent {
                    if status == 404 {
                        updateMessage = L10n.t("update_not_found")
                    } else if status == 401 || status == 403 {
                        updateMessage = "\(L10n.t("update_auth_failed"))\(status)\(L10n.t("update_check_token_hint"))"
                    } else {
                        updateMessage = "\(L10n.t("update_http_error"))\(status)"
                    }
                }
                return
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let tag = (json["tag_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let latest = SemVer(tag) else {
                if !silent { updateMessage = L10n.t("update_invalid_tag") + tag }
                return
            }
            let current = SemVer(Self.appVersion) ?? SemVer("0.0.0")!
            let version = latest.description
            let htmlURL = json["html_url"] as? String

            let checkedAt = Date()
            defaults.set(checkedAt, forKey: "lastUpdateCheck")
            lastCheckedAt = checkedAt
            releaseNotes = json["body"] as? String ?? ""
            let found = ReleaseSupport.findMacAssets(in: json["assets"] as? [[String: Any]] ?? [])
            downloadAssetURL = found?.zip
            checksumAssetURL = found?.checksum

            if latest > current {
                if silent && skippedVersion == version {
                    isUpdateAvailable = false
                    return
                }
                latestVersion = version
                isUpdateAvailable = true
                updateMessage = "\(L10n.t("update_available")): \(version)"
                updateURL = htmlURL.flatMap { URL(string: $0) }
                notifyNewRelease(version: version)
                if downloadAssetURL == nil {
                    updateMessage += " — \(L10n.t("update_no_package"))"
                }
            } else {
                latestVersion = nil
                isUpdateAvailable = false
                updateMessage = L10n.t("up_to_date") + " (\(current.description))"
                updateURL = nil
                downloadAssetURL = nil
                checksumAssetURL = nil
                releaseNotes = ""
            }
        } catch {
            if !silent { updateMessage = error.localizedDescription }
        }
    }

    /// Downloads the release archive, validates its bundle identity/version, then
    /// replaces the installed app after this process exits and relaunches it.
    func installUpdate() async {
        guard isUpdateAvailable, let assetURL = downloadAssetURL else {
            updateMessage = L10n.t("update_no_package")
            return
        }

        isInstallingUpdate = true
        defer { isInstallingUpdate = false }

        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(AppBrand.name)-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workDirectory) }

            // The release must ship a valid SHA-256 companion file; refuse to install without one.
            guard let checksumURL = checksumAssetURL else { throw UpdateError.checksumMissing }
            let (sumData, sumResponse) = try await URLSession.shared.data(
                for: githubRequest(checksumURL, accept: "application/octet-stream"))
            guard (sumResponse as? HTTPURLResponse)?.statusCode == 200,
                  let expectedHash = ReleaseChecksum.parseExpected(String(decoding: sumData, as: UTF8.self)) else {
                throw UpdateError.checksumMissing
            }

            let request = githubRequest(assetURL, accept: "application/octet-stream")
            let (archiveURL, response) = try await URLSession.shared.download(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw UpdateError.downloadFailed(status) }
            guard try ReleaseChecksum.sha256Hex(of: archiveURL) == expectedHash else {
                throw UpdateError.checksumMismatch
            }

            let extractionDirectory = workDirectory.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractionDirectory, withIntermediateDirectories: true)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", archiveURL.path, extractionDirectory.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { throw UpdateError.invalidArchive }

            // The bundle name changed from ProxySwitcher.app to ProxyManagerApp.app; accept whichever the release ships.
            let acceptedBundleIds = [Bundle.main.bundleIdentifier, ReleaseContract.bundleId].compactMap { $0 }
            guard let downloadedApp = ReleaseSupport.findApp(in: extractionDirectory),
                  let downloadedBundle = Bundle(url: downloadedApp),
                  let downloadedId = downloadedBundle.bundleIdentifier,
                  acceptedBundleIds.contains(downloadedId) else {
                throw UpdateError.invalidBundle
            }

            let downloadedVersion = downloadedBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            guard let downloadedSemVer = SemVer(downloadedVersion),
                  let installedSemVer = SemVer(Self.appVersion),
                  downloadedSemVer > installedSemVer else {
                throw UpdateError.invalidVersion(downloadedVersion)
            }

            let destination = Bundle.main.bundleURL.standardizedFileURL
            guard !destination.path.hasPrefix("/Volumes/") else {
                throw UpdateError.installFromReadOnlyVolume
            }
            let staging = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(AppBrand.name)-staged-\(UUID().uuidString).app", isDirectory: true)

            let stageCopy = Process()
            stageCopy.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            stageCopy.arguments = [downloadedApp.path, staging.path]
            try stageCopy.run()
            stageCopy.waitUntilExit()
            guard stageCopy.terminationStatus == 0 else { throw UpdateError.installLocationNotWritable }

            let pid = ProcessInfo.processInfo.processIdentifier
            let command = """
            pid=\(pid)
            target=\(shellQuoted(destination.path))
            staged=\(shellQuoted(staging.path))
            while /bin/kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.2; done
            backup="${target}.backup.$$"
            if ! /bin/mv "$target" "$backup"; then exit 1; fi
            if /usr/bin/ditto "$staged" "$target"; then
                /bin/rm -rf "$backup" "$staged"
                /usr/bin/open "$target"
            else
                /bin/mv "$backup" "$target"
                exit 1
            fi
            """

            let installer = Process()
            let needsElevation = !FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path)
            if needsElevation {
                installer.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                let escapedCommand = command
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                installer.arguments = ["-e", "do shell script \"\(escapedCommand)\" with administrator privileges"]
            } else {
                installer.executableURL = URL(fileURLWithPath: "/bin/sh")
                installer.arguments = ["-c", command]
            }
            installer.standardOutput = FileHandle.nullDevice
            installer.standardError = FileHandle.nullDevice
            try installer.run()

            updateMessage = "\(L10n.t("update_installing"))\(downloadedVersion)\(L10n.t("update_restart_notice"))"
            NSApp.terminate(nil)
        } catch {
            updateMessage = L10n.t("update_failed") + error.localizedDescription
        }
    }

    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func notifyNewRelease(version: String) {
        let key = "lastNotifiedReleaseVersion"
        guard defaults.string(forKey: key) != version else { return }
        defaults.set(version, forKey: key)

        let content = UNMutableNotificationContent()
        content.title = L10n.t("update_notification_title")
        content.body = "\(L10n.t("update_notification_body"))\(version)\(L10n.t("update_ready_to_install"))"
        content.sound = .default
        let request = UNNotificationRequest(identifier: "proxymanagerapp-update-\(version)",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private enum UpdateError: LocalizedError {
        case downloadFailed(Int)
        case invalidArchive
        case invalidBundle
        case invalidVersion(String)
        case installLocationNotWritable
        case installFromReadOnlyVolume
        case checksumMissing
        case checksumMismatch

        var errorDescription: String? {
            switch self {
            case .downloadFailed(let status): return "\(L10n.t("update_download_failed"))\(status))."
            case .invalidArchive: return L10n.t("update_invalid_archive")
            case .invalidBundle: return L10n.t("update_invalid_bundle") + AppBrand.name
            case .invalidVersion(let version): return L10n.t("update_invalid_version") + version
            case .installLocationNotWritable: return L10n.t("update_install_location")
            case .installFromReadOnlyVolume: return L10n.t("update_read_only_volume")
            case .checksumMissing: return L10n.t("update_checksum_missing")
            case .checksumMismatch: return L10n.t("update_checksum_mismatch")
            }
        }
    }
}

// MARK: - Keep Settings window in front after privileged actions

enum WindowFocus {
    /// Re-focus Settings only if it is already visible.
    /// Must not open Settings when the user applied a proxy from the tray.
    static func retainSettingsWindow() {
        let raise: () -> Void = {
            let visible = NSApp.windows.filter { w in
                let titleMatch = (w.title == AppBrand.name || w.title.localizedCaseInsensitiveContains("Settings"))
                return titleMatch && w.isVisible
            }
            guard !visible.isEmpty else { return }
            NSApp.activate(ignoringOtherApps: true)
            visible.forEach { $0.makeKeyAndOrderFront(nil) }
        }
        DispatchQueue.main.async(execute: raise)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: raise)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: raise)
    }
}


// MARK: - Minimal Keychain helper (stores GitHub token)

enum KeychainHelper {
    private static let service = ReleaseContract.bundleId
    private static let legacyServices = ["com.example.ProxySwitcher"]

    private static func baseQuery(_ key: String, service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    static func set(_ value: String, forKey key: String) {
        let query = baseQuery(key, service: service)
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        if let value = read(key, service: service) { return value }
        // Tokens saved by older builds live under the previous service name: move them over.
        for legacy in legacyServices {
            if let value = read(key, service: legacy) {
                set(value, forKey: key)
                SecItemDelete(baseQuery(key, service: legacy) as CFDictionary)
                return value
            }
        }
        return nil
    }

    private static func read(_ key: String, service: String) -> String? {
        var query = baseQuery(key, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
