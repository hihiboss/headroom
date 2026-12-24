import AppKit
import Combine
import Darwin
import Foundation
import Usage

// Use the same isolated HOME and CLI fixtures as the integration tests.
let home = FileManager.default.homeDirectoryForCurrentUser
precondition(CommandLine.arguments.dropFirst().elementsEqual(["--fixtures", home.path]))
let cli = home.appendingPathComponent("Applications/OpenCodex.app/Contents/MacOS/ocx")
UserDefaults.standard.register(defaults: ["openCodexLocation": cli.path])
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let model = Dashboard(start: false)
precondition(model.customLocation?.path == cli.path)
let controller = MenuController(model: model)
app.delegate = controller

struct Sample {
    let heap: Int
    let footprint: Int
    let descriptors: Int

    func report(after count: Int) {
        print("After \(count) refreshes: heap \(heap) B, footprint \(footprint) B, open descriptors \(descriptors)")
    }

    init() {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        precondition(result == 0)
        var stats = malloc_statistics_t()
        malloc_zone_statistics(nil, &stats)
        heap = stats.size_in_use
        footprint = Int(usage.ri_phys_footprint)
        descriptors = try! FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count
    }
}

let warmup = 100
let refreshes = 3 * 24 * 12 // Three days at five-minute intervals, run back to back.
var completed = 0
var before: Sample?

// Observe completion instead of repeatedly allocating timers to poll the run loop.
let subscription = model.$loading.dropFirst().filter(\.isEmpty).sink { _ in
    DispatchQueue.main.async {
        precondition(model.errors.isEmpty && model.pools.count == Agent.allCases.count)
        precondition(model.account(.codex)?.recentUse != nil)
        completed += 1
        guard completed == warmup || completed == warmup + refreshes else {
            model.refresh()
            return
        }
        // Give the last child processes time to exit before measuring live allocations.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let sample = Sample()
            guard let before else {
                before = sample
                model.refresh()
                return
            }
            before.report(after: warmup)
            sample.report(after: completed)
            print("Heap growth over \(refreshes) refreshes: \(sample.heap - before.heap) B")
            print("Footprint growth over \(refreshes) refreshes: \(sample.footprint - before.footprint) B")
            print("Elapsed: \(Date().timeIntervalSince(started)) s")
            exit(sample.descriptors > before.descriptors ? 1 : 0)
        }
    }
}
_ = Sample() // Warm the measuring code, too.
let started = Date()
model.refresh()
app.run()
fatalError("The app stopped before completing the memory test")
