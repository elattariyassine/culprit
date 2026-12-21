import Foundation

public struct Ping: Sendable {
    public var sent: Int
    public var times: [Double]  // ms
    public init(sent: Int, times: [Double]) { self.sent = sent; self.times = times }

    public var loss: Double { sent == 0 ? 1 : 1 - Double(min(times.count, sent)) / Double(sent) }
    public var best: Double { times.min() ?? .infinity }
    public var typical: Double { percentile(0.5) }
    public var p90: Double { percentile(0.9) }
    private func percentile(_ p: Double) -> Double {
        times.isEmpty ? .infinity : times.sorted()[Int(Double(times.count - 1) * p)]
    }
}

public struct Traffic: Sendable, Identifiable {
    public var name: String
    public var pids: [pid_t]
    public var upMbps: Double
    public var downMbps: Double
    public var path: String?  // executable
    public var id: String { name }
    public init(name: String, pids: [pid_t], upMbps: Double, downMbps: Double, path: String? = nil) {
        self.name = name; self.pids = pids; self.upMbps = upMbps; self.downMbps = downMbps; self.path = path
    }

    /// A VPN client carries every other app's traffic, so it always looks like the biggest user.
    var isVPN: Bool {
        let text = "\(name) \(path ?? "")".lowercased()
        return ["vpn", "wireguard", "tailscale", "forti", "anyconnect", "cisco", "globalprotect", "zscaler", "cloudflare warp", ".systemextension/"].contains { text.contains($0) }
    }

