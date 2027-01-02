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
            .traditionalChinese: AppBrand.name,
            .japanese: AppBrand.name
        ],
        "menu_proxy_details": [
            .english: "Proxy Details…",
            .simplifiedChinese: "代理详情…",
            .traditionalChinese: "代理詳情…",
            .japanese: "プロキシ詳細…"
        ],
        
        "floating_menu_items": [
            .english: "Floating window menu",
            .simplifiedChinese: "浮动窗口菜单",
            .traditionalChinese: "浮動視窗選單",
            .japanese: "フローティングメニュー"
        ],
        "floating_menu_items_help": [
            .english: "Choose which tray menu items appear in the floating window context menu. Order always matches the tray menu.",
            .simplifiedChinese: "选择浮动窗口右键菜单中显示的托盘菜单项。顺序与托盘菜单一致。",
            .traditionalChinese: "選擇浮動視窗右鍵選單中顯示的選單項目。順序與系統匣選單一致。",
            .japanese: "フローティングウィンドウのコンテキストメニューに表示する項目を選びます。順序はトレイメニューと同じです。"
        ],
        "floating_menu_restore_defaults": [
            .english: "Restore Defaults",
            .simplifiedChinese: "恢复默认",
            .traditionalChinese: "還原預設",
            .japanese: "デフォルトに戻す"
        ],
        "floating_menu_default": [
            .english: "Default",
            .simplifiedChinese: "默认",
            .traditionalChinese: "預設",
            .japanese: "デフォルト"
        ],
        "floating_menu_custom": [
            .english: "Custom",
            .simplifiedChinese: "自定义",
            .traditionalChinese: "自訂",
            .japanese: "カスタム"
        ],
        "floating_menu_all": [
            .english: "All items",
            .simplifiedChinese: "全部项目",
            .traditionalChinese: "全部項目",
            .japanese: "すべて"
        ],
        "floating_menu_none": [
            .english: "None selected",
            .simplifiedChinese: "未选择",
            .traditionalChinese: "未選擇",
            .japanese: "未選択"
        ],
