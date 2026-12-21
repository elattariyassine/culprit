import CulpritCore
import Foundation

@MainActor @Observable
final class Model {
    enum Phase: Equatable { case idle, checking, proving(String) }
    enum Proof: Equatable { case confirmed(String), cleared(String), inconclusive(String), refused(String) }

    var phase = Phase.idle
    var sample: Sample?
    var verdict: Verdict?
    var proof: Proof?
    var checkedAt: Date?
    var startedAt = Date()
    var pausedApp: String?

    @ObservationIgnored private var pausedPids: [pid_t] = []
    @ObservationIgnored private var watchdog: Process?
    @ObservationIgnored private var naps = 0
    @ObservationIgnored private let measure: () async -> Sample
    @ObservationIgnored private let waitUntilQuiet: (String) async -> Bool

    init(measure: @escaping () async -> Sample = Probe.measure,
         waitUntilQuiet: @escaping (String) async -> Bool = Probe.waitUntilQuiet) {
        self.measure = measure
        self.waitUntilQuiet = waitUntilQuiet
    }

    /// The app to offer pausing, if the verdict names one that is safe to freeze.
    var pausable: Traffic? {
        guard case .app(let name, _) = verdict, pausedApp == nil else { return nil }
        return sample?.apps.first { app in
            app.name == name && app.canPause && app.pids.allSatisfy { kill($0, 0) == 0 || errno != EPERM }  // another user's
        }
    }

    func checkIfStale() async {
        guard pausedApp == nil, checkedAt.map({ Date().timeIntervalSince($0) > 30 }) ?? true else { return }
        await check()
    }

    func check() async {
        guard phase == .idle else { return }
        phase = .checking
        startedAt = Date()
        defer { phase = .idle }
        let nap = naps
        let sample = await measure()
        guard nap == naps else { return }  // the Mac slept halfway: these numbers mean nothing
        show(sample, diagnose(sample))
        if pausedApp == nil { proof = nil }
    }

    /// Freezes the suspect and measures again. It stays paused only if that fixed the connection.
    func pauseAndProve() async {
        guard phase == .idle, let app = pausable else { return }
        guard freeze(app) else { proof = .refused(app.name); return }
        proof = nil
        phase = .proving(app.name)
        startedAt = Date()
        defer { phase = .idle }

        let quiet = await waitUntilQuiet(app.name)
        guard pausedApp != nil else { return }  // resumed by the user meanwhile
        guard quiet else { resume(); proof = .inconclusive(app.name); return }
        startedAt = Date()
        let after = await measure()
        guard pausedApp != nil else { return }
        let result = diagnose(after, ignoringApps: true)
        show(after, result)
        if result == .healthy {
            proof = .confirmed(app.name)
        } else {
            resume()
            proof = .cleared(app.name)
        }
    }

    func resume() {
        for pid in pausedPids { kill(pid, SIGCONT) }
        pausedPids = []
        pausedApp = nil
        watchdog?.terminate()
        watchdog = nil
    }

    /// Lid closed, shutdown or logout. An app left frozen overnight stops receiving mail, and one frozen at
    /// shutdown can't quit, which blocks it. The old result is forgotten: the Mac may wake on another network.
    func suspend() {
        resume()
        naps += 1
        sample = nil
        verdict = nil
        proof = nil
        checkedAt = nil
    }

    /// Resume, then forget the old result: the connection is about to change.
    func resumeAndCheck() async {
        resume()
        await check()
    }

    private func show(_ sample: Sample, _ verdict: Verdict) {
        self.sample = sample
        self.verdict = verdict
        checkedAt = Date()
    }

    private func freeze(_ app: Traffic) -> Bool {
        // Process ids get reused: only touch ones that still belong to this app.
        let pids = app.pids.filter { Probe.name(of: $0) == app.name }
        guard !pids.isEmpty else { return false }
        pausedPids = pids
        pausedApp = app.name
        // Started before freezing, so a crash can't strand the app. No watchdog, no freeze.
        guard let dog = Self.startWatchdog(over: getpid(), pids: pids) else { resume(); return false }
        watchdog = dog
        for pid in pids where kill(pid, SIGSTOP) != 0 && errno == EPERM { resume(); return false }
        return true
    }

    /// A tiny helper that outlives Culprit: if Culprit crashes or is force quit, it resumes the paused app.
    static func startWatchdog(over parent: pid_t, pids: [pid_t]) -> Process? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \(parent) 2>/dev/null; do sleep 1; done; kill -CONT \(pids.map(String.init).joined(separator: " "))"]
        return (try? process.run()) == nil ? nil : process
    }
}
