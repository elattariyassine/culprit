import CoreWLAN
import Darwin
import Foundation

public enum Probe {
    static let pings = 24
    public static let seconds = 6

    public static func measure() async -> Sample {
        let route = run("/sbin/route", ["-n", "get", "default"])
        guard let interface = field("interface", in: route) else { return .offline }
        let wifi = CWWiFiClient.shared().interface()
        let vpn = interface.hasPrefix("utun") || interface.hasPrefix("ppp") || interface.hasPrefix("ipsec")
        // A VPN takes over the default route; the real router is still on the physical interface.
        let physical = vpn ? wifi?.interfaceName ?? "en0" : interface
        let gateway = vpn ? field("gateway", in: run("/sbin/route", ["-n", "get", "-ifscope", physical, "default"])) : field("gateway", in: route)
        let rssi = wifi?.interfaceName == physical ? wifi?.rssiValue() : nil

        async let router = off { gateway.map { ping($0) } }
        async let a = off { ping("1.1.1.1") }
        async let b = off { ping("8.8.8.8") }
        async let apps = off { traffic() }
        async let dns = off { dnsTime() }
        async let signIn = off { needsSignIn() }
        async let s1 = answerTime("www.google.com")
        async let s2 = answerTime("github.com")
        async let s3 = answerTime("www.apple.com")
        return await Sample(vpn: vpn, signIn: signIn, router: router, internet: [a, b],
                            sites: ["google.com": s1, "github.com": s2, "apple.com": s3],
                            dnsMs: dns, rssi: rssi == 0 ? nil : rssi, apps: apps)
    }

    /// Waits until a paused app's queued data has gone out. Measuring sooner would clear a guilty app:
    /// macOS keeps sending what was queued (11 s seen), then the queue beyond this Mac has to empty too.
    public static func waitUntilQuiet(_ name: String) async -> Bool {
        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline {
            let apps = await off { traffic(over: 1) }
            let rate = apps.first { $0.name == name }
            guard (rate?.upMbps ?? 0) + (rate?.downMbps ?? 0) < 0.1 else { continue }
            // Quick replies again mean the queue is empty. If they never come, the app wasn't the cause:
            // either way the full measurement that follows decides.
            let limit = Date().addingTimeInterval(12)
            while Date() < limit {
                let ping = await off { ping("1.1.1.1", count: 4) }
                if ping.loss == 0, ping.p90 < 200 { break }
            }
            return true
        }
        return false
    }

    /// The name shown for a running process, or nil once it has quit.
    public static func name(of pid: pid_t) -> String? { path(of: pid).map(displayName) }

    static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    /// "…/Firefox.app/Contents/…/plugin-container" → "Firefox", so helpers count toward their app.
    static func displayName(path: String) -> String {
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        let name = parts.last.map(String.init) ?? path
        return services[name] ?? name
    }

    private static let services = [
        "cloudd": "iCloud", "bird": "iCloud Drive", "backupd": "Time Machine", "nsurlsessiond": "Background downloads",
        "softwareupdated": "macOS updates", "mobileassetd": "macOS updates", "photolibraryd": "Photos sync",
        "com.apple.WebKit.Networking": "Safari and web views", "appstoreagent": "App Store", "mDNSResponder": "DNS lookups",
    ]

    /// `nettop -d -L 2` prints totals since launch, then the change over the interval; only the second block counts.
    static func parseTraffic(_ output: String, seconds: Double, path: (pid_t) -> String?) -> [Traffic] {
        var block = 0, apps: [String: Traffic] = [:]
        for line in output.split(separator: "\n") {
            if line.contains("bytes_in") { block += 1; continue }
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard block == 2, f.count >= 3, let down = Double(f[1]), let up = Double(f[2]), down + up > 0,
                  let dot = f[0].lastIndex(of: "."), let pid = pid_t(f[0][f[0].index(after: dot)...]), pid != getpid() else { continue }
            let path = path(pid)
            let name = path.map(displayName) ?? String(f[0][..<dot])
            var app = apps[name] ?? Traffic(name: name, pids: [], upMbps: 0, downMbps: 0, path: path)
            app.pids.append(pid)
            app.upMbps += up * 8 / 1e6 / seconds
            app.downMbps += down * 8 / 1e6 / seconds
            apps[name] = app
        }
        return apps.values.sorted { $0.upMbps + $0.downMbps > $1.upMbps + $1.downMbps }
    }

    static func parsePing(_ output: String, sent: Int) -> Ping {
        Ping(sent: sent, times: output.split(separator: "\n").compactMap { line in
            guard !line.contains("DUP!"), let r = line.range(of: " time=") else { return nil }
            return Double(line[r.upperBound...].prefix { $0 != " " })
        })
    }

    static func field(_ name: String, in route: String) -> String? {
        route.split(separator: "\n").first { $0.contains("\(name):") }?.split(separator: " ").last.map(String.init)
    }

    // MARK: Running things

    private static func traffic(over seconds: Int = seconds) -> [Traffic] {
        parseTraffic(run("/usr/bin/nettop", ["-P", "-d", "-t", "external", "-L", "2", "-s", "\(seconds)", "-x", "-J", "bytes_in,bytes_out"]),
                     seconds: Double(seconds), path: path)
    }

    private static func ping(_ host: String, count: Int = pings) -> Ping {
        parsePing(run("/sbin/ping", ["-n", "-c", "\(count)", "-i", "0.25", "-W", "2000", host]), sent: count)
    }

    /// In-process, so the probe's own requests are easy to leave out of the per-app traffic.
    private static func answerTime(_ host: String) async -> Double? {
        var request = URLRequest(url: URL(string: "https://\(host)/")!, timeoutInterval: 6)
        request.httpMethod = "HEAD"
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 6  // the whole request, not just silence
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let start = Date()
        guard (try? await session.data(for: request)) != nil else { return nil }
        return Date().timeIntervalSince(start)
    }

    /// Apple's own test page says "Success" unless the network swaps in its sign-in page.
    /// Through curl because the app itself may only use HTTPS.
    private static func needsSignIn() -> Bool {
        let page = run("/usr/bin/curl", ["-s", "-L", "-m", "5", signInPage.absoluteString])
        return !page.isEmpty && !page.contains("Success")
    }
    public static let signInPage = URL(string: "http://captive.apple.com/hotspot-detect.html")!

    /// A made-up name can't be cached, so this times the real lookup path. "No such name" is still an answer.
    private static func dnsTime() -> Double? {
        run("/usr/bin/dig", ["+tries=1", "+time=2", "probe-\(UInt32.random(in: 0 ... .max)).example.com"])
            .split(separator: "\n").first { $0.contains("Query time:") }
            .flatMap { Double($0.split(separator: " ").dropLast().last ?? "") }
    }

    /// Killed after `limit` seconds: one stuck tool must not leave the app checking forever.
    static func run(_ path: String, _ args: [String], limit: Double = 15) -> String {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let pid = process.processIdentifier
        let timeout = DispatchWorkItem { kill(pid, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: timeout)
        defer { timeout.cancel() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Blocking work on its own thread, so it can't starve Swift's small thread pool.
    private static func off<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in Thread { c.resume(returning: work()) }.start() }
    }
}