"enable_profile_format": [
            .english: "Enable “%@”",
            .simplifiedChinese: "启用“%@”",
            .traditionalChinese: "啟用「%@」",
            .japanese: "「%@」を有効にする"
        ],
        "proxy_error_apply_failed": [
            .english: "Could not apply proxy settings.",
            .simplifiedChinese: "无法应用代理设置。",
            .traditionalChinese: "無法套用代理設定。",
            .japanese: "プロキシ設定を適用できませんでした。"
        ],
        "proxy_verified": [
            .english: "Proxy settings applied and verified.",
            .simplifiedChinese: "代理设置已应用并验证。",
            .traditionalChinese: "代理設定已套用並驗證。",
            .japanese: "プロキシ設定を適用し、確認しました。"
        ],
        "proxy_disable_verified": [
            .english: "Proxy settings are off and restored settings were verified.",
            .simplifiedChinese: "代理设置已关闭，恢复的设置已验证。",
            .traditionalChinese: "代理設定已關閉，還原的設定已驗證。",
            .japanese: "プロキシ設定をオフにし、復元された設定を確認しました。"
        ],
        "proxy_change_in_progress": [
            .english: "Applying proxy settings and checking the result…",
            .simplifiedChinese: "正在应用代理设置并检查结果…",
            .traditionalChinese: "正在套用代理設定並檢查結果…",
            .japanese: "プロキシ設定を適用して結果を確認しています…"
        ],
        "privileged_helper_title": [
            .english: "Privileged Helper",
            .simplifiedChinese: "特权辅助工具",
            .traditionalChinese: "特權輔助工具",
            .japanese: "特権ヘルパー"
        ],
        "privileged_helper_description": [
            .english: "Register the helper once, then proxy and DNS changes run without a password prompt. Keep the app in the root-owned /Applications folder and approve it in Login Items & Extensions if macOS asks.",
            .simplifiedChinese: "注册一次辅助工具后，切换代理和 DNS 时不再要求输入密码。请将应用放在 root 所有的 /Applications 文件夹中，并按 macOS 提示在“登录项与扩展”中批准。",
            .traditionalChinese: "註冊一次輔助工具後，切換代理和 DNS 時不再要求輸入密碼。請將 App 放在 root 擁有的 /Applications 資料夾中，並依 macOS 提示在「登入項目與延伸功能」中批准。",
            .japanese: "ヘルパーを一度登録すると、プロキシと DNS の変更時にパスワードを求められません。アプリを root 所有の /Applications に置き、macOS の指示に従ってログイン項目と機能拡張で承認してください。"
        ],
        "privileged_helper_register": [
            .english: "Register Helper",
            .simplifiedChinese: "注册辅助工具",
            .traditionalChinese: "註冊輔助工具",
            .japanese: "ヘルパーを登録"
        ],
        "privileged_helper_registering": [
            .english: "Registering…",
            .simplifiedChinese: "正在注册…",
            .traditionalChinese: "正在註冊…",
            .japanese: "登録中…"
        ],
        "privileged_helper_open_settings": [
            .english: "Open Login Items Settings",
            .simplifiedChinese: "打开“登录项”设置",
            .traditionalChinese: "開啟「登入項目」設定",
            .japanese: "ログイン項目の設定を開く"
        ],
        "privileged_helper_not_installed": [
            .english: "Not registered. Register the helper here before changing proxies.",
            .simplifiedChinese: "尚未注册。请先在此注册辅助工具，再切换代理。",
            .traditionalChinese: "尚未註冊。請先在此註冊輔助工具，再切換代理。",
            .japanese: "未登録です。プロキシを変更する前に、ここでヘルパーを登録してください。"
        ],
        "privileged_helper_approval_required": [
            .english: "Approval required. Open Login Items Settings and allow the helper.",
            .simplifiedChinese: "需要批准。请打开“登录项”设置并允许辅助工具。",
            .traditionalChinese: "需要批准。請開啟「登入項目」設定並允許輔助工具。",
            .japanese: "承認が必要です。「ログイン項目」の設定でヘルパーを許可してください。"
        ],
        "privileged_helper_setup_steps": [
            .english: "Complete these two steps in order:\n1. Open ProxyManagerApp.app from /Applications. The source build script installs it there and applies the required ownership. For downloaded builds, quit the app, move it directly into /Applications, run `sudo chown -R root:wheel /Applications/ProxyManagerApp.app`, then reopen it.\n2. Click Register Helper. If macOS requests approval, enable ProxyManagerApp under System Settings > General > Login Items & Extensions > Allow in the Background. The approval screen opens automatically; return here afterward to confirm the status.",
            .simplifiedChinese: "请按顺序完成以下两步：\n1. 从 /Applications 打开 ProxyManagerApp.app。源码构建脚本会自动安装到该位置并设置所需所有权。对于下载版本，请退出应用，将其直接放入 /Applications，运行 `sudo chown -R root:wheel /Applications/ProxyManagerApp.app`，然后重新打开。\n2. 点击“注册辅助工具”。如果 macOS 要求批准，请在“系统设置 > 通用 > 登录项与扩展 > 允许在后台运行”中启用 ProxyManagerApp。系统会自动打开批准页面；完成后返回此处确认状态。",
            .traditionalChinese: "請依序完成以下兩個步驟：\n1. 從 /Applications 開啟 ProxyManagerApp.app。原始碼建置腳本會自動安裝至該位置並設定所需擁有權。對於下載版本，請結束 App，將其直接放入 /Applications，執行 `sudo chown -R root:wheel /Applications/ProxyManagerApp.app`，然後重新開啟。\n2. 按一下「註冊輔助工具」。如果 macOS 要求批准，請在「系統設定 > 一般 > 登入項目與延伸功能 > 允許在背景執行」中啟用 ProxyManagerApp。系統會自動開啟批准頁面；完成後返回此處確認狀態。",
            .japanese: "次の 2 つの手順を順番に行ってください:\n1. /Applications から ProxyManagerApp.app を開きます。ソースからのビルドスクリプトは、ここにアプリをインストールし、必要な所有権を設定します。ダウンロード版の場合は、アプリを終了して /Applications に直接移動し、`sudo chown -R root:wheel /Applications/ProxyManagerApp.app` を実行してから開き直してください。\n2. 「ヘルパーを登録」をクリックします。macOS が承認を求めた場合は、「システム設定 > 一般 > ログイン項目と機能拡張 > バックグラウンドでの実行を許可」で ProxyManagerApp を有効にします。承認ページは自動で開きます。完了後ここに戻って状態を確認してください。"
        ],
        "privileged_helper_ready": [
            .english: "Registered and running. Proxy and DNS changes will not prompt for your password.",
            .simplifiedChinese: "已注册并运行。切换代理和 DNS 时不会要求输入密码。",
            .traditionalChinese: "已註冊並執行。切換代理和 DNS 時不會要求輸入密碼。",
            .japanese: "登録済み・実行中です。プロキシと DNS の変更時にパスワードは求められません。"
        ],
        "privileged_helper_unavailable": [
            .english: "Helper service is unavailable in this app build.",
            .simplifiedChinese: "此应用版本中无法使用辅助工具服务。",
            .traditionalChinese: "此 App 版本中無法使用輔助工具服務。",
            .japanese: "このアプリビルドではヘルパーサービスを利用できません。"
        ],
        "privileged_helper_install_location": [
            .english: "Step 1 is incomplete. Quit ProxyManagerApp, move ProxyManagerApp.app directly into /Applications, and run `sudo chown -R root:wheel /Applications/ProxyManagerApp.app` in Terminal. Reopen /Applications/ProxyManagerApp.app, then continue with Step 2: click Register Helper.",
            .simplifiedChinese: "步骤 1 尚未完成。请退出 ProxyManagerApp，将 ProxyManagerApp.app 放在 /Applications 中，然后在终端运行 `sudo chown -R root:wheel /Applications/ProxyManagerApp.app`。重新打开 /Applications/ProxyManagerApp.app，再继续步骤 2：点击“注册辅助工具”。",
            .traditionalChinese: "步驟 1 尚未完成。請結束 ProxyManagerApp，將 ProxyManagerApp.app 放在 /Applications 中，然後在終端機執行 `sudo chown -R root:wheel /Applications/ProxyManagerApp.app`。重新開啟 /Applications/ProxyManagerApp.app，再繼續步驟 2：按一下「註冊輔助工具」。",
            .japanese: "手順 1 が完了していません。ProxyManagerApp を終了し、ProxyManagerApp.app を /Applications に置いてから、ターミナルで `sudo chown -R root:wheel /Applications/ProxyManagerApp.app` を実行してください。/Applications/ProxyManagerApp.app を開き直し、手順 2 の「ヘルパーを登録」をクリックしてください。"
        ],
        "privileged_helper_registration_failed": [
            .english: "macOS could not register the privileged helper. Keep the app in /Applications and check Login Items & Extensions approval.",
            .simplifiedChinese: "macOS 无法注册特权辅助工具。请将应用放在 /Applications 中，并检查“登录项与扩展”中的批准状态。",
            .traditionalChinese: "macOS 無法註冊特權輔助工具。請將 App 放在 /Applications 中，並檢查「登入項目與延伸功能」中的批准狀態。",
            .japanese: "macOS が特権ヘルパーを登録できませんでした。アプリを /Applications に置き、ログイン項目と機能拡張の承認状態を確認してください。"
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
            .english: "Privacy",
            .simplifiedChinese: "隐私检测",
            .traditionalChinese: "隱私檢測",
            .japanese: "プライバシー"
        ],
        "dns_section_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动",
            .traditionalChinese: "手動",
            .japanese: "手動"
        ],
        "dns_open_test_page": [
            .english: "Open test page…",
            .simplifiedChinese: "打开测试页…",
            .traditionalChinese: "打開測試頁…",
            .japanese: "テストページを開く…"
        ],
        "dns_last_check": [
            .english: "Last check",
            .simplifiedChinese: "上次检测",
            .traditionalChinese: "上次檢測",
            .japanese: "前回のチェック"
        ],
        "dns_last_never": [
            .english: "Never",
            .simplifiedChinese: "从未",
            .traditionalChinese: "從未",
            .japanese: "なし"
        ],
        "dns_check_source_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动",
            .traditionalChinese: "手動",
            .japanese: "手動"
        ],
        "dns_check_source_scheduled": [
            .english: "Scheduled",
            .simplifiedChinese: "定时",
            .traditionalChinese: "排程",
            .japanese: "スケジュール"
        ],
        "dns_check_source_switch": [
            .english: "On switch",
            .simplifiedChinese: "切换代理时",
            .traditionalChinese: "切換代理時",
            .japanese: "切替時"
        ],
        "dns_result_clear_short": [
            .english: "Clear",
            .simplifiedChinese: "正常",
            .traditionalChinese: "正常",
            .japanese: "問題なし"
        ],
        "dns_result_leak_short": [
            .english: "Possible leak",
            .simplifiedChinese: "可能泄漏",
            .traditionalChinese: "可能洩漏",
            .japanese: "リークの可能性"
        ],
        "dns_result_failed_short": [
            .english: "Failed",
            .simplifiedChinese: "失败",
            .traditionalChinese: "失敗",
            .japanese: "失敗"
        ],
        "webrtc_section": [
            .english: "WebRTC leak Test",
            .simplifiedChinese: "WebRTC 泄漏测试",
            .traditionalChinese: "WebRTC 洩漏測試",
            .japanese: "WebRTC リークテスト"
        ],
        "webrtc_test_url": [
            .english: "Test URL",
            .simplifiedChinese: "测试地址",
            .traditionalChinese: "測試網址",
            .japanese: "テスト URL"
        ],
        "webrtc_open_test": [
            .english: "Open WebRTC test…",
            .simplifiedChinese: "打开 WebRTC 测试…",
            .traditionalChinese: "開啟 WebRTC 測試…",
            .japanese: "WebRTC テストを開く…"
        ],
        "webrtc_hint": [
            .english: "Opens in your default browser. WebRTC is handled by the browser; a system proxy may not apply.",
            .simplifiedChinese: "将在默认浏览器中打开。WebRTC 由浏览器处理，系统代理未必生效。",
            .traditionalChinese: "將在預設瀏覽器中開啟。WebRTC 由瀏覽器處理，系統代理未必生效。",
            .japanese: "デフォルトブラウザで開きます。WebRTC はブラウザ側の機能で、システムプロキシが適用されない場合があります。"
        ],
        "webrtc_last_tested": [
            .english: "Last tested",
            .simplifiedChinese: "上次测试",
            .traditionalChinese: "上次測試",
            .japanese: "前回のテスト"
        ],
        "webrtc_menu": [
            .english: "WebRTC leak test…",
            .simplifiedChinese: "WebRTC 泄漏测试…",
            .traditionalChinese: "WebRTC 洩漏測試…",
            .japanese: "WebRTC リークテスト…"
        ],
        "dns_settings_section": [
            .english: "DNS Leak Check",
            .simplifiedChinese: "DNS 泄漏检查",
            .traditionalChinese: "DNS 洩漏檢查",
            .japanese: "DNS リークチェック"
        ],
        "dns_page_section": [
            .english: "Test page",
            .simplifiedChinese: "测试页面",
            .traditionalChinese: "測試頁面",
            .japanese: "テストページ"
        ],
        "default_tab": [
            .english: "Default Settings tab",
            .simplifiedChinese: "默认设置页",
            .traditionalChinese: "預設設定頁",
            .japanese: "デフォルト設定タブ"
        ],
        "dns_schedule_section": [
            .english: "Automatic",
            .simplifiedChinese: "自动",
            .traditionalChinese: "自動",
            .japanese: "自動"
        ],
        "dns_schedule_enabled": [
            .english: "Run DNS leak check on a schedule",
            .simplifiedChinese: "按计划运行 DNS 泄漏检查",
            .traditionalChinese: "按計畫執行 DNS 洩漏檢查",
            .japanese: "スケジュールで DNS リークチェックを実行"
        ],
        "dns_schedule_every": [
            .english: "Every",
            .simplifiedChinese: "每隔",
            .traditionalChinese: "每隔",
            .japanese: "間隔"
        ],
        "dns_schedule_unit_hours": [
            .english: "Hours",
            .simplifiedChinese: "小时",
            .traditionalChinese: "小時",
            .japanese: "時間"
        ],
        "dns_schedule_unit_days": [
            .english: "Days",
            .simplifiedChinese: "天",
            .traditionalChinese: "天",
            .japanese: "日"
        ],
        "dns_schedule_hint": [
            .english: "Runs quietly in the background. You are notified only if a possible leak is found.",
            .simplifiedChinese: "在后台静默运行。仅在发现可能泄漏时通知您。",
            .traditionalChinese: "在背景靜默執行。僅在發現可能洩漏時通知您。",
            .japanese: "バックグラウンドで静かに実行されます。リークの可能性がある場合のみ通知します。"
        ],
        "dns_check_on_switch": [
            .english: "Check for DNS leak after switching proxy",
            .simplifiedChinese: "切换代理后检查 DNS 泄漏",
            .traditionalChinese: "切換代理後檢查 DNS 洩漏",
            .japanese: "プロキシ切替後に DNS リークをチェック"
        ],
        "dns_check_on_switch_hint": [
            .english: "Runs asynchronously after a successful switch so the UI is not blocked.",
            .simplifiedChinese: "切换成功后异步运行，不阻塞界面。",
            .traditionalChinese: "切換成功後非同步執行，不阻塞介面。",
            .japanese: "切替成功後に非同期実行し、UI をブロックしません。"
        ],
        "dns_schedule_leak_prefix": [
            .english: "Scheduled DNS leak check:",
            .simplifiedChinese: "定时 DNS 泄漏检查：",
            .traditionalChinese: "定時 DNS 洩漏檢查：",
            .japanese: "スケジュール DNS リークチェック："
        ],
        "dns_switch_leak_prefix": [
            .english: "DNS leak check after proxy switch:",
            .simplifiedChinese: "切换代理后的 DNS 泄漏检查：",
            .traditionalChinese: "切換代理後的 DNS 洩漏檢查：",
            .japanese: "プロキシ切替後の DNS リークチェック："
        ],
        "dns_open_interactive": [
            .english: "Open interactive test",
            .simplifiedChinese: "打开交互式测试",
            .traditionalChinese: "開啟互動式測試",
            .japanese: "対話型テストを開く"
        ],
        "dns_blacklist": [
            .english: "Blacklist regions",
            .simplifiedChinese: "黑名单地区",
            .traditionalChinese: "黑名單地區",
            .japanese: "ブラックリスト地域"
        ],
        "run_dns_test": [
            .english: "DNS Leak Check…",
            .simplifiedChinese: "DNS 泄漏检查…",
            .traditionalChinese: "DNS 洩漏檢查…",
            .japanese: "DNS リークチェック…"
        ],
        "run_check": [
            .english: "Run Check",
            .simplifiedChinese: "运行检查",
            .traditionalChinese: "執行檢查",
            .japanese: "チェック実行"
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
            .english: "Loading DNS test page…",
            .simplifiedChinese: "正在加载 DNS 测试页面…",
            .traditionalChinese: "正在載入 DNS 測試頁面…",
            .japanese: "DNS テストページを読み込み中…"
        ],
        "proxy_profiles": [
            .english: "Proxy Profiles",
            .simplifiedChinese: "代理配置",
            .traditionalChinese: "代理設定",
            .japanese: "プロキシプロファイル"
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
        "enable_proxy": [
            .english: "Enable Proxy",
            .simplifiedChinese: "启用代理",
            .traditionalChinese: "啟用代理",
            .japanese: "プロキシを有効にする"
        ],
        "disable_proxy": [
            .english: "Turn Off System Proxy",
            .simplifiedChinese: "关闭系统代理",
            .traditionalChinese: "關閉系統代理",
            .japanese: "システムプロキシをオフ"
        ],
        "turn_off_system_proxy": [
            .english: "Turn Off System Proxy",
            .simplifiedChinese: "关闭系统代理",
            .traditionalChinese: "關閉系統代理",
            .japanese: "システムプロキシをオフ"
        ],
        "turn_on_system_proxy": [
            .english: "Turn On System Proxy",
            .simplifiedChinese: "开启系统代理",
            .traditionalChinese: "開啟系統代理",
            .japanese: "システムプロキシをオン"
        ],
        "dns_label": [
            .english: "DNS",
            .simplifiedChinese: "DNS",
            .traditionalChinese: "DNS",
            .japanese: "DNS"
        ],
        "dns_automatic": [
            .english: "Automatic",
            .simplifiedChinese: "自动",
            .traditionalChinese: "自動",
            .japanese: "自動"
        ],
        "shortcut_toggle_proxy": [
            .english: "⇧⌘P",
            .simplifiedChinese: "⇧⌘P",
            .traditionalChinese: "⇧⌘P",
            .japanese: "⇧⌘P"
        ],
        "shortcut_dns_leak": [
            .english: "⇧⌘L",
            .simplifiedChinese: "⇧⌘L",
            .traditionalChinese: "⇧⌘L",
            .japanese: "⇧⌘L"
        ],
        "shortcut_proxy_details": [
            .english: "⇧⌘I",
            .simplifiedChinese: "⇧⌘I",
            .traditionalChinese: "⇧⌘I",
            .japanese: "⇧⌘I"
        ],
        "shortcut_check_updates": [
            .english: "⇧⌘U",
            .simplifiedChinese: "⇧⌘U",
            .traditionalChinese: "⇧⌘U",
            .japanese: "⇧⌘U"
        ],
        "column_enabled": [
            .english: "Enabled",
            .simplifiedChinese: "启用",
            .traditionalChinese: "啟用",
            .japanese: "有効"
        ],
        "delete_profile_confirmation": [
            .english: "Delete the selected proxy profile?",
            .simplifiedChinese: "要删除所选代理配置吗？",
            .traditionalChinese: "要刪除所選代理設定檔嗎？",
            .japanese: "選択したプロキシプロファイルを削除しますか？"
        ],
        "about": [
            .english: "About…",
            .simplifiedChinese: "关于…",
            .traditionalChinese: "關於…",
            .japanese: "このアプリについて…"
        ],
        "section_status_auto": [
            .english: "Automatic Proxy (PAC)",
            .simplifiedChinese: "自动代理 (PAC)",
            .traditionalChinese: "自動代理 (PAC)",
            .japanese: "自動プロキシ（PAC）"
        ],
        "section_status_manual": [
            .english: "Manual Proxy (HTTP / HTTPS / SOCKS)",
            .simplifiedChinese: "手动代理 (HTTP / HTTPS / SOCKS)",
            .traditionalChinese: "手動代理 (HTTP / HTTPS / SOCKS)",
            .japanese: "手動プロキシ（HTTP / HTTPS / SOCKS）"
        ],
        "section_status_other": [
            .english: "Bypass & DNS",
            .simplifiedChinese: "旁路与 DNS",
            .traditionalChinese: "旁路與 DNS",
            .japanese: "バイパスとDNS"
        ],
        "dns_need_proxy": [
            .english: "No proxy is active. Set a proxy before running the DNS leak test.",
            .simplifiedChinese: "当前未启用代理。请先设置代理再进行 DNS 泄漏测试。",
            .traditionalChinese: "目前未啟用代理。請先設定代理再進行 DNS 洩漏測試。",
            .japanese: "プロキシが有効になっていません。DNSリークテストを実行する前に、プロキシを設定してください。"
        ],
        "settings": [
            .english: "Settings…",
            .simplifiedChinese: "设置…",
            .traditionalChinese: "設定…",
            .japanese: "設定…"
        ],
        "quit": [
            .english: "Quit",
            .simplifiedChinese: "退出",
            .traditionalChinese: "結束",
            .japanese: "を終了"
        ],
        "refresh": [
            .english: "Refresh",
            .simplifiedChinese: "刷新",
            .traditionalChinese: "重新整理",
            .japanese: "更新"
        ],
        "window_section": [
            .english: "Floating window",
            .simplifiedChinese: "浮动窗口",
            .traditionalChinese: "浮動視窗",
            .japanese: "フローティングウィンドウ"
        ],
        "section_current_version": [
            .english: "Current version",
            .simplifiedChinese: "当前版本",
            .traditionalChinese: "目前版本",
            .japanese: "現在のバージョン"
        ],
        "section_automatic_updates": [
            .english: "Automatic updates",
            .simplifiedChinese: "自动更新",
            .traditionalChinese: "自動更新",
            .japanese: "自動更新"
        ],
        "section_github": [
            .english: "GitHub",
            .simplifiedChinese: "GitHub",
            .traditionalChinese: "GitHub",
            .japanese: "GitHub"
        ],
        "section_skipped_version": [
            .english: "Skipped version",
            .simplifiedChinese: "已跳过版本",
            .traditionalChinese: "已略過版本",
            .japanese: "スキップしたバージョン"
        ],
        "language": [
            .english: "Language",
            .simplifiedChinese: "语言",
            .traditionalChinese: "語言",
            .japanese: "言語"
        ],
        "log_level": [
            .english: "Log level",
            .simplifiedChinese: "日志级别",
            .traditionalChinese: "日誌層級",
            .japanese: "ログレベル"
        ],
        "log_level_help": [
            .english: "Controls how much detail is written to the log file and Console. Debug is verbose; Error only records failures.",
            .simplifiedChinese: "控制写入日志文件和 Console 的详细程度。“调试”最详细，“错误”仅记录失败。",
            .traditionalChinese: "控制寫入日誌檔案與 Console 的詳細程度。「除錯」最詳細，「錯誤」僅記錄失敗。",
            .japanese: "ログファイルと Console に書き込む詳細度を制御します。「デバッグ」は詳細、「エラー」は失敗のみ記録します。"
        ],
        "log_level_debug": [
            .english: "Debug",
            .simplifiedChinese: "调试",
            .traditionalChinese: "除錯",
            .japanese: "デバッグ"
        ],
        "log_level_info": [
            .english: "Info",
            .simplifiedChinese: "信息",
            .traditionalChinese: "資訊",
            .japanese: "情報"
        ],
        "log_level_warn": [
            .english: "Warning",
            .simplifiedChinese: "警告",
            .traditionalChinese: "警告",
            .japanese: "警告"
        ],
        "log_level_error": [
            .english: "Error",
            .simplifiedChinese: "错误",
            .traditionalChinese: "錯誤",
            .japanese: "エラー"
        ],
        "log_level_off": [
            .english: "Off",
            .simplifiedChinese: "关闭",
            .traditionalChinese: "關閉",
            .japanese: "オフ"
        ],
        "launch_at_login": [
            .english: "Start at login",
            .simplifiedChinese: "开机时启动",
            .traditionalChinese: "開機時啟動",
            .japanese: "ログイン時に起動"
        ],
        "auto_update": [
            .english: "Auto-check updates",
            .simplifiedChinese: "自动检查更新",
            .traditionalChinese: "自動檢查更新",
            .japanese: "アップデートを自動で確認"
        ],
        "auto_install_updates": [
            .english: "Automatic background updates",
            .simplifiedChinese: "自动后台更新",
            .traditionalChinese: "自動背景更新",
            .japanese: "自動バックグラウンド更新"
        ],
        "auto_install_updates_help": [
            .english: "When enabled, available updates are downloaded and installed without a confirmation dialog.",
            .simplifiedChinese: "启用后，有可用更新时将自动下载并安装，无需确认对话框。",
            .traditionalChinese: "啟用後，有可用更新時將自動下載並安裝，無需確認對話框。",
            .japanese: "有効にすると、利用可能なアップデートを確認ダイアログなしでダウンロードしてインストールします。"
        ],
        "update_schedule": [
            .english: "Schedule",
            .simplifiedChinese: "计划",
            .traditionalChinese: "排程",
            .japanese: "スケジュール"
        ],
        "update_check_interval": [
            .english: "Check interval",
            .simplifiedChinese: "检查间隔",
            .traditionalChinese: "檢查間隔",
            .japanese: "確認間隔"
        ],
        "update_check_time": [
            .english: "Check at",
            .simplifiedChinese: "检查时间",
            .traditionalChinese: "檢查時間",
            .japanese: "確認時刻"
        ],
        "update_interval_daily": [
            .english: "Every day",
            .simplifiedChinese: "每天",
            .traditionalChinese: "每天",
            .japanese: "毎日"
        ],
        "update_interval_weekly": [
            .english: "Every week",
            .simplifiedChinese: "每周",
            .traditionalChinese: "每週",
            .japanese: "毎週"
        ],
        "update_interval_monthly": [
            .english: "Every month",
            .simplifiedChinese: "每月",
            .traditionalChinese: "每月",
            .japanese: "毎月"
        ],
        "check_update": [
            .english: "Check for Updates…",
            .simplifiedChinese: "检查更新…",
            .traditionalChinese: "檢查更新…",
            .japanese: "アップデートを確認…"
        ],
        "update_available": [
            .english: "Update available",
            .simplifiedChinese: "有可用更新",
            .traditionalChinese: "有可用更新",
            .japanese: "アップデートがあります"
        ],
        "up_to_date": [
            .english: "You’re up to date",
            .simplifiedChinese: "已是最新版本",
            .traditionalChinese: "已是最新版本",
            .japanese: "最新バージョンです"
        ],
        /// Full status line including version: "You’re up to date (0.0.13)"
        "up_to_date_format": [
            .english: "You’re up to date (%@)",
            .simplifiedChinese: "已是最新版本（%@）",
            .traditionalChinese: "已是最新版本（%@）",
            .japanese: "最新バージョンです（%@）"
        ],
        "select_then_apply": [
            .english: "Select a proxy, then press Apply. The window stays open.",
            .simplifiedChinese: "选择代理后点击“应用”。窗口不会关闭。",
            .traditionalChinese: "選擇代理後點擊「套用」。視窗不會關閉。",
            .japanese: "プロキシを選択して「適用」を押してください。ウィンドウは閉じません。"
        ],
        "save_config": [
            .english: "Save Config",
            .simplifiedChinese: "保存配置",
            .traditionalChinese: "儲存設定",
            .japanese: "設定を保存"
        ],
        "github_repo": [
            .english: "GitHub repository (owner/name)",
            .simplifiedChinese: "GitHub 仓库 (owner/name)",
            .traditionalChinese: "GitHub 儲存庫 (owner/name)",
            .japanese: "GitHub リポジトリ（owner/name）"
        ],
        "github_repo_confirm_title": [
            .english: "Confirm GitHub Repository",
            .simplifiedChinese: "确认 GitHub 仓库",
            .traditionalChinese: "確認 GitHub 儲存庫",
            .japanese: "GitHub リポジトリの確認"
        ],
        "github_repo_confirm_message": [
            .english: "The repository is changing from “%@” to “%@”. Is the new repository correct?",
            .simplifiedChinese: "仓库将从“%@”更改为“%@”。请确认新仓库是否正确。",
            .traditionalChinese: "儲存庫將從「%@」變更為「%@」。請確認新儲存庫是否正確。",
            .japanese: "リポジトリを「%@」から「%@」に変更します。新しいリポジトリでよろしいですか？"
        ],
        "github_token": [
            .english: "GitHub personal access token (private repo)",
            .simplifiedChinese: "GitHub 个人访问令牌（私有仓库）",
            .traditionalChinese: "GitHub 個人存取權杖（私有儲存庫）",
            .japanese: "GitHub個人アクセストークン（プライベートリポジトリ）"
        ],
        "current_version": [
            .english: "Current version",
            .simplifiedChinese: "当前版本",
            .traditionalChinese: "目前版本",
            .japanese: "現在のバージョン"
        ],
        "no_proxy": [
            .english: "No proxy",
            .simplifiedChinese: "无代理",
            .traditionalChinese: "無代理",
            .japanese: "プロキシなし"
        ],
        "type_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动",
            .traditionalChinese: "手動",
            .japanese: "手動"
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
            .japanese: "混合"
        ],
        "profile_hosted": [
            .english: "Hosted",
            .simplifiedChinese: "托管",
            .traditionalChinese: "託管",
            .japanese: "ホスト型"
        ],
        "profile_hosted_mac": [
            .english: "Hosted Mac",
            .simplifiedChinese: "Mac 托管",
            .traditionalChinese: "Mac 託管",
            .japanese: "Macホスト型"
        ],
        "profile_paid": [
            .english: "Paid",
            .simplifiedChinese: "付费",
            .traditionalChinese: "付費",
            .japanese: "有料"
        ],
        "profile_tun": [
            .english: "TUN",
            .simplifiedChinese: "TUN",
            .traditionalChinese: "TUN",
            .japanese: "TUN"
        ],
        "profiles_help": [
            .english: "Proxies are editable. Initial presets are ordinary proxies and can be changed or removed.",
            .simplifiedChinese: "配置可以编辑。初始预设也是普通配置，可以修改或删除。",
            .traditionalChinese: "設定檔可編輯。初始預設也是一般設定檔，可以修改或刪除。",
            .japanese: "プロファイルは編集できます。初期プリセットも通常のプロファイルで、変更や削除が可能です。"
        ],
        "column_name": [
            .english: "Name",
            .simplifiedChinese: "名称",
            .traditionalChinese: "名稱",
            .japanese: "名前"
        ],
        "column_type": [
            .english: "Type",
            .simplifiedChinese: "类型",
            .traditionalChinese: "類型",
            .japanese: "種類"
        ],
        "column_endpoint": [
            .english: "Endpoint",
            .simplifiedChinese: "地址",
            .traditionalChinese: "端點",
            .japanese: "接続先"
        ],
        "not_configured": [
            .english: "(not configured)",
            .simplifiedChinese: "（未配置）",
            .traditionalChinese: "（未設定）",
            .japanese: "（未設定）"
        ],
                        "move_up": [
            .english: "Up",
            .simplifiedChinese: "上移",
            .traditionalChinese: "上移",
            .japanese: "上へ"
        ],
                "move_down": [
            .english: "Down",
            .simplifiedChinese: "下移",
            .traditionalChinese: "下移",
            .japanese: "下へ"
        ],
        "duplicate": [
            .english: "Duplicate",
            .simplifiedChinese: "复制",
            .traditionalChinese: "複製",
            .japanese: "複製"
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
            .japanese: "プロキシプロファイル"
        ],
        "profile_field_pac_url": [
            .english: "PAC URL",
            .simplifiedChinese: "PAC 网址",
            .traditionalChinese: "PAC 網址",
            .japanese: "PAC URL"
        ],
        "profile_field_manual_endpoint": [
            .english: "Endpoint",
            .simplifiedChinese: "端点",
            .traditionalChinese: "端點",
            .japanese: "エンドポイント"
        ],
        "profile_name": [
            .english: "Name",
            .simplifiedChinese: "名称",
            .traditionalChinese: "名稱",
            .japanese: "名前"
        ],
        // Label only — optional is indicated by caption under the field (HIG), not "(optional)" in the title.
        "profile_dns_optional": [
            .english: "DNS server",
            .simplifiedChinese: "DNS 服务器",
            .traditionalChinese: "DNS 伺服器",
            .japanese: "DNSサーバー"
        ],
        "profile_dns_optional_hint": [
            .english: "Optional. Leave empty to leave system DNS unchanged.",
            .simplifiedChinese: "可选。留空则不修改系统 DNS。",
            .traditionalChinese: "選填。留空則不變更系統 DNS。",
            .japanese: "任意。空欄の場合、システム DNS は変更しません。"
        ],
        "profile_use_proxy_host_as_dns": [
            .english: "Use proxy host as DNS",
            .simplifiedChinese: "使用代理主机作为 DNS",
            .traditionalChinese: "使用代理主機作為 DNS",
            .japanese: "プロキシホストを DNS にする"
        ],
        "profile_use_proxy_host_as_dns_help": [
            .english: "On by default: fills DNS with the proxy host. Uncheck to clear DNS and leave system DNS unchanged.",
            .simplifiedChinese: "默认开启：用代理主机填充 DNS。取消勾选会清空 DNS 并保持系统 DNS 不变。",
            .traditionalChinese: "預設開啟：以代理主機填入 DNS。取消勾選會清空 DNS 並維持系統 DNS 不變。",
            .japanese: "デフォルトでオン：プロキシホストを DNS に入れます。オフにすると DNS を空にし、システム DNS を変更しません。"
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
            .japanese: "ドメイン / CIDR"
        ],
        "new_domain_cidr": [
            .english: "new domain or CIDR",
            .simplifiedChinese: "新域名或 CIDR",
            .traditionalChinese: "新網域或 CIDR",
            .japanese: "新しいドメインまたはCIDR"
        ],
        "apply_bypass": [
            .english: "Apply Bypass List",
            .simplifiedChinese: "应用旁路列表",
            .traditionalChinese: "套用旁路清單",
            .japanese: "バイパスリストを適用"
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
            .japanese: "アップデートをインストール"
        ],
        "update_skip": [
            .english: "Skip This Version",
            .simplifiedChinese: "跳过此版本",
            .traditionalChinese: "略過此版本",
            .japanese: "このバージョンをスキップ"
        ],
        "update_downloading": [
            .english: "Downloading and preparing update…",
            .simplifiedChinese: "正在下载并准备更新…",
            .traditionalChinese: "正在下載並準備更新…",
            .japanese: "アップデートをダウンロードして準備中…"
        ],
        "open_release_page": [
            .english: "Open release page",
            .simplifiedChinese: "打开发行页面",
            .traditionalChinese: "開啟版本發布頁面",
            .japanese: "リリースページを開く"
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
            .japanese: "既定："
        ],
        "github_token_help": [
            .english: "Classic PAT with repo scope. Stored in Keychain. Required for private releases.",
            .simplifiedChinese: "需要具有 repo 权限的经典 PAT。令牌存储在钥匙串中；访问私有发行版时需要。",
            .traditionalChinese: "需要具備 repo 權限的傳統 PAT。權杖儲存在鑰匙圈中；存取私人版本時需要。",
            .japanese: "repoスコープ付きのClassic PATを使用します。Keychainに保存され、プライベートリリースへのアクセスに必要です。"
        ],
        "about_description": [
            .english: "Switch PAC and manual proxies, DNS and bypass rules from the menu bar.",
            .simplifiedChinese: "在菜单栏中切换 PAC 和手动代理、DNS 及旁路规则。",
            .traditionalChinese: "在選單列切換 PAC 與手動代理、DNS 及旁路規則。",
            .japanese: "メニューバーからPACプロキシと手動プロキシ、DNS、バイパスルールを切り替えます。"
        ],
        "release_notes_open_error_title": [
            .english: "Unable to Open Release Notes",
            .simplifiedChinese: "无法打开发行说明",
            .traditionalChinese: "無法開啟版本說明",
            .japanese: "リリースノートを開けません"
        ],
        "release_notes_open_error_message": [
            .english: "The release notes file could not be found or opened.",
            .simplifiedChinese: "找不到或无法打开发行说明文件。",
            .traditionalChinese: "找不到或無法開啟版本說明檔案。",
            .japanese: "リリースノートファイルが見つからないか、開けませんでした。"
        ],
        "show_logs": [
            .english: "Show Logs",
            .simplifiedChinese: "查看日志",
            .traditionalChinese: "檢視記錄",
            .japanese: "ログを表示"
        ],
        "open_config_folder": [
            .english: "Open Config Folder",
            .simplifiedChinese: "打开配置文件夹",
            .traditionalChinese: "開啟設定資料夾",
            .japanese: "設定フォルダを開く"
        ],
        "external_proxy": [
            .english: "External",
            .simplifiedChinese: "外部",
            .traditionalChinese: "外部",
            .japanese: "外部"
        ],
        "external_proxy_detected_title": [
            .english: "External proxy detected",
            .simplifiedChinese: "检测到外部代理",
            .traditionalChinese: "偵測到外部代理",
            .japanese: "外部プロキシを検出"
        ],
        "external_proxy_dns_warning": [
            .english: "Set DNS manually to the correct server IP to avoid DNS leaks or network issues.",
            .simplifiedChinese: "请手动将 DNS 设置为正确的服务器 IP，以避免 DNS 泄漏或网络问题。",
            .traditionalChinese: "請手動將 DNS 設定為正確的伺服器 IP，以避免 DNS 洩漏或網路問題。",
            .japanese: "DNS 漏洩やネットワークの問題を防ぐため、DNS を正しいサーバー IP に手動設定してください。"
        ],
        "external_proxy_dns_hint": [
            .english: "Check DNS (not managed)",
            .simplifiedChinese: "请检查 DNS（未托管）",
            .traditionalChinese: "請檢查 DNS（未託管）",
            .japanese: "DNS を確認（未管理）"
        ],
        "save_external_as_profile": [
            .english: "Save as profile",
            .simplifiedChinese: "保存为配置",
            .traditionalChinese: "儲存為設定檔",
            .japanese: "プロファイルとして保存"
        ],

        "reachability_timeout": [
            .english: "Timed out",
            .simplifiedChinese: "连接超时",
            .traditionalChinese: "連線逾時",
            .japanese: "タイムアウト"
        ],
        "reachability_file_missing": [
            .english: "PAC file not readable",
            .simplifiedChinese: "无法读取 PAC 文件",
            .traditionalChinese: "無法讀取 PAC 檔案",
            .japanese: "PACファイルを読めません"
        ],
        "reachability_http": [
            .english: "HTTP %d",
            .simplifiedChinese: "HTTP %d",
            .traditionalChinese: "HTTP %d",
            .japanese: "HTTP %d"
        ],
        "reachability_failed": [
            .english: "Endpoint unreachable",
            .simplifiedChinese: "端点不可达",
            .traditionalChinese: "端點無法連線",
            .japanese: "エンドポイントに到達できません"
        ],
        "toggle_last_profile": [
            .english: "Toggle Last Profile",
            .simplifiedChinese: "切换上次配置",
            .traditionalChinese: "切換上次設定檔",
            .japanese: "前回のプロファイルを切替"
        ],
        "pac_eval_section": [
            .english: "What would this URL use?",
            .simplifiedChinese: "此 URL 会使用什么？",
            .traditionalChinese: "此 URL 會使用什麼？",
            .japanese: "この URL では何が使われる？"
        ],
        "pac_eval_url_placeholder": [
            .english: "https://example.com/path",
            .simplifiedChinese: "https://example.com/path",
            .traditionalChinese: "https://example.com/path",
            .japanese: "https://example.com/path"
        ],
        "pac_eval_button": [
            .english: "Evaluate",
            .simplifiedChinese: "评估",
            .traditionalChinese: "評估",
            .japanese: "評価"
        ],
        "pac_eval_help": [
            .english: "Read-only. Does not change the system proxy.",
            .simplifiedChinese: "只读预览，不会修改系统代理。",
            .traditionalChinese: "唯讀預覽，不會修改系統代理。",
            .japanese: "参照のみ。システムプロキシは変更しません。"
        ],
        "pac_eval_need_url": [
            .english: "Enter a full URL to evaluate.",
            .simplifiedChinese: "请输入完整 URL。",
            .traditionalChinese: "請輸入完整 URL。",
            .japanese: "評価する URL を入力してください。"
        ],
        "pac_eval_need_pac": [
            .english: "Could not load the PAC script.",
            .simplifiedChinese: "无法加载 PAC 脚本。",
            .traditionalChinese: "無法載入 PAC 指令碼。",
            .japanese: "PACスクリプトを読み込めません。"
        ],
        "pac_eval_running": [
            .english: "Evaluating…",
            .simplifiedChinese: "评估中…",
            .traditionalChinese: "評估中…",
            .japanese: "評価中…"
        ],

        "privacy_history_button": [
            .english: "Privacy Check History",
            .simplifiedChinese: "隐私检查历史",
            .traditionalChinese: "隱私檢查歷史",
            .japanese: "プライバシーチェック履歴"
        ],
        "privacy_history_title": [
            .english: "Privacy Check History",
            .simplifiedChinese: "隐私检查历史",
            .traditionalChinese: "隱私檢查歷史",
            .japanese: "プライバシーチェック履歴"
        ],
        "privacy_history_section": [
            .english: "Privacy History",
            .simplifiedChinese: "隐私历史",
            .traditionalChinese: "隱私歷史",
            .japanese: "プライバシー履歴"
        ],
        "privacy_history_retention": [
            .english: "History retention",
            .simplifiedChinese: "历史记录保留期",
            .traditionalChinese: "歷史記錄保留期限",
            .japanese: "履歴の保存期間"
        ],
        "privacy_remote_section": [
            .english: "Privacy Notifications",
            .simplifiedChinese: "隐私通知",
            .traditionalChinese: "隱私通知",
            .japanese: "プライバシー通知"
        ],
        "privacy_remote_enable": [
            .english: "Enable remote notifications",
            .simplifiedChinese: "启用远程通知",
            .traditionalChinese: "啟用遠端通知",
            .japanese: "リモート通知を有効にする"
        ],
        "privacy_bark_enable": [
            .english: "Enable Bark notifications",
            .simplifiedChinese: "启用 Bark 通知",
            .traditionalChinese: "啟用 Bark 通知",
            .japanese: "Bark 通知を有効にする"
        ],
        "privacy_bark_server": [
            .english: "Bark Server URL",
            .simplifiedChinese: "Bark 服务器 URL",
            .traditionalChinese: "Bark 伺服器 URL",
            .japanese: "Bark サーバー URL"
        ],
        "privacy_bark_key": [
            .english: "Bark Device Key",
            .simplifiedChinese: "Bark 设备密钥",
            .traditionalChinese: "Bark 裝置金鑰",
            .japanese: "Bark デバイスキー"
        ],
        "privacy_bark_insecure_tls": [
            .english: "Allow insecure TLS (self-signed certificates)",
            .simplifiedChinese: "允许不安全 TLS（自签名证书）",
            .traditionalChinese: "允許不安全 TLS（自簽名憑證）",
            .japanese: "安全でない TLS を許可（自己署名証明書）"
        ],
        "privacy_telegram_enable": [
            .english: "Enable Telegram notifications",
            .simplifiedChinese: "启用 Telegram 通知",
            .traditionalChinese: "啟用 Telegram 通知",
            .japanese: "Telegram 通知を有効にする"
        ],
        "privacy_telegram_token": [
            .english: "Telegram Bot Token",
            .simplifiedChinese: "Telegram Bot Token",
            .traditionalChinese: "Telegram Bot Token",
            .japanese: "Telegram Bot トークン"
        ],
        "privacy_telegram_chat": [
            .english: "Telegram Chat ID",
            .simplifiedChinese: "Telegram Chat ID",
            .traditionalChinese: "Telegram Chat ID",
            .japanese: "Telegram チャット ID"
        ],
        "privacy_test_notification": [
            .english: "Test Notification",
            .simplifiedChinese: "测试通知",
            .traditionalChinese: "測試通知",
            .japanese: "テスト通知"
        ],
        "privacy_remote_hint": [
            .english: "Remote alerts are sent when a DNS Leak or WebRTC check finishes with Failed or Error. Credentials are stored in the Keychain and never written to logs. Bark Server URL: use the server base (https://api.day.app or https://bark.example.com) or the full /push endpoint (https://bark.example.com/push).",
            .simplifiedChinese: "当 DNS 泄漏或 WebRTC 检查结果为失败或错误时发送远程通知。凭据保存在钥匙串中，不会写入日志。Bark 服务器 URL：填写服务器根地址（https://api.day.app 或 https://bark.example.com），或完整 /push 地址（https://bark.example.com/push）。",
            .traditionalChinese: "當 DNS 洩漏或 WebRTC 檢查結果為失敗或錯誤時傳送遠端通知。憑證保存在鑰匙圈中，不會寫入日誌。Bark 伺服器 URL：填寫伺服器根位址（https://api.day.app 或 https://bark.example.com），或完整 /push 位址（https://bark.example.com/push）。",
            .japanese: "DNS リークまたは WebRTC チェックが失敗またはエラーで完了したときにリモート通知を送信します。資格情報はキーチェーンに保存され、ログには書き込まれません。Bark サーバー URL はベース（https://api.day.app または https://bark.example.com）か、完全な /push（https://bark.example.com/push）を指定してください。"
        ],
        "privacy_test_no_providers": [
            .english: "No remote providers are enabled. Enable Bark and/or Telegram first.",
            .simplifiedChinese: "未启用任何远程提供方。请先启用 Bark 和/或 Telegram。",
            .traditionalChinese: "尚未啟用任何遠端提供方。請先啟用 Bark 和/或 Telegram。",
            .japanese: "リモートプロバイダーが有効になっていません。先に Bark または Telegram を有効にしてください。"
        ],
        "privacy_test_success": [
            .english: "Delivered",
            .simplifiedChinese: "已送达",
            .traditionalChinese: "已送達",
            .japanese: "配信済み"
        ],
        "privacy_test_failed": [
            .english: "Failed",
            .simplifiedChinese: "失败",
            .traditionalChinese: "失敗",
            .japanese: "失敗"
        ],
        "privacy_days": [
            .english: "days",
            .simplifiedChinese: "天",
            .traditionalChinese: "天",
            .japanese: "日"
        ],
        "privacy_save": [
            .english: "Save",
            .simplifiedChinese: "保存",
            .traditionalChinese: "儲存",
            .japanese: "保存"
        ],
        "privacy_record_passed": [
            .english: "Record Passed",
            .simplifiedChinese: "记录为通过",
            .traditionalChinese: "記錄為通過",
            .japanese: "合格として記録"
        ],
        "privacy_record_failed": [
            .english: "Record Failed",
            .simplifiedChinese: "记录为失败",
            .traditionalChinese: "記錄為失敗",
            .japanese: "失敗として記録"
        ],
        "privacy_record_error": [
            .english: "Record Error",
            .simplifiedChinese: "记录为错误",
            .traditionalChinese: "記錄為錯誤",
            .japanese: "エラーとして記録"
        ],
        "privacy_result_recorded": [
            .english: "WebRTC result recorded: %@",
            .simplifiedChinese: "WebRTC 结果已记录：%@",
            .traditionalChinese: "WebRTC 結果已記錄：%@",
            .japanese: "WebRTC の結果を記録しました：%@"
        ],
        "privacy_result_corrected": [
            .english: "WebRTC result updated: %@",
            .simplifiedChinese: "WebRTC 结果已更正：%@",
            .traditionalChinese: "WebRTC 結果已更正：%@",
            .japanese: "WebRTC の結果を更新しました：%@"
        ],
        "privacy_status": [
            .english: "Privacy",
            .simplifiedChinese: "隐私状态",
            .traditionalChinese: "隱私狀態",
            .japanese: "プライバシー"
        ],
        "privacy_normal": [
            .english: "Normal",
            .simplifiedChinese: "正常",
            .traditionalChinese: "正常",
            .japanese: "正常"
        ],
        "privacy_abnormal": [
            .english: "Abnormal",
            .simplifiedChinese: "异常",
            .traditionalChinese: "異常",
            .japanese: "異常"
        ],
        "privacy_unknown": [
            .english: "Unknown",
            .simplifiedChinese: "未知",
            .traditionalChinese: "未知",
            .japanese: "不明"
        ],
        "privacy_not_checked": [
            .english: "Not checked",
            .simplifiedChinese: "尚未检查",
            .traditionalChinese: "尚未檢查",
            .japanese: "未チェック"
        ],
        "privacy_passed": [
            .english: "Passed",
            .simplifiedChinese: "通过",
            .traditionalChinese: "通過",
            .japanese: "合格"
        ],
        "privacy_failed": [
            .english: "Failed",
            .simplifiedChinese: "失败",
            .traditionalChinese: "失敗",
            .japanese: "失敗"
        ],
        "privacy_error": [
            .english: "Error",
            .simplifiedChinese: "错误",
            .traditionalChinese: "錯誤",
            .japanese: "エラー"
        ],
        "privacy_all_types": [
            .english: "All Types",
            .simplifiedChinese: "所有类型",
            .traditionalChinese: "所有類型",
            .japanese: "すべての種類"
        ],
        "privacy_all_sources": [
            .english: "All Sources",
            .simplifiedChinese: "所有来源",
            .traditionalChinese: "所有來源",
            .japanese: "すべてのソース"
        ],
        "privacy_all_results": [
            .english: "All Results",
            .simplifiedChinese: "所有结果",
            .traditionalChinese: "所有結果",
            .japanese: "すべての結果"
        ],
        "privacy_all_time": [
            .english: "All Time",
            .simplifiedChinese: "全部时间",
            .traditionalChinese: "全部時間",
            .japanese: "すべての期間"
        ],
        "privacy_last24": [
            .english: "Last 24 Hours",
            .simplifiedChinese: "最近 24 小时",
            .traditionalChinese: "最近 24 小時",
            .japanese: "過去 24 時間"
        ],
        "privacy_last7": [
            .english: "Last 7 Days",
            .simplifiedChinese: "最近 7 天",
            .traditionalChinese: "最近 7 天",
            .japanese: "過去 7 日間"
        ],
        "privacy_last30": [
            .english: "Last 30 Days",
            .simplifiedChinese: "最近 30 天",
            .traditionalChinese: "最近 30 天",
            .japanese: "過去 30 日間"
        ],
        "privacy_custom_range": [
            .english: "Custom Range",
            .simplifiedChinese: "自定义范围",
            .traditionalChinese: "自訂範圍",
            .japanese: "期間を指定"
        ],
        "privacy_from": [
            .english: "From",
            .simplifiedChinese: "开始",
            .traditionalChinese: "開始",
            .japanese: "開始"
        ],
        "privacy_to": [
            .english: "To",
            .simplifiedChinese: "结束",
            .traditionalChinese: "結束",
            .japanese: "終了"
        ],
        "privacy_type": [
            .english: "Check Type",
            .simplifiedChinese: "检查类型",
            .traditionalChinese: "檢查類型",
            .japanese: "チェック種類"
        ],
        "privacy_source": [
            .english: "Source",
            .simplifiedChinese: "来源",
            .traditionalChinese: "來源",
            .japanese: "ソース"
        ],
        "privacy_date_time": [
            .english: "Date / Time",
            .simplifiedChinese: "日期 / 时间",
            .traditionalChinese: "日期 / 時間",
            .japanese: "日時"
        ],
        "privacy_result": [
            .english: "Result",
            .simplifiedChinese: "结果",
            .traditionalChinese: "結果",
            .japanese: "結果"
        ],
        "privacy_details": [
            .english: "Details",
            .simplifiedChinese: "详情",
            .traditionalChinese: "詳細資料",
            .japanese: "詳細"
        ],
        "privacy_close": [
            .english: "Close",
            .simplifiedChinese: "关闭",
            .traditionalChinese: "關閉",
            .japanese: "閉じる"
        ],
        "privacy_no_records": [
            .english: "No privacy checks have been recorded yet.",
            .simplifiedChinese: "尚无隐私检查记录。",
            .traditionalChinese: "尚無隱私檢查記錄。",
            .japanese: "プライバシーチェックの履歴はありません。"
        ],
        "privacy_no_matches": [
            .english: "No records match the selected filters.",
            .simplifiedChinese: "没有符合所选筛选条件的记录。",
            .traditionalChinese: "沒有符合所選篩選條件的記錄。",
            .japanese: "選択したフィルターに一致する記録はありません。"
        ],
        "privacy_clear_filters": [
            .english: "Clear Filters",
            .simplifiedChinese: "清除筛选条件",
            .traditionalChinese: "清除篩選條件",
            .japanese: "フィルターをクリア"
        ],
        "privacy_showing": [
            .english: "Showing %d records",
            .simplifiedChinese: "显示 %d 条记录",
            .traditionalChinese: "顯示 %d 筆記錄",
            .japanese: "%d 件を表示"
        ],
        "privacy_details_title": [
            .english: "Privacy Check Details",
            .simplifiedChinese: "隐私检查详情",
            .traditionalChinese: "隱私檢查詳細資料",
            .japanese: "プライバシーチェックの詳細"
        ],
        "privacy_completed": [
            .english: "Completed",
            .simplifiedChinese: "完成时间",
            .traditionalChinese: "完成時間",
            .japanese: "完了日時"
        ],
        "privacy_duration": [
            .english: "Duration",
            .simplifiedChinese: "耗时",
            .traditionalChinese: "耗時",
            .japanese: "所要時間"
        ],
        "privacy_invalid_retention": [
            .english: "Enter a positive whole number of days for history retention.",
            .simplifiedChinese: "请输入大于零的整数作为历史保留天数。",
            .traditionalChinese: "請輸入大於零的整數作為歷史保留天數。",
            .japanese: "履歴の保存日数には正の整数を入力してください。"
        ],
        "privacy_manual": [
            .english: "Manual",
            .simplifiedChinese: "手动",
            .traditionalChinese: "手動",
            .japanese: "手動"
        ],
        "privacy_automatic": [
            .english: "Automatic",
            .simplifiedChinese: "自动",
            .traditionalChinese: "自動",
            .japanese: "自動"
        ],
        "privacy_dns_leak": [
            .english: "DNS Leak",
            .simplifiedChinese: "DNS 泄漏",
            .traditionalChinese: "DNS 洩漏",
            .japanese: "DNSリーク"
        ],
        "privacy_webrtc": [
            .english: "WebRTC leak Test",
            .simplifiedChinese: "WebRTC 泄漏测试",
            .traditionalChinese: "WebRTC 洩漏測試",
            .japanese: "WebRTC リークテスト"
        ],
        "privacy_never": [
            .english: "Never",
            .simplifiedChinese: "从未",
            .traditionalChinese: "從未",
            .japanese: "未実行"
        ],
        "privacy_last_check": [
            .english: "Last Check",
            .simplifiedChinese: "上次检查",
            .traditionalChinese: "上次檢查",
            .japanese: "最終チェック"
        ],
        "privacy_no_records_hint": [
            .english: "Run a DNS Leak or WebRTC check to create a history entry.",
            .simplifiedChinese: "运行 DNS 泄漏或 WebRTC 检查即可创建历史记录。",
            .traditionalChinese: "執行 DNS 洩漏或 WebRTC 檢查即可建立歷史記錄。",
            .japanese: "DNSリークまたはWebRTCチェックを実行すると履歴が作成されます。"
        ],
        "privacy_webrtc_marked": [
            .english: "WebRTC check manually marked %@.",
            .simplifiedChinese: "WebRTC 检查已手动标记为 %@。",
            .traditionalChinese: "WebRTC 檢查已手動標記為 %@。",
            .japanese: "WebRTCチェックを手動で%@として記録しました。"
        ],
        "privacy_webrtc_check": [
            .english: "WebRTC Privacy Check",
            .simplifiedChinese: "WebRTC 隐私检查",
            .traditionalChinese: "WebRTC 隱私檢查",
            .japanese: "WebRTCプライバシーチェック"
        ],
        "support_section": [
            .english: "Support",
            .simplifiedChinese: "支持",
            .traditionalChinese: "支援",
            .japanese: "サポート"
        ],
        "open_log_file": [
            .english: "Open Log File",
            .simplifiedChinese: "打开日志文件",
            .traditionalChinese: "開啟日誌檔案",
            .japanese: "ログファイルを開く"
        ],
        "config_folder_open_error_title": [
            .english: "Unable to Open Config Folder",
            .simplifiedChinese: "无法打开配置文件夹",
            .traditionalChinese: "無法開啟設定資料夾",
            .japanese: "設定フォルダを開けません"
        ],
        "config_folder_open_error_message": [
            .english: "The configuration folder could not be created or opened.",
            .simplifiedChinese: "无法创建或打开配置文件夹。",
            .traditionalChinese: "無法建立或開啟設定資料夾。",
            .japanese: "設定フォルダを作成または開けませんでした。"
        ],
        "logs_open_error_title": [
            .english: "Unable to Open Log File",
            .simplifiedChinese: "无法打开日志文件",
            .traditionalChinese: "無法開啟記錄檔",
            .japanese: "ログファイルを開けません"
        ],
        "logs_open_error_message": [
            .english: "The ProxyManagerApp log file could not be opened.",
            .simplifiedChinese: "无法打开 ProxyManagerApp 日志文件。",
            .traditionalChinese: "無法開啟 ProxyManagerApp 記錄檔。",
            .japanese: "ProxyManagerAppのログファイルを開けませんでした。"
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
            .japanese: "テストページ："
        ],
        "dns_test_explanation": [
            .english: "A possible leak is reported if a blacklisted country or region appears in the results.",
            .simplifiedChinese: "如果结果中出现黑名单国家或地区，则报告为可能泄漏。",
            .traditionalChinese: "如果結果中出現黑名單國家或地區，則會回報可能洩漏。",
            .japanese: "結果にブラックリスト対象の国または地域が含まれる場合、DNSリークの可能性があると判定します。"
        ],
        "dns_test_cancelled": [
            .english: "Test stopped.",
            .simplifiedChinese: "测试已停止。",
            .traditionalChinese: "測試已停止。",
            .japanese: "テストを停止しました。"
        ],
        "dns_test_timeout": [
            .english: "The test page did not finish loading in time. Try another test site.",
            .simplifiedChinese: "测试页面未能在规定时间内加载完成。请尝试其他测试网站。",
            .traditionalChinese: "測試頁面未能在時限內載入完成。請嘗試其他測試網站。",
            .japanese: "テストページの読み込みが時間内に完了しませんでした。別のテストサイトをお試しください。"
        ],
        "dns_custom_url": [
            .english: "Custom URL…",
            .simplifiedChinese: "自定义网址…",
            .traditionalChinese: "自訂網址…",
            .japanese: "カスタムURL…"
        ],
        "dns_check_source": [
            .english: "Checked via %@",
            .simplifiedChinese: "检测来源：%@",
            .traditionalChinese: "檢測來源：%@",
            .japanese: "チェック元：%@"
        ],
        "dns_no_resolvers": [
            .english: "%@ did not report any DNS resolver.",
            .simplifiedChinese: "%@ 未报告任何 DNS 解析器。",
            .traditionalChinese: "%@ 未回報任何 DNS 解析器。",
            .japanese: "%@ はDNSリゾルバーを報告しませんでした。"
        ],
        "dns_test_url": [
            .english: "Test URL",
            .simplifiedChinese: "测试网址",
            .traditionalChinese: "測試網址",
            .japanese: "テストURL"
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
            .japanese: "一致した項目："
        ],
        "dns_result_leak_title": [
            .english: "Possible DNS leak",
            .simplifiedChinese: "可能存在 DNS 泄漏",
            .traditionalChinese: "可能存在 DNS 洩漏",
            .japanese: "DNSリークの可能性"
        ],
        "dns_result_clear_title": [
            .english: "No DNS leak detected",
            .simplifiedChinese: "未检测到 DNS 泄漏",
            .traditionalChinese: "未偵測到 DNS 洩漏",
            .japanese: "DNSリークは検出されませんでした"
        ],
        "dns_result_unknown_title": [
            .english: "DNS check needs attention",
            .simplifiedChinese: "DNS 检查需要注意",
            .traditionalChinese: "DNS 檢查需要留意",
            .japanese: "DNSチェックで確認が必要です"
        ],
        "dns_result_clear_detail": [
            .english: "No blacklisted country or region was found in the results.",
            .simplifiedChinese: "结果中未发现黑名单国家或地区。",
            .traditionalChinese: "結果中未發現黑名單國家或地區。",
            .japanese: "結果にブラックリスト対象の国や地域は見つかりませんでした。"
        ],
        "dns_result_leak_detail": [
            .english: "A blacklisted country or region was found in the results.",
            .simplifiedChinese: "结果中发现黑名单国家或地区。",
            .traditionalChinese: "結果中發現黑名單國家或地區。",
            .japanese: "結果にブラックリスト対象の国または地域が見つかりました。"
        ],
        "dns_invalid_url": [
            .english: "Invalid test URL",
            .simplifiedChinese: "测试网址无效",
            .traditionalChinese: "測試網址無效",
            .japanese: "テストURLが無効です"
        ],
        "dns_load_failed": [
            .english: "Load failed: ",
            .simplifiedChinese: "加载失败：",
            .traditionalChinese: "載入失敗：",
            .japanese: "読み込みに失敗しました："
        ],
        "dns_scrape_failed": [
            .english: "Could not read test results: ",
            .simplifiedChinese: "无法读取测试结果：",
            .traditionalChinese: "無法讀取測試結果：",
            .japanese: "テスト結果を読み取れませんでした："
        ],
        "dns_api_invalid_url": [
            .english: "Invalid DNS test API URL",
            .simplifiedChinese: "DNS 测试 API 网址无效",
            .traditionalChinese: "DNS 測試 API 網址無效",
            .japanese: "DNSテストAPIのURLが無効です"
        ],
        "dns_http_error": [
            .english: "DNS test service returned HTTP ",
            .simplifiedChinese: "DNS 测试服务返回 HTTP ",
            .traditionalChinese: "DNS 測試服務回傳 HTTP ",
            .japanese: "DNSテストサービスが返したHTTPステータス："
        ],
        "dns_alert_title": [
            .english: "DNS Leak Check",
            .simplifiedChinese: "DNS 泄漏检查",
            .traditionalChinese: "DNS 洩漏檢查",
            .japanese: "DNSリークチェック"
        ],
        "dns_possible_leak": [
            .english: "Possible DNS leak detected",
            .simplifiedChinese: "检测到可能的 DNS 泄漏",
            .traditionalChinese: "偵測到可能的 DNS 洩漏",
            .japanese: "DNSリークの可能性が検出されました"
        ],
        "dns_blacklist_label": [
            .english: "Blacklist: ",
            .simplifiedChinese: "黑名单：",
            .traditionalChinese: "黑名單：",
            .japanese: "ブラックリスト："
        ],
        "dns_open_interactive_prompt": [
            .english: "Open the interactive browser test?",
            .simplifiedChinese: "要打开交互式浏览器测试吗？",
            .traditionalChinese: "要開啟互動式瀏覽器測試嗎？",
            .japanese: "ブラウザーでインタラクティブテストを開きますか？"
        ],
        "yes": [
            .english: "Yes",
            .simplifiedChinese: "是",
            .traditionalChinese: "是",
            .japanese: "はい"
        ],
        "no": [
            .english: "No",
            .simplifiedChinese: "否",
            .traditionalChinese: "否",
            .japanese: "いいえ"
        ],
        "profile_name_required": [
            .english: "Name is required.",
            .simplifiedChinese: "必须填写名称。",
            .traditionalChinese: "必須填寫名稱。",
            .japanese: "名前を入力してください。"
        ],
        "profile_pac_invalid": [
            .english: "PAC URL must be an absolute http(s) or file URL.",
            .simplifiedChinese: "PAC 网址必须是绝对 http(s) 或 file 网址。",
            .traditionalChinese: "PAC 網址必須是絕對 http(s) 或 file 網址。",
            .japanese: "PAC URLは絶対URL（http(s)またはfile）で指定してください。"
        ],
        "profile_manual_invalid": [
            .english: "Manual proxy must look like host:port.",
            .simplifiedChinese: "手动代理格式应为 host:port。",
            .traditionalChinese: "手動代理格式應為 host:port。",
            .japanese: "手動プロキシは host:port の形式で入力してください。"
        ],
        "profile_dns_invalid": [
            .english: "DNS must be a valid IP address.",
            .simplifiedChinese: "DNS 必须是有效的 IP 地址。",
            .traditionalChinese: "DNS 必須是有效的 IP 位址。",
            .japanese: "DNSには有効なIPアドレスを入力してください。"
        ],
        "profile_validation_name_required": [
            .english: "Profile name is required.",
            .simplifiedChinese: "必须填写配置名称。",
            .traditionalChinese: "必須填寫設定檔名稱。",
            .japanese: "プロファイル名を入力してください。"
        ],
        "profile_validation_endpoint_required": [
            .english: "Set a PAC URL and/or a manual proxy (host:port).",
            .simplifiedChinese: "请设置 PAC 网址和/或手动代理（host:port）。",
            .traditionalChinese: "請設定 PAC 網址和/或手動代理（host:port）。",
            .japanese: "PAC URLまたは手動プロキシ（host:port）を設定してください。"
        ],
        "profile_validation_proxy_invalid": [
            .english: "Manual proxy must look like host:port.",
            .simplifiedChinese: "手动代理格式应为 host:port。",
            .traditionalChinese: "手動代理格式應為 host:port。",
            .japanese: "手動プロキシは host:port の形式で入力してください。"
        ],
        "profile_validation_dns_invalid": [
            .english: "DNS must be a valid IP address.",
            .simplifiedChinese: "DNS 必须是有效的 IP 地址。",
            .traditionalChinese: "DNS 必須是有效的 IP 位址。",
            .japanese: "DNSには有効なIPアドレスを入力してください。"
        ],
        "update_login_item_error": [
            .english: "Login item error: ",
            .simplifiedChinese: "登录项错误：",
            .traditionalChinese: "登入項目錯誤：",
            .japanese: "ログイン項目のエラー："
        ],
        "update_skipped_version": [
            .english: "Skipped version ",
            .simplifiedChinese: "已跳过版本 ",
            .traditionalChinese: "已略過版本 ",
            .japanese: "バージョンをスキップしました："
        ],
        "update_repo_not_set": [
            .english: " is not set.",
            .simplifiedChinese: "未设置。",
            .traditionalChinese: "未設定。",
            .japanese: "が設定されていません。"
        ],
        "update_not_found": [
            .english: "Release not found (404). Private repository requires a token with repo scope.",
            .simplifiedChinese: "未找到发行版 (404)。私有仓库需要具有 repo 权限的令牌。",
            .traditionalChinese: "找不到版本發布 (404)。私人儲存庫需要具備 repo 權限的權杖。",
            .japanese: "リリースが見つかりません（404）。プライベートリポジトリにはrepoスコープ付きのトークンが必要です。"
        ],
        "update_auth_failed": [
            .english: "GitHub authentication failed (",
            .simplifiedChinese: "GitHub 身份验证失败（",
            .traditionalChinese: "GitHub 驗證失敗（",
            .japanese: "GitHubの認証に失敗しました（"
        ],
        "update_check_token_hint": [
            .english: "). Check the token and its scopes.",
            .simplifiedChinese: "）。请检查令牌和权限范围。",
            .traditionalChinese: "）。請檢查權杖及其權限範圍。",
            .japanese: "）。トークンと権限スコープを確認してください。"
        ],
        "update_http_error": [
            .english: "GitHub returned HTTP ",
            .simplifiedChinese: "GitHub 返回 HTTP ",
            .traditionalChinese: "GitHub 回傳 HTTP ",
            .japanese: "GitHubから返されたHTTPステータス："
        ],
        "update_invalid_tag": [
            .english: "Release tag is not a valid version: ",
            .simplifiedChinese: "发行标签不是有效版本：",
            .traditionalChinese: "版本發布標籤不是有效版本：",
            .japanese: "リリースタグが有効なバージョンではありません："
        ],
        "update_no_package": [
            .english: "No downloadable update package is available.",
            .simplifiedChinese: "没有可下载的更新包。",
            .traditionalChinese: "沒有可下載的更新套件。",
            .japanese: "ダウンロード可能なアップデートパッケージがありません。"
        ],
        "update_installing": [
            .english: "Installing version ",
            .simplifiedChinese: "正在安装版本 ",
            .traditionalChinese: "正在安裝版本 ",
            .japanese: "バージョン "
        ],
        "update_restart_notice": [
            .english: ". The app will restart.",
            .simplifiedChinese: "。应用即将重新启动。",
            .traditionalChinese: "。應用程式即將重新啟動。",
            .japanese: "をインストール中です。アプリを再起動します。"
        ],
        "update_failed": [
            .english: "Update failed: ",
            .simplifiedChinese: "更新失败：",
            .traditionalChinese: "更新失敗：",
            .japanese: "アップデートに失敗しました："
        ],
        "update_authorization_failed": [
            .english: "The installer could not start with administrator authorization (or authorization was canceled). The app was left running.",
            .simplifiedChinese: "安装程序无法通过管理员授权启动（或授权已取消）。应用仍在运行。",
            .traditionalChinese: "安裝程式無法透過管理員授權啟動（或授權已取消）。App 仍在執行。",
            .japanese: "管理者認証でインストーラーを起動できませんでした（または認証がキャンセルされました）。アプリは起動したままです。"
        ],
        "update_notification_title": [
            .english: "ProxyManagerApp update available",
            .simplifiedChinese: "ProxyManagerApp 有可用更新",
            .traditionalChinese: "ProxyManagerApp 有可用更新",
            .japanese: "ProxyManagerAppのアップデートがあります"
        ],
        "update_notification_body": [
            .english: "Version ",
            .simplifiedChinese: "版本 ",
            .traditionalChinese: "版本 ",
            .japanese: "バージョン "
        ],
        "update_ready_to_install": [
            .english: " is ready to install.",
            .simplifiedChinese: " 已可安装。",
            .traditionalChinese: " 已可安裝。",
            .japanese: "をインストールできます。"
        ],
        "update_download_failed": [
            .english: "Download failed (HTTP ",
            .simplifiedChinese: "下载失败 (HTTP ",
            .traditionalChinese: "下載失敗 (HTTP ",
            .japanese: "ダウンロードに失敗しました (HTTP "
        ],
        "update_invalid_archive": [
            .english: "The downloaded release archive could not be extracted.",
            .simplifiedChinese: "无法解压下载的发行压缩包。",
            .traditionalChinese: "無法解壓下載的版本發布壓縮檔。",
            .japanese: "ダウンロードしたリリースアーカイブを展開できませんでした。"
        ],
        "update_invalid_bundle": [
            .english: "The release does not contain the expected app: ",
            .simplifiedChinese: "发行包中不包含预期的应用：",
            .traditionalChinese: "版本發布中不包含預期的應用程式：",
            .japanese: "リリースに必要なアプリが含まれていません："
        ],
        "update_invalid_version": [
            .english: "Downloaded app version is not newer than the installed version: ",
            .simplifiedChinese: "下载的应用版本不高于当前已安装版本：",
            .traditionalChinese: "下載的應用程式版本不高於目前已安裝版本：",
            .japanese: "ダウンロードしたアプリのバージョンがインストール済みのものより新しくありません："
        ],
        "update_install_location": [
            .english: "The update could not be staged. Check available disk space and permissions.",
            .simplifiedChinese: "无法暂存更新。请检查可用磁盘空间和权限。",
            .traditionalChinese: "無法準備更新。請檢查可用磁碟空間及權限。",
            .japanese: "アップデートを準備できませんでした。空きディスク容量とアクセス権を確認してください。"
        ],
        "update_read_only_volume": [
            .english: "Move the app out of the mounted disk image before installing updates.",
            .simplifiedChinese: "安装更新前，请将应用移出已挂载的磁盘映像。",
            .traditionalChinese: "安裝更新前，請將應用程式移出已掛載的磁碟映像。",
            .japanese: "アップデートをインストールする前に、アプリをマウントされたディスクイメージから移動してください。"
        ],
        "update_checksum_missing": [
            .english: "The release has no valid SHA-256 checksum file; installation was refused.",
            .simplifiedChinese: "发行版没有有效的 SHA-256 校验文件，已拒绝安装。",
            .traditionalChinese: "版本發布沒有有效的 SHA-256 checksum 檔案，已拒絕安裝。",
            .japanese: "リリースに有効なSHA-256チェックサムファイルがないため、インストールを中止しました。"
        ],
        "update_checksum_mismatch": [
            .english: "The downloaded archive does not match its SHA-256 checksum and was rejected.",
            .simplifiedChinese: "下载压缩包的 SHA-256 校验值不匹配，已拒绝该文件。",
            .traditionalChinese: "下載壓縮檔的 SHA-256 checksum 不符，已拒絕該檔案。",
            .japanese: "ダウンロードしたアーカイブのSHA-256チェックサムが一致しないため、使用を拒否しました。"
        ],
        "config_safe_mode": [
            .english: "Safe mode: repeated startup failures; using defaults where needed. Previous files are kept under corrupt/ if quarantined.",
            .simplifiedChinese: "安全模式：多次启动失败；必要时使用默认值。已隔离的旧文件保存在 corrupt/ 目录。",
            .traditionalChinese: "安全模式：多次啟動失敗；必要時使用預設值。已隔離的舊檔案保存在 corrupt/ 目錄。",
            .japanese: "セーフモード：起動に繰り返し失敗したため、必要に応じて既定値を使用します。隔離された以前のファイルは corrupt/ に保存されています。"
        ],
        "status_auto": [
            .english: "Auto",
            .simplifiedChinese: "自动",
            .traditionalChinese: "自動",
            .japanese: "自動"
        ],
        "status_bypass": [
            .english: "Bypass",
            .simplifiedChinese: "旁路",
            .traditionalChinese: "旁路",
            .japanese: "バイパス"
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
            .japanese: "有効"
        ],
        "status_disabled": [
            .english: "Disabled",
            .simplifiedChinese: "已停用",
            .traditionalChinese: "已停用",
            .japanese: "無効"
        ],
        "status_empty": [
            .english: "(empty)",
            .simplifiedChinese: "（空）",
            .traditionalChinese: "（空）",
            .japanese: "（空）"
        ],
        "status_no_network": [
            .english: "No active network services detected",
            .simplifiedChinese: "未检测到活动网络服务",
            .traditionalChinese: "未偵測到作用中的網路服務",
            .japanese: "有効なネットワークサービスが見つかりません"
        ],
        "status_loading": [
            .english: "Loading…",
            .simplifiedChinese: "正在加载…",
            .traditionalChinese: "正在載入…",
            .japanese: "読み込み中…"
        ],
        "profile_deleted_summary": [
            .english: "Custom proxy (profile deleted)",
            .simplifiedChinese: "自定义代理（配置已删除）",
            .traditionalChinese: "自訂代理（設定檔已刪除）",
            .japanese: "カスタムプロキシ（プロファイル削除済み）"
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
            .japanese: "プロキシアドレスが無効です（HOST:PORT形式で入力してください）"
        ],
        "proxy_error_no_services": [
            .english: "No active network services found",
            .simplifiedChinese: "未找到活动网络服务",
            .traditionalChinese: "找不到作用中的網路服務",
            .japanese: "有効なネットワークサービスが見つかりません"
        ],
        "proxy_error_empty_pac": [
            .english: "PAC URL cannot be empty",
            .simplifiedChinese: "PAC 网址不能为空",
            .traditionalChinese: "PAC 網址不可為空",
            .japanese: "PAC URLは空欄にできません"
        ],
        "proxy_switched": [
            .english: "Proxy Switched",
            .simplifiedChinese: "代理已切换",
            .traditionalChinese: "代理已切換",
            .japanese: "プロキシを切り替えました"
        ],
        "proxy_cleared": [
            .english: "Proxy Cleared",
            .simplifiedChinese: "代理已清除",
            .traditionalChinese: "代理已清除",
            .japanese: "プロキシを解除しました"
        ],
        "proxy_all_disabled": [
            .english: "All proxies disabled",
            .simplifiedChinese: "所有代理均已停用",
            .traditionalChinese: "所有代理均已停用",
            .japanese: "すべてのプロキシを無効にしました"
        ],
        "config_quarantined": [
            .english: "Quarantined unreadable file: ",
            .simplifiedChinese: "已隔离无法读取的文件：",
            .traditionalChinese: "已隔離無法讀取的檔案：",
            .japanese: "読み込めないファイルを隔離しました："
        ],
        "config_restored": [
            .english: "Restored from backup: ",
            .simplifiedChinese: "已从备份恢复：",
            .traditionalChinese: "已從備份還原：",
            .japanese: "バックアップから復元しました："
        ],
        "config_imported": [
            .english: "Imported from legacy location: ",
            .simplifiedChinese: "已从旧位置导入：",
            .traditionalChinese: "已從舊位置匯入：",
            .japanese: "旧形式の場所からインポートしました："
        ],
        "config_newer_schema": [
            .english: " uses a newer configuration schema (",
            .simplifiedChinese: " 使用较新的配置架构（",
            .traditionalChinese: " 使用較新的設定檔結構（",
            .japanese: " はより新しい設定形式（"
        ],
        "config_schema_loaded": [
            .english: "); loaded without changing its format.",
            .simplifiedChinese: "）；已加载且未更改其格式。",
            .traditionalChinese: "）；已載入且未變更其格式。",
            .japanese: "）です。形式を変更せずに読み込みました。"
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

enum UpdateCheckInterval: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return L10n.t("update_interval_daily")
        case .weekly: return L10n.t("update_interval_weekly")
        case .monthly: return L10n.t("update_interval_monthly")
        }
    }
}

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
    
    /// Floating context menu item ids (tray order). Empty / missing → floatingDefaults.
    @Published var floatingMenuItemIds: [String] {
        didSet { defaults.set(floatingMenuItemIds, forKey: "floatingMenuItemIds") }
    }

    var floatingMenuItemIdSet: Set<SharedMenuItemId> {
        let raw = floatingMenuItemIds
        let parsed = raw.compactMap { SharedMenuItemId(rawValue: $0) }
        if parsed.isEmpty { return Set(SharedMenuItemId.floatingDefaults) }
        return Set(parsed)
    }

    func toggleFloatingMenuItem(_ id: SharedMenuItemId) {
        var set = floatingMenuItemIdSet
        if set.contains(id) {
            set.remove(id)
        } else {
            set.insert(id)
        }
        // Persist in catalog order
        floatingMenuItemIds = SharedMenuItemId.allCases.filter { set.contains($0) }.map(\.rawValue)
    }

    func restoreFloatingMenuItemDefaults() {
        floatingMenuItemIds = SharedMenuItemId.floatingDefaults.map(\.rawValue)
    }

