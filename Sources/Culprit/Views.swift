import AppKit
import CulpritCore
import ServiceManagement
import SwiftUI

struct PanelView: View {
    let model: Model
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 16) {
                VerdictCard(model: model)
                if let sample = model.sample, sample.connected {
                    PathView(sample: sample)
                    AppsView(sample: sample, culprit: culprit)
                    ChecksView(sample: sample)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            Divider().opacity(0.6)
            footer
        }
        .frame(width: 372)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var culprit: String? {
        if case .app(let name, _) = model.verdict { name } else { nil }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Culprit").font(.system(size: 13, weight: .semibold))
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text(status(now: context.date)).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Check again", systemImage: "arrow.clockwise") { Task { await model.check() } }
                .controlSize(.small)
                .keyboardShortcut("r")
                .disabled(model.phase != .idle)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func status(now: Date) -> String {
        guard model.phase == .idle else { return "Checking…" }
        guard let at = model.checkedAt else { return "Why is my internet slow?" }
        let seconds = Int(now.timeIntervalSince(at))
        return seconds < 10 ? "Checked just now" : seconds < 60 ? "Checked \(seconds) s ago"
            : seconds < 3600 ? "Checked \(seconds / 60) min ago" : "Checked at \(at.formatted(date: .omitted, time: .shortened))"
    }

    private var footer: some View {
        HStack {
            Button(copied ? "Copied" : "Copy report", systemImage: copied ? "checkmark" : "doc.on.doc") {
                guard let sample = model.sample, let verdict = model.verdict, let at = model.checkedAt else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(supportReport(sample, verdict: verdict, at: at), forType: .string)
                copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            }
            .disabled(model.sample == nil)
            .help("Copy the measurements as text for your provider's support")
            Spacer()
            LoginToggle()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct LoginToggle: View {
    @State private var on = SMAppService.mainApp.status == .enabled
    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { on }, set: { wanted in
            do {
                if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { NSSound.beep() }
            on = SMAppService.mainApp.status == .enabled  // what macOS says, not what was asked
        }))
        .toggleStyle(.checkbox)
        .controlSize(.small)
        .onAppear { on = SMAppService.mainApp.status == .enabled }
    }
}

// MARK: - Verdict

private struct VerdictCard: View {
    let model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(1.5)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.phase != .idle { CheckProgress(startedAt: model.startedAt) }
            actions
        }
        .padding(14)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.22)))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var actions: some View {
        if let app = model.pausedApp {
            Button("Resume \(app)", systemImage: "play.fill") { Task { await model.resumeAndCheck() } }
                .buttonStyle(.borderedProminent).tint(tint)
        } else if model.phase == .idle, model.verdict == .signIn {
            Button("Open sign-in page", systemImage: "arrow.up.forward") { NSWorkspace.shared.open(Probe.signInPage) }
                .buttonStyle(.borderedProminent).tint(tint)
        } else if model.phase == .idle, let app = model.pausable {
            HStack(spacing: 10) {
                Button("Pause \(app.name)", systemImage: "pause.fill") { Task { await model.pauseAndProve() } }
                    .buttonStyle(.borderedProminent).tint(tint)
                Text("Freezes its window until you resume it.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private var tint: Color {
        if model.phase != .idle { return .blue }
        return switch model.verdict {
        case nil: .blue
        case .healthy: .good
        default: .bad
        }
    }

    private var symbol: String {
        if case .proving = model.phase { return "pause.fill" }
        if model.phase == .checking { return "waveform.path.ecg" }
        return switch model.verdict {
        case nil: "waveform.path.ecg"
        case .healthy: "checkmark"
        case .offline: "wifi.slash"
        case .signIn: "person.crop.circle.badge.questionmark"
        case .app(_, let up): up ? "arrow.up" : "arrow.down"
        case .weakWiFi: "wifi.exclamationmark"
        case .localNetwork: "wifi.router"
        case .beyondRouter: "globe"
        case .dns: "text.magnifyingglass"
        case .site: "link"
        }
    }

    private var title: String {
        switch model.phase {
        case .checking: return "Checking your connection…"
        case .proving(let app): return "\(app) is paused. Checking again…"
        case .idle: break
        }
        if case .confirmed(let app) = model.proof, model.pausedApp != nil {
            return model.verdict == .healthy ? "It was \(app)." : model.verdict?.sentence ?? ""
        }
        return model.verdict?.sentence ?? "Why is my internet slow?"
    }

    private var detail: String {
        switch model.phase {
        case .checking: return "Timing your router and the internet, and seeing which apps use the connection."
        case .proving: return "If the connection recovers without it, that's the cause."
        case .idle: break
        }
        guard let verdict = model.verdict, let sample = model.sample else { return "Press Check again to find out." }
        let base = verdict.detail(sample)
        switch model.proof {
        case .confirmed(let app) where model.pausedApp != nil && verdict == .healthy:
            return "Your connection recovered as soon as \(app) stopped. It stays paused until you resume it or quit Culprit."
        case .cleared(let app): return "Not \(app): pausing it didn't help, so it's running again. \(base)"
        case .inconclusive(let app): return "\(app) kept sending after the pause, so this proves nothing. It's running again. \(base)"
        case .refused(let app): return "\(app) can't be paused: it has quit or belongs to the system. \(base)"
        default: return base
        }
    }
}

private struct CheckProgress: View {
    let startedAt: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            // Slow links take longer than the usual run: hold near the end rather than pretend to finish.
            ProgressView(value: min(0.95, max(0, context.date.timeIntervalSince(startedAt)) / (Double(Probe.seconds) + 1)))
        }
        .tint(.blue)
        .accessibilityLabel("Checking")
    }
}