    /// Freezing a system service can hang the whole Mac, so only apps and command-line tools qualify.
    public var canPause: Bool {
        guard let path else { return false }
        return !["/System/Library/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }
}

public struct Sample: Sendable {
    public var connected: Bool
    public var vpn: Bool
    public var signIn: Bool              // the network shows its own sign-in page instead of the web
    public var router: Ping?             // nil: address unknown
    public var internet: [Ping]
    public var sites: [String: Double?]  // seconds to answer; nil: failed
    public var dnsMs: Double?            // nil: no answer
    public var rssi: Int?                // nil: not on Wi-Fi
    public var apps: [Traffic]
    public init(connected: Bool = true, vpn: Bool = false, signIn: Bool = false, router: Ping?, internet: [Ping], sites: [String: Double?],
                dnsMs: Double?, rssi: Int?, apps: [Traffic]) {
        self.connected = connected; self.vpn = vpn; self.signIn = signIn; self.router = router; self.internet = internet
        self.sites = sites; self.dnsMs = dnsMs; self.rssi = rssi; self.apps = apps
    }
    public static let offline = Sample(connected: false, router: nil, internet: [], sites: [:], dnsMs: nil, rssi: nil, apps: [])

    /// The better of the two targets: one bad server is not a bad connection.
    public var bestInternet: Ping? { internet.min { ($0.loss, $0.p90) < ($1.loss, $1.p90) } }

    public var routerLink: Link {
        // Many routers ignore pings, which says nothing about the link.
        guard connected, let router, router.loss < 1 else { return .unknown }
        return router.loss >= 0.08 || router.p90 > 60 ? .bad : .good
    }

    // shortcut: fixed thresholds tuned on one Mac, learn each network's normal latency if false alarms show up
    public var internetLink: Link {
        guard connected else { return .unknown }
        let answers = sites.values.compactMap { $0 }
        guard let ping = bestInternet, !answers.isEmpty else { return .bad }
        // Some networks drop pings while the web works: then pings say nothing. The web must be fast, though:
        // on a jammed link replies come too late to count, which looks the same as blocked.
        if ping.loss == 1, answers.min()! < 1.5 { return .good }
        return ping.loss >= 0.08 || ping.p90 > 250 || ping.p90 - ping.best > 150 ? .bad : .good
    }
}

public enum Link: Sendable { case good, bad, unknown }

public enum Verdict: Equatable, Sendable {
    case offline
    case signIn
    case app(String, uploading: Bool)
    case weakWiFi
    case localNetwork
    case beyondRouter
    case dns
    case site(String)
    case healthy

    public var sentence: String {
        switch self {
        case .offline: "You're not connected to any network."
        case .signIn: "This network wants you to sign in."
        case .app(let name, let up): "\(name) is filling your \(up ? "upload" : "download")."
        case .weakWiFi: "Your Wi-Fi is weak here."
        case .localNetwork: "The trouble is between this Mac and your router."
        case .beyondRouter: "The trouble is beyond your router."
        case .dns: "Site names are slow to look up."
        case .site(let host): "It's only \(host)."
        case .healthy: "Your connection is fine."
        }
    }

    /// What it means and what to do, with the numbers behind it.
    public func detail(_ s: Sample) -> String {
        switch self {
        case .offline: return "Turn on Wi-Fi or plug in a cable, then check again."
        case .signIn: return "You're connected, but it blocks the internet until you use its sign-in page, as in hotels and cafés."
        case .app(let name, let up):
            let app = s.apps.first { $0.name == name }
            let rate = formatMbps(up ? app?.upMbps ?? 0 : app?.downMbps ?? 0)
            return "It's \(up ? "sending" : "receiving") \(rate) Mbps, and everything else waits behind it. \(symptom(s.bestInternet))"
        case .weakWiFi: return "The signal is \(s.rssi ?? 0) dBm and data is getting lost before it reaches the router. Move closer to it."
        case .localNetwork: return "\(symptom(s.router)) Your provider isn't involved. Restart the router, or try a cable."
        case .beyondRouter:
            return "\(symptom(s.bestInternet)) " + (s.vpn
                ? "You're on a VPN: turn it off and check again to rule it out."
                : "No app on this Mac explains it. It's your provider, or another device using the connection.")
        case .dns: return "The connection itself is fine. \(s.dnsMs.map { "A lookup took \(Int($0)) ms." } ?? "Lookups get no answer.") Try another DNS server, such as 1.1.1.1."
        case .site: return "Everything else answers normally, so there's nothing to fix on your side."
        case .healthy: return "Fast replies and nothing lost. If one download is slow, the limit is likely on the other end."
        }
    }
}

private func symptom(_ ping: Ping?) -> String {
    guard let ping, !ping.times.isEmpty else { return "Nothing is getting a reply." }
    let lost = Int((ping.loss * 100).rounded())
    let slow = ping.p90 > 150  // don't blame a delay that is normal
    if slow, lost > 0 { return "Replies take up to \(Int(ping.p90)) ms and \(lost)% never arrive." }
    return lost > 0 ? "\(lost)% of what you send gets no reply." : "Replies take up to \(Int(ping.p90)) ms."
}

public func formatMbps(_ value: Double) -> String {
    value < 0.05 ? "0" : value < 10 ? String(format: "%.1f", value) : String(format: "%.0f", value)
}

public func diagnose(_ s: Sample, ignoringApps: Bool = false) -> Verdict {
    guard s.connected else { return .offline }
    // Every site must fail too: some filters rewrite plain HTTP while the web works.
    if s.signIn, !s.sites.values.contains(where: { $0 != nil }) { return .signIn }
    if s.internetLink == .bad || s.routerLink == .bad {
        if !ignoringApps, let (app, up) = hog(s.vpn ? s.apps.filter { !$0.isVPN } : s.apps) { return .app(app.name, uploading: up) }
        if s.routerLink == .bad { return (s.rssi ?? 0) <= -72 ? .weakWiFi : .localNetwork }
        return .beyondRouter
    }
    if (s.dnsMs ?? .infinity) > 500 { return .dns }
    let failed = s.sites.filter { $0.value == nil }.keys.sorted()
    if let only = failed.first, failed.count == 1 { return .site(only) }
    return .healthy
}

/// The app that dominates one direction with enough traffic to matter. Upload first: it is the smaller pipe.
func hog(_ apps: [Traffic]) -> (Traffic, Bool)? {
    for (rate, floor, up) in [(\Traffic.upMbps, 0.5, true), (\Traffic.downMbps, 3.0, false)] {
        let total = apps.reduce(0) { $0 + $1[keyPath: rate] }
        if let top = apps.max(by: { $0[keyPath: rate] < $1[keyPath: rate] }),
           top[keyPath: rate] >= floor, top[keyPath: rate] >= total / 2 { return (top, up) }
    }
    return nil
}

/// Plain text to paste into a support chat. No addresses or app names beyond the culprit.
public func supportReport(_ s: Sample, verdict: Verdict, at date: Date) -> String {
    func line(_ p: Ping?) -> String {
        guard let p, !p.times.isEmpty else { return "no reply" }
        return String(format: "%.0f%% lost, typical %.0f ms, slow %.0f ms", p.loss * 100, p.typical, p.p90)
    }
    return """
    Connection check, \(date.formatted(date: .abbreviated, time: .standard))
    Result: \(verdict.sentence)
    Mac to router: \(line(s.router))
    Mac to internet (1.1.1.1): \(line(s.internet.first))
    Mac to internet (8.8.8.8): \(line(s.internet.last))
    Wi-Fi signal: \(s.rssi.map { "\($0) dBm" } ?? "not on Wi-Fi")
    DNS lookup: \(s.dnsMs.map { "\(Int($0)) ms" } ?? "no answer")
    Sites: \(s.sites.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.map { String(format: "%.2f s", $0) } ?? "failed")" }.joined(separator: ", "))
    """
}
