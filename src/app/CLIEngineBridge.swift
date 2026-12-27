//
// CLIEngineBridge.swift
// Native macOS Battery Menu Bar Companion App
//

import Foundation

struct BypassStatus: Decodable {
    let percentage: Int?
    let acAttached: Bool?
    let isCharging: Bool?
    let holdActive: Bool?
    let inMemoryHoldActive: Bool?
    let chargeLimit: Int?
    let amperage_mA: Int?
    let voltage_mV: Int?
    let wattage_W: Double?
    let cycleCount: Int?
    let temperature_C: Double?
    let adapterWatts: Int?
    let adapterVoltage_mV: Int?
    let adapterCurrent_mA: Int?
    let adapterDesc: String?
    let pmuConfigured: Int?
    let notChargingReason: UInt32?
    let notChargingReasonDesc: String?
    let deviceName: String?
    let serial: String?
    let adapterPdoCount: Int?
    let adapterSelectedPdo: Int?
}

struct CLIEngineBridge {
    static let cliPaths = [
        "/usr/local/bin/byper",
        "/usr/local/bin/byp",
        "/usr/local/bin/chbypass",
        (Bundle.main.resourcePath ?? "") + "/byper",
        (Bundle.main.resourcePath ?? "") + "/chbypass"
    ]
    
    static var resolvedCliPath: String? {
        for path in cliPaths {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }
    
    static var helperInstaller: (() -> Bool)? = nil
    static var allowInstallPrompts: Bool = true

    static func isCliSuidRoot(at path: String) -> Bool {
        var st = stat()
        guard stat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG
            && st.st_uid == 0
            && (st.st_mode & S_ISUID) != 0
            && FileManager.default.isExecutableFile(atPath: path)
    }

    static var isHelperInstalled: Bool {
        guard let path = resolvedCliPath, path.hasPrefix("/usr/local/bin/") else {
            return false
        }
        return isCliSuidRoot(at: path)
    }
    
    private static var activePowerProcess: Process?
    private static let powerProcessLock = NSLock()

    static func cancelActivePowerCommand() {
        powerProcessLock.lock()
        let proc = activePowerProcess
        activePowerProcess = nil
        powerProcessLock.unlock()

        if let proc = proc, proc.isRunning {
            proc.terminate()
            kill(proc.processIdentifier, SIGTERM)
            Thread.sleep(forTimeInterval: 0.05)
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-9", "-f", "byp_cmd_"]
        try? pkill.run()
        pkill.waitUntilExit()
        // Never unlink /tmp/byp_lldb.lock here: flock() releases automatically
        // when the owner exits, and unlinking while a SUID-root worker is still
        // running splits the lock across two inodes.
    }
    // Single-quote a string for /bin/sh, escaping embedded single quotes as
    // '\''. Paths interpolated raw into `do shell script` used to allow a quote
    // in the bundle path to inject commands run as root.
    private static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // Escape for the AppleScript double-quoted literal that wraps the shell
    // command: a backslash or double quote in the path must be escaped at this
    // layer too, or it breaks out of `do shell script "..."` before shell
    // quoting ever applies.
    private static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
    }

    @discardableResult
    static func installHelperWithAdminPrivileges() -> Bool {
        if let installer = helperInstaller {
            return installer()
        }
        guard let bundledPath = Bundle.main.resourceURL?.appendingPathComponent("byper").path ?? Bundle.main.path(forResource: "byper", ofType: nil),
              FileManager.default.fileExists(atPath: bundledPath) else {
            return false
        }
        
        let script = """
        do shell script "mkdir -p /usr/local/bin && cp -f \(appleScriptEscape(shellQuote(bundledPath))) /usr/local/bin/byper && chown root:wheel /usr/local/bin/byper && chmod 4755 /usr/local/bin/byper && ln -sf /usr/local/bin/byper /usr/local/bin/byp && ln -sf /usr/local/bin/byper /usr/local/bin/chbypass" with administrator privileges with prompt "byper requires administrator privileges to enable direct AC charging bypass."
        """
        
        var error: NSDictionary?
        if let scriptObject = NSAppleScript(source: script) {
            scriptObject.executeAndReturnError(&error)
            if error == nil {
                return true
            }
        }
        return false
    }

    @discardableResult
    static func runCommand(_ args: [String], allowPrompt: Bool = true) -> (output: String, exitCode: Int32) {
        // Fresh-machine bootstrap: if only the bundled (non-SUID) CLI exists, the
        // engine runs unprivileged and every hardware command fails after its full
        // verify window, the old code only offered the admin install AFTER such a
        // failure (endless counter, then a pointless prompt). Install the SUID
        // helper up front so the very first command works.
        let canPrompt = allowPrompt && allowInstallPrompts
        if canPrompt && !isHelperInstalled,
           let bundled = Bundle.main.path(forResource: "byper", ofType: nil),
           FileManager.default.isExecutableFile(atPath: bundled) {
            installHelperWithAdminPrivileges()
        }

        var binaryPath = resolvedCliPath
        if binaryPath == nil && canPrompt {
            if installHelperWithAdminPrivileges() {
                binaryPath = resolvedCliPath
            }
        }
        
        guard let validBinary = binaryPath else {
            return ("CLI binary not found", -1)
        }
        
        let process = Process()
        let pipe = Pipe()
        let errPipe = Pipe()

        process.executableURL = URL(fileURLWithPath: validBinary)
        process.arguments = args
        process.standardOutput = pipe
        // Keep stderr off the stdout pipe: a CLI diagnostic used to corrupt the
        // JSON payload and make getStatus silently return nil. Drain stderr so
        // a chatty child cannot fill the pipe buffer and block.
        process.standardError = errPipe
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }

        let isPowerCmd = args.contains("on") || args.contains("off") || args.contains("t")
        if isPowerCmd {
            powerProcessLock.lock()
            activePowerProcess = process
            powerProcessLock.unlock()
        }

        do {
            try process.run()
            // Bounded read using poll() so a grandchild holding stdout open with
            // zero bytes written still hits the 90s deadline (FileHandle.availableData
            // blocks forever waiting for bytes or EOF).
            let deadline = Date().addingTimeInterval(90)
            let fd = pipe.fileHandleForReading.fileDescriptor
            let flags = fcntl(fd, F_GETFL)
            if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }
            var collected = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            var timedOut = false
            while true {
                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 {
                    timedOut = true
                    break
                }
                let waitMs = Int32(min(remaining * 1000.0, 200.0))
                var pfd = pollfd(fd: fd, events: Int16(POLLIN | POLLHUP | POLLERR), revents: 0)
                let ready = poll(&pfd, 1, waitMs)
                if ready > 0 {
                    let n = read(fd, &buf, buf.count)
                    if n > 0 {
                        collected.append(contentsOf: buf[0..<n])
                        continue
                    } else if n == 0 {
                        break // EOF
                    } else if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                        continue
                    } else {
                        break
                    }
                } else if ready < 0 && errno != EINTR {
                    break
                }
                if !process.isRunning {
                    // Drain any remaining buffered bytes after child exit.
                    while true {
                        let n = read(fd, &buf, buf.count)
                        if n > 0 { collected.append(contentsOf: buf[0..<n]) }
                        else { break }
                    }
                    break
                }
            }
            if timedOut {
                process.terminate()
                Thread.sleep(forTimeInterval: 0.2)
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                collected.append(Data("timed out".utf8))
            }
            process.waitUntilExit()
            errPipe.fileHandleForReading.readabilityHandler = nil
            if isPowerCmd {
                powerProcessLock.lock()
                if activePowerProcess === process {
                    activePowerProcess = nil
                }
                powerProcessLock.unlock()
            }
            let output = String(data: collected, encoding: .utf8) ?? ""
            let status = process.terminationStatus