@Published var floatingAlwaysOnTop: Bool {
        didSet { defaults.set(floatingAlwaysOnTop, forKey: "floatingAlwaysOnTop") }
    }
    @Published var autoCheckUpdates: Bool {
        didSet {
            defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates")
            rescheduleAutoUpdateTimer()
        }
    }
    /// Quiet install: after a successful auto-check, download and apply without asking.
    @Published var autoInstallUpdates: Bool {
        didSet { defaults.set(autoInstallUpdates, forKey: "autoInstallUpdates") }
    }
    @Published var autoCheckInterval: UpdateCheckInterval {
        didSet {
            defaults.set(autoCheckInterval.rawValue, forKey: "autoCheckInterval")
            rescheduleAutoUpdateTimer()
        }
    }
    /// Local hour (0–23) for scheduled auto-check.
    @Published var autoCheckHour: Int {
        didSet {
            defaults.set(autoCheckHour, forKey: "autoCheckHour")
            rescheduleAutoUpdateTimer()
        }
    }
    /// Local minute (0–59) for scheduled auto-check.
    @Published var autoCheckMinute: Int {
        didSet {
            defaults.set(autoCheckMinute, forKey: "autoCheckMinute")
            rescheduleAutoUpdateTimer()
        }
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
    /// When enabled, a background DNS leak check runs on a fixed interval.
    @Published var dnsLeakScheduleEnabled: Bool {
        didSet {
            defaults.set(dnsLeakScheduleEnabled, forKey: "dnsLeakScheduleEnabled")
            DnsLeakScheduler.shared.reschedule()
        }
    }
    /// Interval unit for scheduled checks: "hours" or "days".
    @Published var dnsLeakScheduleUnit: String {
        didSet {
            defaults.set(dnsLeakScheduleUnit, forKey: "dnsLeakScheduleUnit")
            DnsLeakScheduler.shared.reschedule()
        }
    }
    /// Interval value (hours or days depending on unit). Clamped 1…168 (hours) or 1…30 (days).
    @Published var dnsLeakScheduleValue: Int {
        didSet {
            defaults.set(dnsLeakScheduleValue, forKey: "dnsLeakScheduleValue")
            DnsLeakScheduler.shared.reschedule()
        }
    }
    /// When enabled, run a background DNS leak check after a successful proxy switch.
    @Published var dnsLeakCheckOnSwitch: Bool {
        didSet { defaults.set(dnsLeakCheckOnSwitch, forKey: "dnsLeakCheckOnSwitch") }
    }

    /// Last completed DNS leak check (any trigger).
    @Published private(set) var dnsLeakLastCheckAt: Date?
    @Published private(set) var dnsLeakLastResult: String = "" // clear | leak | failed
    @Published private(set) var dnsLeakLastSource: String = "" // manual | scheduled | switch

    @Published var webrtcTestURL: String {
        didSet { defaults.set(webrtcTestURL, forKey: "webrtcTestURL") }
    }
    @Published private(set) var webrtcLastTestedAt: Date?
    @Published var privacyHistoryRetentionDays: Int {
        didSet {
            guard privacyHistoryRetentionDays > 0 else {
                privacyHistoryRetentionDays = oldValue
                return
            }
            defaults.set(privacyHistoryRetentionDays, forKey: "privacyHistoryRetentionDays")
            PrivacyCheckHistoryStore.shared.prune(retentionDays: privacyHistoryRetentionDays)
        }
    }

    static let defaultWebRTCTestURL = "https://browserleaks.com/webrtc"

    func recordDnsLeakCheck(
        result: String,
        source: String,
        summary: String = "",
        details: String = "",
        sendNotification: Bool = true
    ) {
        let at = Date()
        dnsLeakLastCheckAt = at
        dnsLeakLastResult = result
        dnsLeakLastSource = source
        defaults.set(at, forKey: "dnsLeakLastCheckAt")
        defaults.set(result, forKey: "dnsLeakLastResult")
        defaults.set(source, forKey: "dnsLeakLastSource")
        let normalizedResult = result == "clear" ? "passed" : (result == "leak" ? "failed" : "error")
        let trigger: String
        switch source {
        case "manual": trigger = "manual"
        case "automatic", "scheduled", "switch": trigger = "automatic"
        default: return
        }
        PrivacyCheckHistoryStore.shared.record(
            type: "dns_leak", source: trigger, result: normalizedResult,
            summary: summary, details: details
        )
        // User cancel must never fire local/remote "abnormal" alerts.
        let looksCancelled = summary == L10n.t("dns_test_cancelled")
            || summary.localizedCaseInsensitiveContains("cancel")
        if sendNotification && !looksCancelled && (normalizedResult == "failed" || normalizedResult == "error") {
            PrivacyRemoteNotificationDispatcher.notifyAbnormal(
                checkType: "dns_leak", result: normalizedResult, summary: summary
            )
        }
    }

    func recordWebRTCCheck(result: String, source: String = "manual", summary: String = "", details: String = "") {
        _ = recordOrCorrectWebRTCCheck(result: result, source: source, summary: summary, details: details)
    }

    /// Records a WebRTC result. If the latest manual webrtc record is recent (within 5 minutes),
    /// updates that record in place so a mistaken click can be corrected without a duplicate.
    /// Returns `true` when an existing record was corrected, `false` when a new one was added.
    @discardableResult
    func recordOrCorrectWebRTCCheck(result: String, source: String = "manual", summary: String = "", details: String = "") -> Bool {
        let at = Date()
        webrtcLastTestedAt = at
        defaults.set(at, forKey: "webrtcLastTestedAt")
        let corrected = PrivacyCheckHistoryStore.shared.recordOrCorrect(
            type: "webrtc", source: source, result: result,
            summary: summary, details: details, withinSeconds: 300
        )
        if result == "failed" || result == "error" {
            let content = UNMutableNotificationContent()
            content.title = L10n.t("privacy_webrtc_check")
            content.body = summary
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: "webrtc-privacy-\(UUID().uuidString)", content: content, trigger: nil
            ))
            PrivacyRemoteNotificationDispatcher.notifyAbnormal(
                checkType: "webrtc", result: result, summary: summary
            )
        }
        return corrected
    }

    func recordWebRTCTestOpened() {
        let at = Date()
        webrtcLastTestedAt = at
        defaults.set(at, forKey: "webrtcLastTestedAt")
    }

    func openWebRTCTest() {
        let raw = webrtcTestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let urlString = raw.isEmpty ? Self.defaultWebRTCTestURL : raw
        if let u = URL(string: urlString), u.scheme == "http" || u.scheme == "https" {
            NSWorkspace.shared.open(u)
            recordWebRTCTestOpened()
        }
    }

    /// Computed interval in seconds for the scheduler.
    var dnsLeakScheduleIntervalSeconds: TimeInterval {
        let unit = dnsLeakScheduleUnit.lowercased()
        let v = max(1, dnsLeakScheduleValue)
        if unit == "days" {
            return TimeInterval(min(30, v) * 24 * 3600)
        }
        return TimeInterval(min(168, v) * 3600)
    }

    /// Minimum log level written to file / Console. Hot-applied via AppLog.setMinLevel.
    @Published var logLevel: LogLevel {
        didSet {
            defaults.set(logLevel.rawValue, forKey: "logLevel")
            AppLog.setMinLevel(logLevel)
        }
    }
    @Published private(set) var privilegedHelperStatus = PrivilegedHelperClient.status

    private let defaults = UserDefaults.standard

    /// Reads the version stamped into the app bundle from the release tag.
    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }

    private init() {
        let langRaw = defaults.string(forKey: "language") ?? AppLanguage.english.rawValue
        language = AppLanguage(rawValue: langRaw) ?? .english
        // Off by default on macOS: an always-on-top window appearing after an upgrade would surprise people.
        showFloatingWindow = defaults.object(forKey: "showFloatingWindow") as? Bool ?? false
        if let stored = defaults.array(forKey: "floatingMenuItemIds") as? [String], !stored.isEmpty {
            floatingMenuItemIds = stored
        } else {
            // didSet does not run during init — persist so Settings save is not required to prime.
            let ids = SharedMenuItemId.floatingDefaults.map(\.rawValue)
            floatingMenuItemIds = ids
            defaults.set(ids, forKey: "floatingMenuItemIds")
        }
        floatingAlwaysOnTop = defaults.object(forKey: "floatingAlwaysOnTop") as? Bool ?? true
        autoCheckUpdates = defaults.object(forKey: "autoCheckUpdates") as? Bool ?? true
        autoInstallUpdates = defaults.object(forKey: "autoInstallUpdates") as? Bool ?? false
        let intervalRaw = defaults.string(forKey: "autoCheckInterval") ?? "daily"
        autoCheckInterval = UpdateCheckInterval(rawValue: intervalRaw) ?? .daily
        autoCheckHour = min(23, max(0, defaults.object(forKey: "autoCheckHour") as? Int ?? 9))
        autoCheckMinute = min(59, max(0, defaults.object(forKey: "autoCheckMinute") as? Int ?? 0))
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
        dnsLeakScheduleEnabled = defaults.object(forKey: "dnsLeakScheduleEnabled") as? Bool ?? false
        dnsLeakScheduleUnit = defaults.string(forKey: "dnsLeakScheduleUnit") ?? "hours"
        let schedVal = defaults.object(forKey: "dnsLeakScheduleValue") as? Int ?? 6
        dnsLeakScheduleValue = max(1, schedVal)
        dnsLeakCheckOnSwitch = defaults.object(forKey: "dnsLeakCheckOnSwitch") as? Bool ?? true
        dnsLeakLastCheckAt = defaults.object(forKey: "dnsLeakLastCheckAt") as? Date
        dnsLeakLastResult = defaults.string(forKey: "dnsLeakLastResult") ?? ""
        dnsLeakLastSource = defaults.string(forKey: "dnsLeakLastSource") ?? ""
        webrtcTestURL = defaults.string(forKey: "webrtcTestURL") ?? Self.defaultWebRTCTestURL
        webrtcLastTestedAt = defaults.object(forKey: "webrtcLastTestedAt") as? Date
        privacyHistoryRetentionDays = max(1, defaults.object(forKey: "privacyHistoryRetentionDays") as? Int ?? 90)
        let storedLevel = LogLevel.from(defaults.string(forKey: "logLevel"))
        logLevel = storedLevel
        AppLog.setMinLevel(storedLevel)
        refreshLaunchAtLoginStatus()
        rescheduleAutoUpdateTimer()
    }

    private var autoUpdateTimer: Timer?

    /// Whether a silent check is due for the configured interval and local time of day.
    func isAutoUpdateDue(now: Date = Date()) -> Bool {
        guard autoCheckUpdates else { return false }
        if let next = nextAutoUpdateDate(now: now) {
            return now >= next
        }
        return false
    }

    /// Next wall-clock time a silent check should run, or nil when auto-check is off.
    func nextAutoUpdateDate(now: Date = Date()) -> Date? {
        guard autoCheckUpdates else { return nil }
        let cal = Calendar.current
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date
        let scheduledToday = cal.date(
            bySettingHour: autoCheckHour, minute: autoCheckMinute, second: 0, of: now
        ) ?? now

        guard let last else {
            // Never checked: due once today's scheduled time has passed (or immediately if already past).
            return scheduledToday
        }

        if autoCheckInterval == .daily, last < scheduledToday {
            return scheduledToday
        }

        var next = cal.date(
            bySettingHour: autoCheckHour, minute: autoCheckMinute, second: 0, of: last
        ) ?? last
        if next <= last {
            switch autoCheckInterval {
            case .daily:
                next = cal.date(byAdding: .day, value: 1, to: next) ?? next
            case .weekly:
                next = cal.date(byAdding: .weekOfYear, value: 1, to: next) ?? next
            case .monthly:
                next = cal.date(byAdding: .month, value: 1, to: next) ?? next
            }
            next = cal.date(
                bySettingHour: autoCheckHour, minute: autoCheckMinute, second: 0, of: next
            ) ?? next
        }
        return next
    }

    private func rescheduleAutoUpdateTimer() {
        autoUpdateTimer?.invalidate()
        autoUpdateTimer = nil
        guard autoCheckUpdates else {
            AppLog.info("Auto update timer stopped (auto-check disabled).")
            return
        }

        let now = Date()
        guard let next = nextAutoUpdateDate(now: now) else {
            AppLog.warning("Auto update timer not armed: could not compute next due time.")
            return
        }

        // Already due (or within 2s): run now, then re-arm for the following interval.
        if next.timeIntervalSince(now) <= 2 {
            AppLog.info("Auto update due now (scheduled \(ISO8601DateFormatter().string(from: next))); starting silent check.")
            Task { @MainActor in
                await self.checkForUpdates(silent: true)
                // lastUpdateCheck advanced inside checkForUpdates — schedule the next occurrence.
                self.rescheduleAutoUpdateTimer()
            }
            return
        }

        // One-shot at the exact local schedule time (not a 15-minute poll).
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                AppLog.info("Auto update timer fired at scheduled time.")
                await self.checkForUpdates(silent: true)
                self.rescheduleAutoUpdateTimer()
            }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        autoUpdateTimer = timer

        let secs = Int(next.timeIntervalSince(now))
        AppLog.info("Auto update timer armed for \(ISO8601DateFormatter().string(from: next)) (in \(secs)s; \(autoCheckInterval.rawValue) at \(String(format: "%02d:%02d", autoCheckHour, autoCheckMinute))).")
    }

    /// Called at app launch so silent checks are not gated on notification permission.
    func runLaunchUpdateCheck() {
        runSilentUpdateCheckIfDue(trigger: "launch")
    }

    /// Shared entry for timer / launch / setting changes. Always leaves an Info breadcrumb when skipped.
    private func runSilentUpdateCheckIfDue(trigger: String) {
        guard autoCheckUpdates else {
            AppLog.info("Silent update check skipped (\(trigger)): auto-check disabled.")
            return
        }
        let now = Date()
        guard isAutoUpdateDue(now: now) else {
            let next = nextAutoUpdateDate(now: now)
            let nextDesc = next.map { ISO8601DateFormatter().string(from: $0) } ?? "n/a"
            AppLog.info("Silent update check skipped (\(trigger)): not due yet (next \(nextDesc)).")
            return
        }
        Task { @MainActor in
            await self.checkForUpdates(silent: true)
        }
    }

    // MARK: Login item (macOS 13+)
    @Published var launchAtLoginMessage = ""
    @Published private(set) var launchAtLoginRegistered = false

    var launchAtLogin: Bool {
        get { launchAtLoginRegistered }
        set {
            launchAtLoginMessage = ""
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                refreshLaunchAtLoginStatus()
            } catch {
                refreshLaunchAtLoginStatus()
                if !launchAtLoginRegistered {
                    launchAtLoginMessage = L10n.t("update_login_item_error") + error.localizedDescription
                }
            }
        }
    }

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        // Requires approval is still a successfully registered login item; helper approval is separate.
        launchAtLoginRegistered = status == .enabled || status == .requiresApproval
        if launchAtLoginRegistered {
            launchAtLoginMessage = ""
        }
    }

    func refreshPrivilegedHelperStatus() {
        privilegedHelperStatus = PrivilegedHelperClient.status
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
        // Silent checks respect the configured interval and time of day.
        if silent, !isAutoUpdateDue() {
            AppLog.info("Update check skipped (silent): not due for the configured schedule yet.")
            return
        }

        let mode = silent ? "silent/scheduled" : "manual"
        let currentVersion = Self.appVersion
        AppLog.info("Update check started (\(mode)), current version \(currentVersion).")

        let repo = githubRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repo.isEmpty, repo.contains("/") else {
            AppLog.warning("Update check aborted: GitHub repository is not set (expected owner/repo).")
            if !silent { updateMessage = L10n.t("github_repo") + L10n.t("update_repo_not_set") }
            return
        }

        isCheckingUpdate = true
        defer { isCheckingUpdate = false }

        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            AppLog.error("Update check aborted: invalid releases URL for repo '\(repo)'.")
            return
        }

        let hasToken = !githubToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        AppLog.info("Fetching latest release from \(url.absoluteString) (auth token \(hasToken ? "present" : "absent")).")

        do {
            let req = githubRequest(url, accept: "application/vnd.github+json")

            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                let detail: String
                if status == 404 {
                    detail = "release or repository not found (404)"
                } else if status == 401 || status == 403 {
                    detail = "authentication failed (\(status)); check token for private repos"
                } else {
                    detail = "HTTP \(status)"
                }
                AppLog.warning("Update check failed for \(repo): \(detail).")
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

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                AppLog.error("Update check failed: response JSON could not be parsed.")
                return
            }
            let tag = (json["tag_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            AppLog.info("Latest release tag from GitHub: '\(tag)'.")
            guard let latest = SemVer(tag) else {
                AppLog.warning("Update check failed: invalid release tag '\(tag)'.")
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
            let assets = json["assets"] as? [[String: Any]] ?? []
            let found = ReleaseSupport.findMacAssets(in: assets)
            downloadAssetURL = found?.zip
            checksumAssetURL = found?.checksum
            if let zip = found?.zip {
                AppLog.info("macOS package asset found: \(zip.lastPathComponent) (checksum companion \(found?.checksum != nil ? "yes" : "no")).")
            } else {
                AppLog.warning("No macOS package asset in release \(version) (looked for \(ReleaseContract.macAsset) / legacy). Asset count=\(assets.count).")
            }

            if latest > current {
                if silent && skippedVersion == version {
                    isUpdateAvailable = false
                    AppLog.info("Update \(version) available but skipped by user preference (silent check).")
                    return
                }
                latestVersion = version
                isUpdateAvailable = true
                updateMessage = "\(L10n.t("update_available")): \(version)"
                updateURL = htmlURL.flatMap { URL(string: $0) }
                if downloadAssetURL == nil {
                    updateMessage += " — \(L10n.t("update_no_package"))"
                    AppLog.warning("Update \(version) is newer than \(current.description) but has no downloadable package.")
                } else {
                    AppLog.info("Update available: \(current.description) → \(version).")
                }
                // Quiet auto-install (Windows AutoUpdate parity): only on scheduled/silent checks.
                if silent, autoInstallUpdates, downloadAssetURL != nil {
                    AppLog.info("Quiet auto-install starting for \(version).")
                    await installUpdate()
                    return
                }
                notifyNewRelease(version: version)
            } else {
                latestVersion = nil
                isUpdateAvailable = false
                updateMessage = L10n.f("up_to_date_format", current.description)
                updateURL = nil
                downloadAssetURL = nil
                checksumAssetURL = nil
                releaseNotes = ""
                AppLog.info("Already up to date (\(current.description); remote \(version)).")
            }
        } catch {
            AppLog.error("Update check error: \(error.localizedDescription)")
            if !silent { updateMessage = error.localizedDescription }
        }
    }

    func installUpdate() async {
        guard isUpdateAvailable, let assetURL = downloadAssetURL else {
            updateMessage = L10n.t("update_no_package")
            return
        }

        isInstallingUpdate = true
        defer { isInstallingUpdate = false }

        AppLog.info("Update install starting (version \(latestVersion ?? "unknown")).")

        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(AppBrand.name)-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workDirectory) }

            // The release must ship a valid SHA-256 companion file; refuse to install without one.
            guard let checksumURL = checksumAssetURL else {
                AppLog.error("Update install refused: SHA-256 checksum asset is missing.")
                throw UpdateError.checksumMissing
            }
            let (sumData, sumResponse) = try await URLSession.shared.data(
                for: githubRequest(checksumURL, accept: "application/octet-stream"))
            guard (sumResponse as? HTTPURLResponse)?.statusCode == 200,
                  let expectedHash = ReleaseChecksum.parseExpected(String(decoding: sumData, as: UTF8.self)) else {
                throw UpdateError.checksumMissing
            }

            let request = githubRequest(assetURL, accept: "application/octet-stream")
            let (archiveURL, response) = try await URLSession.shared.download(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                AppLog.error("Update download failed with HTTP \(status).")
                throw UpdateError.downloadFailed(status)
            }
            guard try ReleaseChecksum.sha256Hex(of: archiveURL) == expectedHash else {
                AppLog.error("Update install refused: SHA-256 checksum mismatch.")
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
            let installerReady = workDirectory.appendingPathComponent("installer-ready")
            let updateLog = AppLog.logFileURL
                .deletingLastPathComponent()
                .appendingPathComponent("update-install.log")
            try FileManager.default.createDirectory(
                at: updateLog.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: updateLog.path) {
                _ = FileManager.default.createFile(atPath: updateLog.path, contents: nil)
            }

            let stageCopy = Process()
            stageCopy.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            stageCopy.arguments = [downloadedApp.path, staging.path]
            try stageCopy.run()
            stageCopy.waitUntilExit()
            guard stageCopy.terminationStatus == 0 else { throw UpdateError.installLocationNotWritable }

            let pid = ProcessInfo.processInfo.processIdentifier
            let command = """
            set -u
            pid=\(pid)
            target=\(shellQuoted(destination.path))
            staged=\(shellQuoted(staging.path))
            ready=\(shellQuoted(installerReady.path))
            log=\(shellQuoted(updateLog.path))
            # Signal only after any required administrator authorization is granted.
            if ! /usr/bin/touch "$ready"; then exit 1; fi
            exec >> "$log" 2>&1
            echo "Starting update install for version \(shellQuoted(downloadedVersion))"
            while /bin/kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.2; done
            launch_app() {
                if [ "$(/usr/bin/id -u)" -eq 0 ]; then
                    console_user=$(/usr/bin/stat -f '%Su' /dev/console)
                    console_uid=$(/usr/bin/id -u "$console_user" 2>/dev/null || echo 0)
                    if [ "$console_uid" -gt 0 ] && [ "$console_user" != "loginwindow" ]; then
                        /bin/launchctl asuser "$console_uid" /usr/bin/sudo -u "$console_user" /usr/bin/open "$target"
                    else
                        /usr/bin/open "$target"
                    fi
                else
                    /usr/bin/open "$target"
                fi
            }
            backup="${target}.backup.$$"
            if ! /bin/mv "$target" "$backup"; then
                echo "Could not move the existing app bundle to its backup location."
                launch_app
                exit 1
            fi
            if /usr/bin/ditto "$staged" "$target" &&
               { [ "${target%/*}" != "/Applications" ] || /usr/sbin/chown -R root:wheel "$target"; } &&
               [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$target/Contents/Info.plist")" = \(shellQuoted(downloadedVersion)) ]; then
                /bin/rm -rf "$backup" "$staged"
                echo "Installed version \(shellQuoted(downloadedVersion))."
                /usr/bin/xattr -cr "$target" 2>/dev/null || true
                # Ask the new app to refresh SMAppService for the new helper CDHash.
                support_dir=""
                if [ "$(/usr/bin/id -u)" -eq 0 ]; then
                    console_user=$(/usr/bin/stat -f '%Su' /dev/console)
                    home=$(/usr/bin/dscl . -read "/Users/$console_user" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')
                    [ -n "$home" ] && support_dir="$home/Library/Application Support/ProxyManagerApp"
                else
                    support_dir="${HOME}/Library/Application Support/ProxyManagerApp"
                fi
                if [ -n "$support_dir" ]; then
                    /bin/mkdir -p "$support_dir"
                    /usr/bin/touch "$support_dir/helper-reregister-needed"
                    if [ "$(/usr/bin/id -u)" -eq 0 ] && [ -n "${console_user:-}" ]; then
                        /usr/sbin/chown -R "$console_user" "$support_dir" 2>/dev/null || true
                    fi
                    echo "Marked helper re-register for next launch."
                fi
                helper_label="com.sakura-osa.ProxyManagerApp.PrivilegedHelper"
                /bin/launchctl kickstart -k "system/${helper_label}" 2>/dev/null \
                    && echo "Privileged helper kickstarted." \
                    || echo "Privileged helper kickstart skipped."
            else
                echo "Install verification failed; restoring the previous app."
                /bin/rm -rf "$target"
                if ! /bin/mv "$backup" "$target"; then
                    echo "ERROR: could not restore the previous app bundle."
                    exit 1
                fi
                launch_app
                exit 1
            fi
            launch_app
            """

            let installer = Process()
            let needsElevation = !FileManager.default.isWritableFile(atPath: destination.path)
                || !FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path)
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

            while installer.isRunning && !FileManager.default.fileExists(atPath: installerReady.path) {
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            guard FileManager.default.fileExists(atPath: installerReady.path) else {
                installer.waitUntilExit()
                throw UpdateError.installerAuthorizationFailed
            }

            AppLog.info("Update install authorized; terminating app to apply \(downloadedVersion).")
            updateMessage = "\(L10n.t("update_installing"))\(downloadedVersion)\(L10n.t("update_restart_notice"))"
            NSApp.terminate(nil)
        } catch {
            AppLog.error("Update install failed: \(error.localizedDescription)")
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
        case installerAuthorizationFailed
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
            case .installerAuthorizationFailed: return L10n.t("update_authorization_failed")
            case .checksumMissing: return L10n.t("update_checksum_missing")
            case .checksumMismatch: return L10n.t("update_checksum_mismatch")
            }
        }
    }
}

