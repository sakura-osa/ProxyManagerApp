import Foundation
import JavaScriptCore

/// Read-only PAC evaluation: runs FindProxyForURL in an isolated JS context (no network helpers).
enum PacEvaluate {
    enum Outcome {
        case needURL
        case needPAC
        case result(String)
        case failed(String)

        var message: String {
            switch self {
            case .needURL: return L10n.t("pac_eval_need_url")
            case .needPAC: return L10n.t("pac_eval_need_pac")
            case .result(let r): return r
            case .failed(let m): return m
            }
        }
    }

    /// Fetch PAC (http/https/file under config dir) and evaluate FindProxyForURL(url, host).
    static func evaluate(pacURL: String, forURL target: String, timeoutSeconds: TimeInterval = 6) async -> Outcome {
        let pacTrim = pacURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetTrim = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let targetURL = URL(string: targetTrim), targetURL.scheme != nil else {
            return .needURL
        }
        let host = targetURL.host ?? ""

        guard let script = await fetchPACScript(pacTrim, timeoutSeconds: timeoutSeconds) else {
            return .needPAC
        }
        if !script.contains("FindProxyForURL") {
            return .failed(L10n.t("profile_test_not_pac"))
        }

        return await MainActor.run {
            evaluateScript(script, url: targetTrim, host: host)
        }
    }

    private static func fetchPACScript(_ text: String, timeoutSeconds: TimeInterval) async -> String? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "file" {
            let path = url.standardizedFileURL.path
            return try? String(contentsOfFile: path, encoding: .utf8)
        }
        guard ["http", "https"].contains(scheme) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeoutSeconds
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return String(decoding: data.prefix(512 * 1024), as: UTF8.self)
        } catch {
            return nil
        }
    }

    private static func evaluateScript(_ script: String, url: String, host: String) -> Outcome {
        guard let context = JSContext() else {
            return .failed("JavaScriptCore unavailable")
        }
        context.exceptionHandler = { _, exception in
            AppLog.debug("PAC JS exception: \(exception?.toString() ?? "?")")
        }
        // Stub dns helpers so scripts that call them don't throw; return empty / false.
        context.evaluateScript("""
        function dnsResolve(host) { return null; }
        function dnsResolveEx(host) { return null; }
        function isResolvable(host) { return false; }
        function isResolvableEx(host) { return false; }
        function myIpAddress() { return '127.0.0.1'; }
        function myIpAddressEx() { return '127.0.0.1'; }
        function dnsDomainIs(host, domain) {
          return host.toLowerCase().endsWith(domain.toLowerCase());
        }
        function shExpMatch(str, pattern) {
          var re = new RegExp('^' + pattern.replace(/\\./g,'\\\\.').replace(/\\*/g,'.*').replace(/\\?/g,'.') + '$');
          return re.test(str);
        }
        function isInNet(host, pattern, mask) { return false; }
        function localHostOrDomainIs(host, hostdom) {
          return host.toLowerCase() === hostdom.toLowerCase();
        }
        function isPlainHostName(host) { return host.indexOf('.') === -1; }
        function dnsDomainLevels(host) { return host.split('.').length - 1; }
        function weekdayRange() { return true; }
        function dateRange() { return true; }
        function timeRange() { return true; }
        """)
        context.evaluateScript(script)
        if let exception = context.exception {
            return .failed(exception.toString() ?? "PAC script error")
        }
        // Call FindProxyForURL safely with JS string values.
        guard let fn = context.objectForKeyedSubscript("FindProxyForURL"), fn.isObject else {
            return .failed(L10n.t("profile_test_not_pac"))
        }
        let result = fn.call(withArguments: [url, host])
        if let exception = context.exception {
            return .failed(exception.toString() ?? "FindProxyForURL error")
        }
        guard let value = result?.toString(), !value.isEmpty else {
            return .failed("Empty result")
        }
        return .result(value)
    }
}
