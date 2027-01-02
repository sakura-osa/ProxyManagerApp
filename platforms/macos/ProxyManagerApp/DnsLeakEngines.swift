import Foundation

// MARK: - Test sites

/// How a DNS leak test site can be driven without a browser.
enum DnsLeakEngine {
    /// No usable API: the page is only loaded in the in-app web view or opened in the browser.
    case none
    /// bash.ws: GET /id, resolve N.{id}.bash.ws, GET /dnsleak/test/{id}?json.
    case bashWs
    /// dnscheck.tools: watch wss://ws.dnscheck.tools/watch/{id}, resolve names containing {id}.
    case dnsCheckTools
    /// ipleak.net: GET https://{40 chars}.ipleak.net/dnsdetect/ returns the resolver that asked.
    case ipLeak
}

struct DnsLeakSite: Identifiable {
    let id: String
    let name: String
    let url: String
    let engine: DnsLeakEngine
}

/// Catalog behind the "Test URL" picker. The stored setting stays a plain URL.
enum DnsLeakSites {
    static let customID = "custom"

    static let all: [DnsLeakSite] = [
        DnsLeakSite(id: "browserleaks", name: "BrowserLeaks", url: "https://browserleaks.com/dns", engine: .none),
        DnsLeakSite(id: "ipleak", name: "ipleak.net", url: "https://ipleak.net/", engine: .ipLeak),
        DnsLeakSite(id: "dnscheck", name: "dnscheck.tools", url: "https://dnscheck.tools/", engine: .dnsCheckTools),
        DnsLeakSite(id: "dnsleaktest-com", name: "DNSLeakTest.com", url: "https://www.dnsleaktest.com/", engine: .none),
        DnsLeakSite(id: "dnsleaktest-org", name: "dnsleaktest.org", url: "https://dnsleaktest.org/dns-leak-test", engine: .none),
        DnsLeakSite(id: "dnsleak-com", name: "DNSLeak.com", url: "https://dnsleak.com/", engine: .none),
        DnsLeakSite(id: "bashws", name: "bash.ws", url: "https://bash.ws/dnsleak", engine: .bashWs),
    ]

    private static func normalize(_ url: String) -> String {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static func find(url: String) -> DnsLeakSite? {
        let n = normalize(url)
        guard !n.isEmpty else { return nil }
        return all.first { normalize($0.url) == n }
    }

    /// Sites the quick check tries, in order: the selected one when it has an API, then the other API-backed sites.
    /// When `preferProxyCompatible` is true (system proxy active), **ipleak is omitted entirely**:
    /// its direct path observes the system resolver, which disagrees with browser/proxy traffic and
    /// produces false "leak" results (e.g. system DNS = local forwarder, proxy resolves cleanly).
    /// The selected page is still what the web view loads and what "open in browser" opens.
    static func quickCheckOrder(forURL url: String, preferProxyCompatible: Bool = false) -> [DnsLeakSite] {
        var order: [DnsLeakSite] = []
        if let site = find(url: url), site.engine != .none {
            if !(preferProxyCompatible && site.engine == .ipLeak) {
                order.append(site)
            }
        }
        // Proxy-compatible engines only when a system proxy is active; never fall back to ipleak.
        let engines: [DnsLeakEngine] = preferProxyCompatible
            ? [.bashWs, .dnsCheckTools]
            : [.bashWs, .dnsCheckTools, .ipLeak]
        for engine in engines where !order.contains(where: { $0.engine == engine }) {
            if let site = all.first(where: { $0.engine == engine }) { order.append(site) }
        }
        return order
    }
}

// MARK: - Detection

struct DnsResolver {
    let ip: String
    let country: String
    let org: String
}

enum DnsLeakError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

private struct ProxyLookupOutcome: Sendable {
    let host: String
    let statusCode: Int?
    let error: String?
    let elapsed: TimeInterval
}

/// A DNS leak test makes this machine resolve unique host names; the site's authoritative DNS server records
/// which resolver asked. For bash.ws / dnscheck.tools, lookups go through the live system proxy/PAC when one
/// is active (browser-equivalent path via `resolveViaProxy`). ipleak.net always uses a direct path and must
/// not be used for an automated verdict while a system proxy is active.
enum DnsLeakEngines {
    // MARK: - Hard cancel (URLSession / WebSocket)

    /// Sessions and sockets created by in-flight detects. `Task.cancel()` alone is cooperative and
    /// often leaves `URLSession.data` / WebSocket receives running until their own timeouts;
    /// `invalidateAndCancel()` tears the connections down immediately when the user hits Cancel.
    private static let inFlightLock = NSLock()
    private static var inFlightSessions: [URLSession] = []
    private static var inFlightSockets: [URLSessionWebSocketTask] = []