// MARK: - Settings window focus

@MainActor
enum KeyboardTabNavigation {
    private static var eventMonitor: Any?

    /// Accessibility identifier on the settings tab content container so we can
    /// locate it in the AppKit view tree after a SwiftUI tab switch.
    static let contentAccessibilityID = "ProxyManagerApp.settingsTabContent"

    static func install() {
        guard eventMonitor == nil else { return }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { note in
            (note.object as? NSWindow)?.recalculateKeyViewLoop()
        }
        NotificationCenter.default.addObserver(
            forName: .settingsTabDidChange,
            object: nil,
            queue: .main
        ) { _ in
            // Wait two turns so SwiftUI has mounted the new tab's controls.
            DispatchQueue.main.async {
                DispatchQueue.main.async {
                    focusSettingsTabContent()
                }
            }
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !NSApp.isFullKeyboardAccessEnabled,
                  event.keyCode == 48,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  let window = event.window,
                  window.isKeyWindow else {
                return event
            }

            window.recalculateKeyViewLoop()
            if event.modifierFlags.contains(.shift) {
                window.selectPreviousKeyView(nil)
            } else {
                window.selectNextKeyView(nil)
            }
            return nil
        }
    }

    /// Move keyboard focus into the selected settings tab's content (not the tab strip).
    static func focusSettingsTabContent() {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: {
            $0.identifier?.rawValue == "main" || $0.title == AppBrand.name
        }) else {
            return
        }
        window.autorecalculatesKeyViewLoop = true
        window.recalculateKeyViewLoop()

