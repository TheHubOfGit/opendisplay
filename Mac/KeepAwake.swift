import Foundation

/// "Keep awake with lid closed": macOS does not count a virtual display as an
/// external one, so closing the lid sleeps the Mac and ends the session. Only
/// the root-owned SleepDisabled setting prevents that; a power assertion
/// does not.
///
/// Switching on asks for an administrator once and starts a small root
/// watchdog that owns the setting. Nothing is installed. The watchdog, not
/// this app, restores normal sleep, so a crash or force quit cannot leave a
/// closed MacBook running in a bag.
@MainActor
final class KeepAwake: ObservableObject {
    static let shared = KeepAwake()

    @Published private(set) var isOn = false
    @Published private(set) var isAsking = false
    /// The watchdog runs for as long as this file exists.
    private var flag: URL?

    func set(_ on: Bool) {
        guard on != isOn, !isAsking else { return }
        guard on else {
            if let flag { try? FileManager.default.removeItem(at: flag) }
            flag = nil
            isOn = false
            Log.info("keep awake: off")
            return
        }
        let flag = FileManager.default.temporaryDirectory
            .appendingPathComponent("keep-awake-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: flag.path, contents: nil) else { return }
        isAsking = true
        let command = Self.launchCommand(appPID: getpid(), flag: flag.path)
        Task {
            let started = await Self.runAsAdministrator(command)
            isAsking = false
            isOn = started
            self.flag = started ? flag : nil
            if !started { try? FileManager.default.removeItem(at: flag) }
            Log.info("keep awake: \(started ? "on (while plugged in)" : "not authorized")")
        }
    }

    /// Arguments: app pid, flag file, pmset, ioreg, seconds between checks.
    /// Absolute tool paths, because this runs as root.
    nonisolated static let watchdog = """
    app=$1; flag=$2; pm=$3; reg=$4; every=$5
    born=$(/bin/ps -o lstart= -p "$app")
    [ -n "$born" ] || exit 1
    disabled=unknown
    set_disabled() {
      [ "$disabled" = "$1" ] && return
      "$pm" -a disablesleep "$1" && disabled=$1
    }
    allow_sleep() {
      was=$disabled
      set_disabled 0
      [ "$was" = 1 ] || return
      /bin/sleep 1
      lid=$("$reg" -r -k AppleClamshellState -d 1)
      case $lid in *'"AppleClamshellState" = Yes'*) ;; *) return ;; esac
      case $lid in *'"AppleClamshellCausesSleep" = Yes'*) "$pm" sleepnow ;; esac
    }
    trap 'allow_sleep; exit 0' TERM INT
    while [ -e "$flag" ] && [ "$(/bin/ps -o lstart= -p "$app")" = "$born" ]; do
      case $("$pm" -g ps) in
        *"drawing from 'AC Power'"*) set_disabled 1 ;;
        *) allow_sleep ;;
      esac
      /bin/sleep "$every"
    done
    allow_sleep
    """

    nonisolated static func launchCommand(appPID: Int32, flag: String,
                                          pmset: String = "/usr/bin/pmset",
                                          ioreg: String = "/usr/sbin/ioreg",
                                          interval: String = "3") -> String {
        let words = ["/usr/bin/nohup", "/bin/sh", "-c", watchdog, "opendisplay-keep-awake",
                     String(appPID), flag, pmset, ioreg, interval]
        return words.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            .joined(separator: " ") + " >/dev/null 2>&1 &"
    }

    nonisolated private static func runAsAdministrator(_ command: String) async -> Bool {
        await withCheckedContinuation { done in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [
                "-e", "on run argv",
                "-e", "do shell script (item 1 of argv) with prompt "
                    + "\"OpenDisplay wants to keep this Mac awake with the lid closed.\" "
                    + "with administrator privileges",
                "-e", "end run", command,
            ]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { done.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                done.resume(returning: false)
            }
        }
    }
}