    /// Call from the interactive session (and scheduler cancel paths) to stop network work now.
    static func abortInFlightWork(reason: String = "cancel") {
        inFlightLock.lock()
        let sessions = inFlightSessions
        let sockets = inFlightSockets
        inFlightSessions.removeAll(keepingCapacity: false)
        inFlightSockets.removeAll(keepingCapacity: false)
        inFlightLock.unlock()

        for socket in sockets {
            socket.cancel(with: .goingAway, reason: reason.data(using: .utf8))
        }
        for session in sessions {
            session.invalidateAndCancel()
        }
        if !sessions.isEmpty || !sockets.isEmpty {
            AppLog.debug(
                "DNS engines abortInFlightWork reason=\(reason) "
                + "sessions=\(sessions.count) sockets=\(sockets.count)"
            )
        }
    }

    private static func track(session: URLSession) {
        inFlightLock.lock()
        inFlightSessions.append(session)
        inFlightLock.unlock()
    }

    private static func untrack(session: URLSession) {
        inFlightLock.lock()
        inFlightSessions.removeAll { $0 === session }
        inFlightLock.unlock()
    }

    private static func track(socket: URLSessionWebSocketTask) {
        inFlightLock.lock()
        inFlightSockets.append(socket)
        inFlightLock.unlock()
    }

    private static func untrack(socket: URLSessionWebSocketTask) {
        inFlightLock.lock()
        inFlightSockets.removeAll { $0 === socket }
        inFlightLock.unlock()
    }

    /// Fresh session that follows the *current* system proxy (unlike a long-lived shared
    /// session which can keep stale connections after a proxy switch).
    private static func makeSystemProxySession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        // Leave connectionProxyDictionary nil so CFNetwork uses the live system proxy/PAC.
        let session = URLSession(configuration: config)
        track(session: session)
        return session
    }

    static func detect(site: DnsLeakSite) async throws -> [DnsResolver] {
        let t0 = Date()
        AppLog.debug("DNS engine detect START site=\(site.name) engine=\(site.engine) url=\(site.url)")
        try Task.checkCancellation()
        do {
            let resolvers = try await withTimeout(15) { () async throws -> [DnsResolver] in
                switch site.engine {
                case .dnsCheckTools: return try await dnsCheckTools()
                case .ipLeak: return try await ipLeak()
                case .bashWs, .none: return try await bashWs()
                }
            }
            AppLog.debug(
                "DNS engine detect OK site=\(site.name) engine=\(site.engine) "
                + "resolvers=\(resolvers.count) "
                + "ips=\(resolvers.map(\.ip).joined(separator: ",")) "
                + "elapsed=\(String(format: "%.2f", Date().timeIntervalSince(t0)))s"
            )
            return resolvers
        } catch {
            AppLog.debug(
                "DNS engine detect ERROR site=\(site.name) engine=\(site.engine) url=\(site.url) "
                + "elapsed=\(String(format: "%.2f", Date().timeIntervalSince(t0)))s "
                + "Task.isCancelled=\(Task.isCancelled) "
                + "error=\(AppLog.describeError(error))"
            )
            throw error
        }
    }

    // MARK: bash.ws

    private static func bashWs() async throws -> [DnsResolver] {
        let session = makeSystemProxySession()
        let id = try await fetchText("https://bash.ws/id", session: session)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= 32, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            throw DnsLeakError.message("bash.ws returned an invalid test id.")
        }
        AppLog.debug("DNS engine bash.ws test id acquired length=\(id.count)")

        // Match the browser/WKWebView path: load resources through the system proxy so the
        // proxy performs DNS. Bare getaddrinfo uses system DNS only and often yields empty
        // resolvers when a local HTTP/SOCKS proxy (or fake-ip DNS) is active — while manual
        // checks still pass because WebKit goes through the proxy.
        await resolveViaProxy((1...10).map { "\($0).\(id).bash.ws" }, session: session)

