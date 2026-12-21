import AppKit
import CulpritCore
import SwiftUI

/// `Culprit --snapshot folder` renders the panel with made-up data in every state, light and dark, then exits.
@MainActor
enum Snapshot {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return false }
        let folder = URL(fileURLWithPath: args[i + 1])
        Task { @MainActor in
            for state in states {
                for dark in [false, true] {
                    let model = Model()
                    model.sample = state.sample
                    model.verdict = diagnose(state.sample)
                    model.checkedAt = Date()  // also keeps the panel from starting a real check
                    state.setUp(model)
                    await render(model, dark: dark, to: folder.appending(path: "\(state.name)-\(dark ? "dark" : "light").png"))
                }
            }
            exit(0)
        }
        return true
    }

    private static func render(_ model: Model, dark: Bool, to url: URL) async {
        let view = NSHostingView(rootView: PanelView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.setFrameSize(NSSize(width: 372, height: 700))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        try? await Task.sleep(for: .milliseconds(250))
        view.layoutSubtreeIfNeeded()
        view.setFrameSize(view.fittingSize)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    nonisolated private static func ping(_ ms: Double, loss: Double = 0, jitter: Double = 6) -> Ping {
        let n = Int((24 * (1 - loss)).rounded())
        return Ping(sent: 24, times: (0..<n).map { ms + ($0 % 4 == 0 ? jitter : 0) })
    }

    nonisolated private static let mail = Traffic(name: "Mail", pids: [], upMbps: 14.6, downMbps: 0.2, path: "/System/Applications/Mail.app/Contents/MacOS/Mail")
    nonisolated private static let music = Traffic(name: "Music", pids: [], upMbps: 0, downMbps: 0.3, path: "/System/Applications/Music.app/Contents/MacOS/Music")
    nonisolated private static let safari = Traffic(name: "Safari", pids: [], upMbps: 0.1, downMbps: 1.2, path: "/Applications/Safari.app/Contents/MacOS/Safari")

    nonisolated private static func sample(router: Ping? = ping(4), net: Ping = ping(35), sites: [Double?] = [0.24, 0.31, 0.22],
                               dns: Double? = 41, rssi: Int? = -52, apps: [Traffic] = [safari, music]) -> Sample {
        Sample(router: router, internet: [net, net], sites: ["google.com": sites[0], "github.com": sites[1], "apple.com": sites[2]],
               dnsMs: dns, rssi: rssi, apps: apps)
    }

    private struct State {
        let name: String, sample: Sample, setUp: (Model) -> Void
        init(_ name: String, _ sample: Sample, setUp: @escaping (Model) -> Void = { _ in }) {
            self.name = name; self.sample = sample; self.setUp = setUp
        }
    }

    // Computed, and its helpers nonisolated: Swift 6.1 crashes compiling this as a stored main-actor table.
    private static var states: [State] { [
        State("first-check", .offline) { $0.sample = nil; $0.verdict = nil; $0.phase = .checking; $0.startedAt = Date().addingTimeInterval(-3) },
        State("healthy", sample()),
        State("app", sample(net: ping(880, loss: 0.17, jitter: 260), sites: [4.1, 5.8, nil], dns: 1187, apps: [mail, safari, music])),
        State("app-confirmed", sample()) { $0.pausedApp = "Mail"; $0.proof = .confirmed("Mail") },
        State("app-cleared", sample(net: ping(60, loss: 0.55, jitter: 40), sites: [2.4, 3.1, 2.2])) { $0.proof = .cleared("Mail") },
        State("weak-wifi", sample(router: ping(48, loss: 0.25, jitter: 90), net: ping(110, loss: 0.3), sites: [2.4, 1.9, 2.8], rssi: -81)),
        State("beyond-router", sample(net: ping(38, loss: 0.62), sites: [3.2, nil, 4.8])),
        State("dns", sample(dns: nil)),
        State("site", sample(sites: [0.24, nil, 0.22])),
        State("sign-in", Sample(signIn: true, router: ping(6), internet: [ping(1, loss: 1), ping(1, loss: 1)], sites: ["google.com": nil, "github.com": nil, "apple.com": nil], dnsMs: 38, rssi: -55, apps: [])),
        State("offline", .offline),
    ] }
}
