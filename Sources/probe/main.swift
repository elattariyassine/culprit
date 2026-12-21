// The same diagnosis as the app, in the terminal.
import CulpritCore
import Foundation

let sample = await Probe.measure()
let verdict = diagnose(sample)
print(supportReport(sample, verdict: verdict, at: Date()))
for app in sample.apps.prefix(3) { print("App: \(app.name), up \(formatMbps(app.upMbps)), down \(formatMbps(app.downMbps)) Mbps") }
print("\n→ \(verdict.sentence) \(verdict.detail(sample))")