            // If command failed with permission error and we haven't prompted yet, try installing helper
            if status != 0 && canPrompt && !isHelperInstalled {
                if installHelperWithAdminPrivileges() {
                    return runCommand(args, allowPrompt: false)
                }
            }

            return (output.trimmingCharacters(in: .whitespacesAndNewlines), status)
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            if isPowerCmd {
                powerProcessLock.lock()
                if activePowerProcess === process {
                    activePowerProcess = nil
                }
                powerProcessLock.unlock()
            }
            return (error.localizedDescription, -1)
        }
    }
    
    static func getStatus() -> BypassStatus? {
        // Status polls must never trigger the admin install prompt: on a machine
        // without the helper this fired a modal dialog on every 1-4s tick.
        let (output, exitCode) = runCommand(["json"], allowPrompt: false)
        guard exitCode == 0, let data = output.data(using: .utf8) else {
            return nil
        }
        let decoder = JSONDecoder()
        return try? decoder.decode(BypassStatus.self, from: data)
    }
    
    @discardableResult
    static func enableHoldSync() -> (output: String, exitCode: Int32) {
        return runCommand(["on"])
    }
    
    @discardableResult
    static func disableHoldSync() -> (output: String, exitCode: Int32) {
        return runCommand(["off"])
    }
    
    @discardableResult
    static func toggleBypassSync() -> (output: String, exitCode: Int32) {
        return runCommand(["t"])
    }
    
    @discardableResult
    static func setPowerModeSync(_ mode: BatteryMonitor.PowerMode) -> (output: String, exitCode: Int32) {
        switch mode {
        case .charging:
            return disableHoldSync()
        case .bypass:
            return enableHoldSync()
        }
    }
    
    @discardableResult
    static func exportSessionLog() -> (path: String?, success: Bool) {
        let (output, exitCode) = runCommand(["export"])
        if exitCode == 0, output.contains("written: ") {
            let path = output.components(separatedBy: "written: ").last?.components(separatedBy: " (").first?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (path, true)
        }
        return (nil, false)
    }
    
    @discardableResult
    static func setLowPowerModeSync(enabled: Bool) -> (output: String, exitCode: Int32) {
        return runCommand(["lpm", enabled ? "1" : "0"])
    }

    // The lid condition is the one caffeinate trigger that needs a privileged
    // switch. pmset -a disablesleep is the only thing that overrides a lid
    // close, so the app asks the SUID CLI for it and reads the flag back from
    // IOPMrootDomain itself. The exit code is not the state: pmset exits 0 even
    // when it refuses for lack of root.
    @discardableResult
    static func setLidSleep(armed: Bool) -> (output: String, exitCode: Int32) {
        return runCommand(["lid", armed ? "on" : "off"], allowPrompt: false)
    }
    
    static func enableHold() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runCommand(["on"])
        }
    }
    
    static func disableHold() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runCommand(["off"])
        }
    }
    
    static func toggleBypass() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runCommand(["t"])
        }
    }
    
    static func setLowPowerMode(enabled: Bool) {
        // Fire-and-forget is too slow for app-focus transitions: the 90s-bounded
        // pipe poll plus the async hop serialized every switch behind a worker
        // thread. pmset is a single fast call (the CLI's lpm verb has no verify
        // poll), so run it synchronously on the calling queue, the reconciler
        // fires at most one call per state change and this keeps switch latency
        // at the process-spawn floor.
        _ = runCommand(["lpm", enabled ? "1" : "0"], allowPrompt: false)
    }
    
    // Slow exponential moving average (EMA) curve for CPU monitoring
    private static var appCpuEma: [String: Double] = [:]
    private static let cpuEmaLock = NSLock()
    
    static func fetchHighEnergyApps() -> [String] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid,%cpu,ucomm,comm", "-r"]
        process.standardOutput = pipe
        
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let output = String(data: data, encoding: .utf8) else { return [] }
            
            let lines = output.components(separatedBy: "\n")
            
            let systemExclusions: Set<String> = [
                "kernel_task", "WindowServer", "ps", "top", "launchd", "byp", "byper", "chbypass",
                "CustomBattery", "loginwindow", "dasd", "siriactionsd", "BackgroundShortcutRunner",
                "mds", "mdworker", "mds_stores", "distnoted", "fseventsd", "logd", "opendirectoryd",
                "coreaudiod", "bluetoothd", "trustd", "syspolicyd", "runningboardd", "powerd",
                "PowerUIAgent", "PerfPowerServices", "analyticsd", "syslogd", "tccd", "secd", "agy"
            ]
            
            var currentSamples: [String: Double] = [:]
            
            for line in lines.dropFirst() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let parts = trimmed.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
                guard parts.count >= 4, let cpu = Double(parts[1]) else { continue }
                
                let ucomm = String(parts[2])
                let fullPath = String(parts[3])
                
                if systemExclusions.contains(ucomm) { continue }
                if fullPath.hasPrefix("/System/") || fullPath.hasPrefix("/usr/") || fullPath.hasPrefix("/Library/") {
                    continue
                }
                
                var displayName = ucomm
                if fullPath.contains(".app/") {
                    let segments = fullPath.components(separatedBy: "/")
                    if let appBundle = segments.first(where: { $0.hasSuffix(".app") }) {
                        displayName = appBundle.replacingOccurrences(of: ".app", with: "")
                    }
                }
                
                if systemExclusions.contains(displayName) { continue }
                currentSamples[displayName] = max(currentSamples[displayName] ?? 0.0, cpu)
            }
            
            // Slow EMA smoothing curve (alpha = 0.15) to prevent jumpy fluctuations.
            // appCpuEma is shared across overlapping fetches dispatched to the
            // global queue; guard the read-modify-write so concurrent ticks do
            // not race on the dictionary.
            let alpha = 0.15
            cpuEmaLock.lock()
            for (app, sample) in currentSamples {
                let prev = appCpuEma[app] ?? sample
                appCpuEma[app] = (alpha * sample) + ((1.0 - alpha) * prev)
            }
            for (app, prev) in appCpuEma where currentSamples[app] == nil {
                appCpuEma[app] = prev * 0.4
            }
            
            // Filter apps with smoothed CPU >= 18% and strictly limit to 2 apps
            let sorted = appCpuEma
                .filter { $0.value >= 18.0 }
                .sorted { $0.value > $1.value }
                .map { $0.key }
            cpuEmaLock.unlock()
            
            return Array(sorted.prefix(2))
        } catch {
            return []
        }
    }
}