        guard let contentRoot = window.contentView else { return }

        // Prefer an explicit content anchor from SwiftUI.
        if let anchor = findView(in: contentRoot, accessibilityID: contentAccessibilityID) {
            if let target = firstKeyView(in: anchor) ?? anchor {
                window.makeFirstResponder(target)
                return
            }
        }

        // Fallback: advance the key view a few times past the tab-strip buttons.
        if let current = window.firstResponder as? NSView {
            var cursor: NSView? = current
            for _ in 0..<8 {
                window.selectNextKeyView(nil)
                let next = window.firstResponder as? NSView
                if next == nil || next === cursor { break }
                cursor = next
                // Stop once we land on a typical content control.
                if next is NSTextField || next is NSButton || next is NSTableView
                    || next is NSPopUpButton || next is NSTextView {
                    // If still a tab-strip button (in the top bar), keep going when possible.
                    let frame = next!.convert(next!.bounds, to: nil)
                    if frame.minY < (window.frame.height - 80) {
                        break
                    }
                }
            }
        } else {
            window.selectNextKeyView(nil)
        }
    }

    private static func findView(in root: NSView, accessibilityID: String) -> NSView? {
        if root.accessibilityIdentifier() == accessibilityID {
            return root
        }
        for child in root.subviews {
            if let found = findView(in: child, accessibilityID: accessibilityID) {
                return found
            }
        }
        return nil
    }

    private static func firstKeyView(in root: NSView) -> NSView? {
        if root.acceptsFirstResponder, root.isDescendant(of: root) {
            // Prefer real controls over plain containers.
            if root is NSTextField || root is NSButton || root is NSTableView
                || root is NSPopUpButton || root is NSTextView || root is NSScrollView {
                return root
            }
        }
        for child in root.subviews {
            if let found = firstKeyView(in: child) {
                return found
            }
        }
        if root.canBecomeKeyView {
            return root
        }
        return nil
    }
}

