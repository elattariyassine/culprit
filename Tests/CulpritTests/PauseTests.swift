import AppKit
import CulpritCore
import SwiftUI
import Testing
@testable import Culprit

/// Pausing uses real signals on a real child process; only the network measurements are made up.
@MainActor
struct PauseTests {
    func child() throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["60"]
        try p.run()
        return p
    }
    func state(_ p: Process) -> String {
        let ps = Process(), out = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-o", "stat=", "-p", "\(p.processIdentifier)"]
        ps.standardOutput = out
        try? ps.run()
        ps.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
    func jam(_ p: Process, name: String = "sleep") -> Sample {
        s(net: p_(0.4), apps: [Traffic(name: name, pids: [p.processIdentifier], upMbps: 9, downMbps: 0, path: "/bin/sleep")])
    }
    func p_(_ loss: Double) -> Ping { p(loss, 40) }

    @Test func culpritStaysPausedUntilResumed() async throws {
        let c = try child(); defer { c.terminate() }
        var samples = [jam(c), s(), s()]
        let model = Model(measure: { samples.removeFirst() }, waitUntilQuiet: { _ in true })
        await model.check()
        #expect(model.verdict == .app("sleep", uploading: true))
        await model.pauseAndProve()
        #expect(model.proof == .confirmed("sleep"))
        #expect(state(c).hasPrefix("T"), "still frozen")
        await model.resumeAndCheck()
        #expect(!state(c).hasPrefix("T"), "running again")
        #expect(model.pausedApp == nil && model.proof == nil)
    }

    @Test func innocentAppIsResumed() async throws {
        let c = try child(); defer { c.terminate() }
        var samples = [jam(c), s(net: p_(0.5))]
        let model = Model(measure: { samples.removeFirst() }, waitUntilQuiet: { _ in true })
        await model.check()
        await model.pauseAndProve()
        #expect(model.proof == .cleared("sleep"))
        #expect(model.verdict == .beyondRouter)
        #expect(!state(c).hasPrefix("T"))
    }

    @Test func appThatNeverGoesQuietIsResumed() async throws {
        let c = try child(); defer { c.terminate() }
        let sample = jam(c)
        let model = Model(measure: { sample }, waitUntilQuiet: { _ in false })
        await model.check()
        await model.pauseAndProve()
        #expect(model.proof == .inconclusive("sleep"))
        #expect(!state(c).hasPrefix("T"))
    }

    @Test func forceQuitWhilePausedResumesTheApp() async throws {
        let c = try child(), culprit = try child(); defer { c.terminate() }
        let dog = try #require(Model.startWatchdog(over: culprit.processIdentifier, pids: [c.processIdentifier]))
        kill(c.processIdentifier, SIGSTOP)
        try await Task.sleep(for: .seconds(1.5))
        #expect(state(c).hasPrefix("T"), "stays frozen while Culprit runs")
        kill(culprit.processIdentifier, SIGKILL)
        try await Task.sleep(for: .seconds(2.5))
        #expect(!state(c).hasPrefix("T"))
        #expect(!dog.isRunning, "the helper leaves with it")
    }

    @Test func sleepResumesTheAppAndForgetsTheResult() async throws {
        let c = try child(); defer { c.terminate() }
        var samples = [jam(c), s(), s()]
        let model = Model(measure: { samples.removeFirst() }, waitUntilQuiet: { _ in true })
        await model.check()
        await model.pauseAndProve()
        #expect(state(c).hasPrefix("T"))
        model.suspend()
        #expect(!state(c).hasPrefix("T"))
        #expect(model.verdict == nil && model.pausedApp == nil)
        await model.checkIfStale()
        #expect(model.verdict == .healthy, "opening the panel after waking checks again")
    }

    @Test func checkInterruptedBySleepIsDiscarded() async throws {
        let model = Model(measure: { try? await Task.sleep(for: .milliseconds(200)); return s(net: Ping(sent: 24, times: [])) })
        async let check: Void = model.check()
        try await Task.sleep(for: .milliseconds(50))
        model.suspend()
        await check
        #expect(model.verdict == nil && model.phase == .idle)
    }

    @Test func reusedProcessIdIsNeverPaused() async throws {
        let c = try child(); defer { c.terminate() }
        let sample = jam(c, name: "Mail")  // the id now belongs to something else
        let model = Model(measure: { sample }, waitUntilQuiet: { _ in true })
        await model.check()
        await model.pauseAndProve()
        #expect(model.proof == .refused("Mail"))
        #expect(!state(c).hasPrefix("T"))
    }

    /// Uses the real network and up to 20 MB: CULPRIT_LIVE=1 swift test --filter live
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CULPRIT_LIVE"] != nil))
    func liveUploadJamIsNamedAndProven() async throws {
        let jam = Process()
        jam.executableURL = URL(fileURLWithPath: "/bin/sh")
        jam.arguments = ["jam.sh", "up"]
        jam.standardOutput = FileHandle.nullDevice
        try jam.run()
        defer { jam.waitUntilExit() }
        try await Task.sleep(for: .seconds(2))
        let model = Model()
        await model.check()
        print("live 1:", model.verdict!.sentence, model.verdict!.detail(model.sample!))
        #expect(model.verdict == .app("curl", uploading: true))
        await model.pauseAndProve()
        print("live 2:", model.proof as Any, model.verdict!, model.sample!.bestInternet!.p90)
        #expect(model.proof == .confirmed("curl"))
        model.resume()
    }

    @Test func panelSizeFollowsItsContent() async throws {
        let model = Model(measure: { s() })
        model.sample = s(); model.verdict = .healthy; model.checkedAt = Date()
        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = .preferredContentSize  // what the popover follows
        host.view.layoutSubtreeIfNeeded()
        let full = host.preferredContentSize.height
        #expect(full > 300)
        model.sample = .offline; model.verdict = .offline
        try await Task.sleep(for: .milliseconds(200))
        host.view.layoutSubtreeIfNeeded()
        #expect(host.preferredContentSize.height < full, "shrinks when the details go away")
    }
}
