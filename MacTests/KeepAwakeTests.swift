import XCTest

/// Runs the real watchdog script against fake pmset/ioreg, never as root.
final class KeepAwakeTests: XCTestCase {
    private var dir: URL!
    private var app: Process!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("it's \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try tool("pmset", "if [ \"$1\" = -g ]; then cat '\(q("power"))'; else echo \"$*\" >> '\(q("calls"))'; fi")
        try tool("ioreg", "cat '\(q("lid"))'")
        try write("flag", ""); try write("calls", "")
        try write("power", "Now drawing from 'AC Power'"); try lid(closed: false)
        app = Process()
        app.executableURL = URL(fileURLWithPath: "/bin/sleep"); app.arguments = ["60"]
        try app.run()
    }

    override func tearDown() {
        app.terminate()
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("flag"))
        Thread.sleep(forTimeInterval: 0.4)
        try? FileManager.default.removeItem(at: dir)
    }

    private func q(_ n: String) -> String {
        dir.appendingPathComponent(n).path.replacingOccurrences(of: "'", with: "'\\''")
    }
    private func write(_ n: String, _ s: String) throws {
        try s.write(to: dir.appendingPathComponent(n), atomically: true, encoding: .utf8)
    }
    private func tool(_ n: String, _ body: String) throws {
        try write(n, "#!/bin/sh\n\(body)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: dir.appendingPathComponent(n).path)
    }
    private func lid(closed: Bool) throws {
        try write("lid", "\"AppleClamshellCausesSleep\" = Yes\n\"AppleClamshellState\" = \(closed ? "Yes" : "No")")
    }
    private func start() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", KeepAwake.launchCommand(
            appPID: app.processIdentifier, flag: dir.appendingPathComponent("flag").path,
            pmset: dir.appendingPathComponent("pmset").path,
            ioreg: dir.appendingPathComponent("ioreg").path, interval: "0.1")]
        try p.run(); p.waitUntilExit()
    }
    private func expect(_ calls: [String], line: UInt = #line) {
        var seen: [String] = []
        for _ in 0..<60 {
            seen = ((try? String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init)
            if seen.count >= calls.count { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertEqual(seen, calls, line: line)
    }

    func testSwitchingOffRestoresSleepAndLeavesAnOpenMacAwake() throws {
        try start(); expect(["-a disablesleep 1"])
        try FileManager.default.removeItem(at: dir.appendingPathComponent("flag"))
        expect(["-a disablesleep 1", "-a disablesleep 0"])
        Thread.sleep(forTimeInterval: 1.5)
        expect(["-a disablesleep 1", "-a disablesleep 0"])
    }

    func testAppDyingWithTheLidClosedSleepsTheMac() throws {
        try lid(closed: true)
        try start(); expect(["-a disablesleep 1"])
        kill(app.processIdentifier, SIGKILL); app.waitUntilExit()
        expect(["-a disablesleep 1", "-a disablesleep 0", "sleepnow"])
    }

    func testUnpluggingAllowsSleepAndPluggingBackInPreventsIt() throws {
        try start(); expect(["-a disablesleep 1"])
        try write("power", "Now drawing from 'Battery Power'")
        expect(["-a disablesleep 1", "-a disablesleep 0"])
        try write("power", "Now drawing from 'AC Power'")
        expect(["-a disablesleep 1", "-a disablesleep 0", "-a disablesleep 1"])
    }
}