// MARK: - Path

/// Mac, router, internet: the broken stretch is the one drawn broken.
private struct PathView: View {
    let sample: Sample

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Node(symbol: "laptopcomputer", name: "This Mac", note: sample.rssi.map { "Wi-Fi \(strength($0))" } ?? "Not on Wi-Fi")
            LinkLine(state: sample.routerLink, ping: sample.router)
            Node(symbol: "wifi.router", name: "Router", note: sample.vpn ? "VPN on" : nil)
            // A broken first stretch spoils the second one's numbers, so don't accuse it.
            LinkLine(state: sample.routerLink == .bad ? .unknown : sample.internetLink, ping: sample.bestInternet)
            Node(symbol: "globe", name: "Internet", note: nil)
        }
    }

    private func strength(_ rssi: Int) -> String { rssi > -60 ? "strong" : rssi > -72 ? "okay" : "weak" }

    private struct Node: View {
        let symbol: String, name: String, note: String?
        var body: some View {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17)).frame(width: 42, height: 42)
                    .background(.quaternary.opacity(0.6), in: Circle())
                Text(name).font(.system(size: 11, weight: .medium))
                if let note { Text(note).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            .fixedSize()
            .frame(width: 74)
            .accessibilityElement(children: .combine)
        }
    }

    private struct LinkLine: View {
        let state: CulpritCore.Link, ping: Ping?

        var body: some View {
            VStack(spacing: 3) {
                Text(label).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                    .lineLimit(1).fixedSize()
                Line().stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: state == .bad ? [1, 6] : []))
                    .frame(height: 3)
                Text(caption).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 3)
            .accessibilityElement(children: .combine)
        }

        private var answered: Ping? { ping.flatMap { $0.times.isEmpty ? nil : $0 } }
        private var color: Color { state == .good ? .good : state == .bad ? .bad : .secondary }
        private var label: String { answered.map { "\(Int($0.typical.rounded())) ms" } ?? "no reply" }
        private var caption: String {
            guard let answered else { return state == .good ? "pings blocked" : " " }
            let lost = Int((answered.loss * 100).rounded())
            return lost > 0 ? "\(lost)% lost" : "none lost"
        }
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: 2, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX - 2, y: rect.midY)) }
        }
    }
}

// MARK: - Apps

private struct AppsView: View {
    let sample: Sample
    let culprit: String?

    var body: some View {
        let apps = sample.apps.filter { $0.upMbps + $0.downMbps >= 0.05 }.prefix(4)
        let top = apps.map { max($0.upMbps, $0.downMbps) }.max() ?? 1
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle("Using the connection")
                Spacer()
                Text("Mbps").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if apps.isEmpty {
                Text("No app is using it much right now.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(Array(apps)) { app in row(app, top: top) }
        }
    }

    private func row(_ app: Traffic, top: Double) -> some View {
        let color: Color = app.name == culprit ? .bad : .secondary
        return HStack(spacing: 9) {
            Image(nsImage: icon(app)).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.system(size: 12, weight: app.name == culprit ? .semibold : .regular)).lineLimit(1)
                GeometryReader { geo in
                    Capsule().fill(color.opacity(app.name == culprit ? 1 : 0.45))
                        .frame(width: max(3, geo.size.width * max(app.upMbps, app.downMbps) / top))
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
            rate("arrow.up", app.upMbps, "sending")
            rate("arrow.down", app.downMbps, "receiving")
        }
        .accessibilityElement(children: .combine)
    }

    private func rate(_ symbol: String, _ value: Double, _ label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            Text(formatMbps(value)).font(.system(size: 12)).monospacedDigit().foregroundStyle(value < 0.05 ? .secondary : .primary)
        }
        .frame(width: 44, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(formatMbps(value)) megabits per second")
    }

    private func icon(_ app: Traffic) -> NSImage {
        let path = app.path ?? "/usr/bin/true"
        let bundle = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
        return NSWorkspace.shared.icon(forFile: bundle ?? path)
    }
}

// MARK: - Checks

private struct ChecksView: View {
    let sample: Sample

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Answer times")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible())], spacing: 7) {
                item("Name lookup", sample.dnsMs.map { $0 / 1000 }, slow: 0.5)
                ForEach(sample.sites.keys.sorted(), id: \.self) { item($0, sample.sites[$0] ?? nil, slow: 1.5) }
            }
        }
    }

    private func item(_ name: String, _ seconds: Double?, slow: Double) -> some View {
        let ok = seconds.map { $0 <= slow } ?? false
        return HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : seconds == nil ? "xmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? Color.good : .bad).font(.system(size: 11)).accessibilityHidden(true)
            Text(name).lineLimit(1)
            Spacer(minLength: 4)
            Text(seconds.map { $0 < 1 ? "\(Int($0 * 1000)) ms" : String(format: "%.1f s", $0) } ?? "no answer")
                .monospacedDigit().foregroundStyle(ok ? Color.secondary : .bad)
        }
        .font(.system(size: 11.5))
        .accessibilityElement(children: .combine)
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
    }
}