        for poll in 1...3 {
            let data = try await fetchData("https://bash.ws/dnsleak/test/\(id)?json", session: session)
            let found = parseBashWs(data)
            AppLog.debug(
                "DNS engine bash.ws result poll=\(poll)/3 responseBytes=\(data.count) "
                + "dnsResolvers=\(found.count)"
            )
            if !found.isEmpty { return found }
            if poll < 3 {
                try await Task.sleep(nanoseconds: 1_000_000_000) // the server may still be collecting the queries
            }
        }
        AppLog.debug("DNS engine bash.ws exhausted result polls with no DNS resolver entries")
        return []
    }

    private static func parseBashWs(_ data: Data) -> [DnsResolver] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            AppLog.debug("DNS engine bash.ws result was not valid JSON")
            return []
        }
        guard let items = json as? [[String: Any]] else {
            AppLog.debug("DNS engine bash.ws result JSON was not an array")
            return []
        }
        let dnsItems = items.filter { string($0["type"]) == "dns" }
        let resolvers = dnsItems.compactMap { item -> DnsResolver? in
            let ip = string(item["ip"])
            guard !ip.isEmpty else { return nil }
            let name = string(item["country_name"])
            let code = string(item["country"])
            let country = (!name.isEmpty && !code.isEmpty && code.count <= 3) ? "\(name) (\(code))" : name
            return DnsResolver(ip: ip, country: country, org: string(item["asn"]))
        }
        AppLog.debug(
            "DNS engine bash.ws parsed records=\(items.count) dnsRecords=\(dnsItems.count) "
            + "resolverRecords=\(resolvers.count)"
        )
        return resolvers
    }

    // MARK: dnscheck.tools

    /// dnscheck.tools streams every DNS query that carries our id over a WebSocket; the source address of each
    /// query is the resolver in use. The names mirror what the site's own page requests.
    private static func dnsCheckTools() async throws -> [DnsResolver] {
        let id = String(UInt32.random(in: 0x1000_0000...0xffff_ffff), radix: 16)
        guard let url = URL(string: "wss://ws.dnscheck.tools/watch/\(id)") else {
            throw DnsLeakError.message("Invalid dnscheck.tools address.")
        }

        AppLog.debug("DNS engine dnscheck.tools WebSocket connecting id=\(id)")
        let session = makeSystemProxySession()
        let socket = session.webSocketTask(with: url)
        track(socket: socket)
        socket.resume()
        defer {
            untrack(socket: socket)
            socket.cancel(with: .goingAway, reason: nil)
        }

        // The pong proves the socket is open, so no query can be missed.
        // Cancellation-aware: aborting the parent task must not hang forever on ping.
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    socket.sendPing { error in
                        if let error { c.resume(throwing: error) } else { c.resume() }
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 10_000_000_000)
                throw DnsLeakError.message("dnscheck.tools WebSocket ping timed out")
            }
            defer { group.cancelAll() }
            try await group.next()!
        }
        try Task.checkCancellation()
        AppLog.debug("DNS engine dnscheck.tools WebSocket ready id=\(id) ping=ok")

        let collector = AddressCollector()
        let reader = Task {
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await socket.receive()
                } catch {
                    if !Task.isCancelled {
                        AppLog.debug(
                            "DNS engine dnscheck.tools WebSocket receive failed id=\(id) "
                            + "error=\(AppLog.describeError(error))"
                        )
                    }
                    return
                }

                var data: Data?
                switch message {
                case .string(let text): data = text.data(using: .utf8)
                case .data(let d): data = d
                @unknown default: break
                }
                guard let data,
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    await collector.recordMalformedMessage()
                    continue
                }
                let ip = string(object["remoteIp"])
                await collector.recordMessage(ip)
            }
        }
        defer { reader.cancel() }

        // Same as bash.ws: trigger name lookups via the system proxy (browser-equivalent path).
        let hosts = ["a", "b", "c", "d"].map { "\($0).\(id)-nxdomain.test.dnscheck.tools" }
        AppLog.debug("DNS engine dnscheck.tools triggering test lookups id=\(id) count=\(hosts.count)")
        await resolveViaProxy(hosts, session: session)
        try await Task.sleep(nanoseconds: 2_000_000_000) // let the last notifications arrive

        let snapshot = await collector.snapshot()
        AppLog.debug(
            "DNS engine dnscheck.tools events id=\(id) validJsonMessages=\(snapshot.messageCount) "
            + "resolverEvents=\(snapshot.resolverEventCount) uniqueResolverIPs=\(snapshot.ips.count) "
            + "malformedMessages=\(snapshot.malformedMessageCount)"
        )
        return await geo(snapshot.ips)
    }

    // MARK: ipleak.net

    /// ipleak.net answers https://{40 chars}.ipleak.net/dnsdetect/ with the address of the resolver that looked the
    /// name up. The request must not go through the proxy, otherwise the proxy would do the lookup.
    private static func ipLeak() async throws -> [DnsResolver] {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]   // empty = no proxy
        config.timeoutIntervalForRequest = 15
        let direct = URLSession(configuration: config)
        track(session: direct)

        var ips: [String] = []
        try await withThrowingTaskGroup(of: String?.self) { group in
            for _ in 0..<3 {
                group.addTask {
                    let body = try await fetchText("https://\(makeSession()).ipleak.net/dnsdetect/", session: direct)
                    return extractIP(body)
                }
            }
            for try await ip in group {
                if let ip, !ips.contains(ip) { ips.append(ip) }
            }
        }
        return await geo(ips)
    }

    private static func makeSession() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<40).map { _ in alphabet.randomElement()! })
    }

    /// The response is a bare address; a JSON object with an "ip" field is accepted as well.
    private static func extractIP(_ body: String) -> String? {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if isIP(text) { return text }
        if let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let ip = string(object["ip"])
            return isIP(ip) ? ip : nil
        }
        return nil
    }

    private static func isIP(_ s: String) -> Bool {
        var v4 = in_addr()
        var v6 = in6_addr()
        return inet_pton(AF_INET, s, &v4) == 1 || inet_pton(AF_INET6, s, &v6) == 1
    }

    // MARK: helpers

    /// Triggers DNS the way a browser does under a system proxy/PAC: issue short HTTP requests
    /// for each hostname so CFNetwork (and the proxy) perform the lookup. NXDOMAIN / connection
    /// failures are expected and ignored — we only need the resolver query to be observed by the
    /// test site. This matches the manual WKWebView path; pure getaddrinfo does not.
    private static func resolveViaProxy(_ hosts: [String], session: URLSession) async {
        AppLog.debug("DNS engine test lookup requests START count=\(hosts.count) route=system-proxy-or-direct")
        let outcomes = await withTaskGroup(of: ProxyLookupOutcome.self) { group in
            for host in hosts {
                group.addTask {
                    let startedAt = Date()
                    // Prefer a plain HTTP URL (as image/script loads on the test pages do).
                    guard let url = URL(string: "http://\(host)/") else {
                        return ProxyLookupOutcome(
                            host: host,
                            statusCode: nil,
                            error: "invalid generated URL",
                            elapsed: Date().timeIntervalSince(startedAt)
                        )
                    }
                    var request = URLRequest(url: url)
                    request.httpMethod = "GET"
                    request.timeoutInterval = 8
                    request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                    do {
                        let (_, response) = try await session.data(for: request)
                        return ProxyLookupOutcome(
                            host: host,
                            statusCode: (response as? HTTPURLResponse)?.statusCode,
                            error: nil,
                            elapsed: Date().timeIntervalSince(startedAt)
                        )
                    } catch {
                        return ProxyLookupOutcome(
                            host: host,
                            statusCode: nil,
                            error: AppLog.describeError(error),
                            elapsed: Date().timeIntervalSince(startedAt)
                        )
                    }
                }
            }

            var outcomes: [ProxyLookupOutcome] = []
            for await outcome in group { outcomes.append(outcome) }
            return outcomes
        }

        for outcome in outcomes.sorted(by: { $0.host < $1.host }) {
            let result: String
            if let statusCode = outcome.statusCode {
                result = "http=\(statusCode)"
            } else if let error = outcome.error {
                result = "error=\(error)"
            } else {
                result = "unexpected-response"
            }
            AppLog.debug(
                "DNS engine test lookup host=\(outcome.host) \(result) "
                + "elapsed=\(String(format: "%.2f", outcome.elapsed))s"
            )
        }
        let failed = outcomes.filter { $0.statusCode == nil }.count
        AppLog.debug(
            "DNS engine test lookup requests END total=\(outcomes.count) "
            + "httpResponses=\(outcomes.count - failed) requestErrors=\(failed)"
        )
    }

    /// Resolves each name with the system resolver (no proxy). Kept for direct-path engines.
    private static func resolve(_ hosts: [String]) async {
        await withTaskGroup(of: Void.self) { group in
            for host in hosts {
                group.addTask { await lookup(host) }
            }
        }
    }

    /// getaddrinfo blocks and cannot be interrupted, so it runs on a dispatch queue and cancelling the task
    /// (or the timeout) simply stops waiting for it.
    private static func lookup(_ host: String) async {
        let gate = ResumeOnce()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                gate.set(c)
                DispatchQueue.global(qos: .userInitiated).async {
                    var hints = addrinfo()
                    hints.ai_socktype = SOCK_STREAM
                    var result: UnsafeMutablePointer<addrinfo>?
                    if getaddrinfo(host, nil, &hints, &result) == 0, let result {
                        freeaddrinfo(result)
                    }
                    gate.finish()
                }
            }
        } onCancel: {
            gate.finish()
        }
    }

    /// Country and network owner of each resolver address (ipinfo.io, no key); order is kept.
    private static func geo(_ ips: [String]) async -> [DnsResolver] {
        await withTaskGroup(of: (Int, DnsResolver).self) { group in
            for (index, ip) in ips.enumerated() {
                group.addTask { (index, await geoOne(ip)) }
            }
            var found: [(Int, DnsResolver)] = []
            for await item in group { found.append(item) }
            return found.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }

    private static func geoOne(_ ip: String) async -> DnsResolver {
        guard let data = try? await fetchData("https://ipinfo.io/\(ip)/json", session: makeSystemProxySession()),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return DnsResolver(ip: ip, country: "", org: "")
        }
        return DnsResolver(ip: ip, country: countryName(string(object["country"])), org: string(object["org"]))
    }

    private static func countryName(_ code: String) -> String {
        let upper = code.uppercased()
        guard upper.count == 2,
              let name = Locale(identifier: "en_US").localizedString(forRegionCode: upper) else { return code }
        return "\(name) (\(upper))"
    }

    private static func string(_ value: Any?) -> String {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return ""
    }

    private static func fetchData(_ urlString: String, session: URLSession) async throws -> Data {
        guard let url = URL(string: urlString) else {
            let err = DnsLeakError.message("Invalid URL: \(urlString)")
            AppLog.debug("DNS engine fetch invalid URL error=\(AppLog.describeError(err))")
            throw err
        }
        var request = URLRequest(url: url)
        request.setValue(AppBrand.name, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let t0 = Date()
        AppLog.debug("DNS engine HTTP GET \(urlString)")
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let elapsed = String(format: "%.2f", Date().timeIntervalSince(t0))
            if status != 200 {
                let err = DnsLeakError.message(L10n.t("dns_http_error") + "\(status)")
                AppLog.debug(
                    "DNS engine HTTP non-200 url=\(urlString) status=\(status) bytes=\(data.count) elapsed=\(elapsed)s "
                    + "error=\(AppLog.describeError(err))"
                )
                throw err
            }
            AppLog.debug("DNS engine HTTP OK url=\(urlString) status=\(status) bytes=\(data.count) elapsed=\(elapsed)s")
            return data
        } catch {
            AppLog.debug(
                "DNS engine HTTP FAIL url=\(urlString) elapsed=\(String(format: "%.2f", Date().timeIntervalSince(t0)))s "
                + "Task.isCancelled=\(Task.isCancelled) "
                + "error=\(AppLog.describeError(error))"
            )
            throw error
        }
    }

    private static func fetchText(_ urlString: String, session: URLSession) async throws -> String {
        String(decoding: try await fetchData(urlString, session: session), as: UTF8.self)
    }

    private static func withTimeout<T>(_ seconds: Double, _ operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try Task.checkCancellation()
                return try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                let err = DnsLeakError.message("Timed out after \(Int(seconds)) s")
                AppLog.debug("DNS engine withTimeout fired after \(Int(seconds))s (operation still running; cancelling)")
                throw err
            }
            // Parent cancel (dialog Cancel / overall timeout) must tear down both the
            // site operation and the timer instead of waiting out the full per-site budget.
            defer { group.cancelAll() }
            do {
                return try await group.next()!
            } catch is CancellationError {
                group.cancelAll()
                throw CancellationError()
            }
        }
    }
}

private actor AddressCollector {
    private var ips: [String] = []
    private var messageCount = 0
    private var resolverEventCount = 0
    private var malformedMessageCount = 0

    func recordMessage(_ ip: String) {
        messageCount += 1
        guard !ip.isEmpty else { return }
        resolverEventCount += 1
        if !ips.contains(ip) { ips.append(ip) }
    }

    func recordMalformedMessage() {
        malformedMessageCount += 1
    }

    func snapshot() -> (ips: [String], messageCount: Int, resolverEventCount: Int, malformedMessageCount: Int) {
        (ips, messageCount, resolverEventCount, malformedMessageCount)
    }
}

/// Resumes a continuation exactly once, from whichever of "work finished" or "cancelled" happens first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var done = false

    func set(_ c: CheckedContinuation<Void, Never>) {
        lock.lock()
        if done {
            lock.unlock()
            c.resume()
        } else {
            continuation = c
            lock.unlock()
        }
    }

    func finish() {
        lock.lock()
        let c = continuation
        continuation = nil
        done = true
        lock.unlock()
        c?.resume()
    }
}
