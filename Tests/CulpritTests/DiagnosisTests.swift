import Foundation
import Testing
@testable import CulpritCore

func p(_ loss: Double, _ ms: Double, jitter: Double = 5) -> Ping {
    let n = Int((24 * (1 - loss)).rounded())
    return Ping(sent: 24, times: (0..<n).map { ms + ($0 % 3 == 0 ? jitter : 0) })
}
func s(connected: Bool = true, router: Ping? = p(0, 4), net: Ping = p(0, 35), sites: [String: Double?] = ["a": 0.2, "b": 0.3, "c": 0.2],
       dns: Double? = 30, rssi: Int? = -50, apps: [Traffic] = []) -> Sample {
    Sample(connected: connected, router: router, internet: [net, net], sites: sites, dnsMs: dns, rssi: rssi, apps: apps)
}

struct DiagnosisTests {
    let mail = Traffic(name: "Mail", pids: [1], upMbps: 8, downMbps: 0.1)
    let quiet = Traffic(name: "Slack", pids: [2], upMbps: 0.05, downMbps: 0.1)
    let down: [String: Double?] = ["a": nil, "b": nil, "c": nil]

    @Test func verdicts() {
        #expect(diagnose(s()) == .healthy)
        #expect(diagnose(s(apps: [mail])) == .healthy, "busy but not slow blames nobody")
        #expect(diagnose(s(net: p(0.6, 38), apps: [mail, quiet])) == .app("Mail", uploading: true))
        #expect(diagnose(s(net: p(0.6, 38), apps: [mail]), ignoringApps: true) == .beyondRouter)
        #expect(diagnose(s(net: p(0.6, 38), apps: [quiet])) == .beyondRouter)
        #expect(diagnose(s(net: p(0, 40, jitter: 600), apps: [mail])) == .app("Mail", uploading: true), "delay without loss")
        #expect(diagnose(s(router: p(0.3, 20), net: p(0.3, 60), rssi: -82)) == .weakWiFi)
        #expect(diagnose(s(router: p(0.3, 20), net: p(0.3, 60))) == .localNetwork)
        #expect(diagnose(s(router: p(1, 0))) == .healthy, "router ignores pings")
        #expect(diagnose(s(router: nil)) == .healthy, "router unknown, as on some VPNs")
        #expect(diagnose(s(net: p(1, 0))) == .healthy, "network blocks pings")
        #expect(diagnose(s(net: p(1, 0), sites: ["a": 11.8, "b": 10.1, "c": nil], dns: 1156, apps: [mail])) == .app("Mail", uploading: true), "every ping late")
        #expect(diagnose(s(net: p(1, 0), sites: down)) == .beyondRouter)
        #expect(diagnose(s(dns: nil)) == .dns)
        #expect(diagnose(s(sites: ["a": 0.2, "github.com": nil, "c": 0.2])) == .site("github.com"))
        #expect(diagnose(.offline) == .offline)
    }

    @Test func signInPage() {
        var sample = s(net: p(1, 0), sites: down); sample.signIn = true
        #expect(diagnose(sample) == .signIn)
        sample = s(); sample.signIn = true
        #expect(diagnose(sample) == .healthy, "the web works, so it isn't a sign-in page")
    }

    @Test func vpnClientIsNotBlamedForOtherApps() {
        let vpn = Traffic(name: "FortiClient", pids: [3], upMbps: 8.4, downMbps: 0.1, path: "/Applications/FortiClient.app/Contents/MacOS/FortiClient")
        var sample = s(net: p(0.6, 38), apps: [vpn, mail]); sample.vpn = true
        #expect(diagnose(sample) == .app("Mail", uploading: true))
        sample.apps = [vpn]
        #expect(diagnose(sample) == .beyondRouter)
    }

    @Test func stuckToolIsKilled() {
        let start = Date()
        #expect(Probe.run("/bin/sleep", ["30"], limit: 0.5) == "")
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func trafficCountsOnlyTheIntervalAndMergesHelpers() {
        let out = ",bytes_in,bytes_out,\ncurl.9,999999,999999,\n,bytes_in,bytes_out,\ncurl.9,0,750000,\ncurl.10,0,750000,\nPlex Media Serv.1.2,8,0,\n"
        let t = Probe.parseTraffic(out, seconds: 6) { $0 < 3 ? nil : "/usr/bin/curl" }
        #expect(t.first?.name == "curl")
        #expect(t.first?.pids == [9, 10])
        #expect(abs((t.first?.upMbps ?? 0) - 2) < 0.001)
        #expect(Probe.displayName(path: "/Applications/Firefox.app/Contents/MacOS/plugin-container.app/x") == "Firefox")
    }

    @Test func parsesPingAndRoute() {
        #expect(Probe.parsePing("64 bytes from 1.1.1.1: icmp_seq=0 ttl=55 time=38.1 ms\nRequest timeout for icmp_seq 1\n", sent: 2).loss == 0.5)
        #expect(Probe.field("gateway", in: "    gateway: 10.0.0.1\n  interface: en0") == "10.0.0.1")
        #expect(Probe.field("interface", in: "") == nil)
    }

    @Test func systemServicesCannotBePaused() {
        func app(_ path: String?) -> Traffic { Traffic(name: "x", pids: [1], upMbps: 0, downMbps: 0, path: path) }
        #expect(app("/System/Applications/Mail.app/Contents/MacOS/Mail").canPause)
        #expect(app("/usr/bin/curl").canPause)
        #expect(!app("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder").canPause)
        #expect(!app("/usr/libexec/nsurlsessiond").canPause)
        #expect(!app(nil).canPause)
    }
}