@MainActor
enum WindowFocus {
    private static var shouldRefreshAfterSystemSettings = false
    private static var shouldReturnToExistingSettingsWindow = false
    private static var didActivateSystemSettings = false
    private static var didBringSettingsWindowForward = false
    private static var systemSettingsObserver: NSObjectProtocol?

    private static let systemSettingsBundleIdentifier = "com.apple.systempreferences"

    static func raiseBackgroundWindowIfNeeded() -> Bool {
        guard let window = NSApp.orderedWindows.first(where: isRaiseable) else {
            return false
        }
        guard !NSApp.isActive || window !== NSApp.keyWindow else {
            return false
        }
        raise(window)
        return true
    }

    static func raiseWindow(identifier: String, title: String) {
        guard let window = NSApp.windows.first(where: {
            ($0.identifier?.rawValue == identifier || $0.title == title) && isRaiseable($0)
        }) else {
            return
        }
        raise(window)
    }

    private static func isRaiseable(_ window: NSWindow) -> Bool {
        guard window.isVisible || window.isMiniaturized else { return false }
        if let panel = window as? NSPanel, panel.styleMask.contains(.nonactivatingPanel) {
            return false
        }
        return true
    }

    private static func raise(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    static func prepareForSystemSettings() {
        stopObservingSystemSettings()
        shouldRefreshAfterSystemSettings = true
        didBringSettingsWindowForward = false
        shouldReturnToExistingSettingsWindow = NSApp.windows.contains {
            $0.title == AppBrand.name && $0.isVisible
        }

        systemSettingsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let bundleIdentifier = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor in
                handleApplicationActivation(bundleIdentifier)
            }
        }
    }

    static func refreshStatusAfterSystemSettings() {
        refreshSystemStatus()
        guard shouldRefreshAfterSystemSettings, didActivateSystemSettings else { return }
        bringExistingSettingsWindowToFront()
        stopObservingSystemSettings()
        shouldRefreshAfterSystemSettings = false
        shouldReturnToExistingSettingsWindow = false
        didBringSettingsWindowForward = false
    }

    private static func handleApplicationActivation(_ bundleIdentifier: String?) {
        guard shouldRefreshAfterSystemSettings, let bundleIdentifier else { return }
        if bundleIdentifier == systemSettingsBundleIdentifier {
            didActivateSystemSettings = true
        } else if didActivateSystemSettings {
            refreshSystemStatus()
            bringExistingSettingsWindowToFront()
            if bundleIdentifier == Bundle.main.bundleIdentifier {
                stopObservingSystemSettings()
                shouldRefreshAfterSystemSettings = false
                shouldReturnToExistingSettingsWindow = false
                didBringSettingsWindowForward = false
            }
        }
    }

    private static func refreshSystemStatus() {
        AppSettings.shared.refreshLaunchAtLoginStatus()
        AppSettings.shared.refreshPrivilegedHelperStatus()
    }

    private static func stopObservingSystemSettings() {
        if let systemSettingsObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(systemSettingsObserver)
            self.systemSettingsObserver = nil
        }
        didActivateSystemSettings = false
    }

    private static func bringExistingSettingsWindowToFront() {
        guard shouldReturnToExistingSettingsWindow,
              !didBringSettingsWindowForward,
              let window = NSApp.windows.first(where: {
                  $0.title == AppBrand.name && $0.isVisible
              })
        else {
            return
        }
        didBringSettingsWindowForward = true
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Re-focus Settings only if it is already visible.
    /// Must not open Settings when the user applied a proxy from the tray.
    static func retainSettingsWindow() {
        raiseVisibleSettingsWindows()
        scheduleSettingsWindowRaise(afterNanoseconds: 400_000_000)
        scheduleSettingsWindowRaise(afterNanoseconds: 1_000_000_000)
    }

    private static func scheduleSettingsWindowRaise(afterNanoseconds delay: UInt64) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: delay)
            raiseVisibleSettingsWindows()
        }
    }

    private static func raiseVisibleSettingsWindows() {
        let visible = NSApp.windows.filter { window in
            let titleMatch = window.title == AppBrand.name
                || window.title.localizedCaseInsensitiveContains("Settings")
            return titleMatch && window.isVisible
        }
        guard !visible.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        visible.forEach { $0.makeKeyAndOrderFront(nil) }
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
