//
// ByperHostController.swift
// Reusable lifecycle controller for the byper menu bar status item, popover,
// hotkey, appearance observer, App Nap assertion, and BatteryMonitor.
//

import AppKit
import Combine
import Carbon
import SwiftUI

final class ByperHostController: NSObject {
    private static var fontsRegistered = false

    private let defaults: UserDefaults
    private let manageLoginItem: Bool
    private let onRequestQuit: (() -> Void)?

    private(set) var statusItem: NSStatusItem?
    private(set) var popover: PopoverController?
    private(set) var monitor: BatteryMonitor?

    private var cancellables = Set<AnyCancellable>()
    private var lastRenderKey: String = ""
    private var cachedImage: NSImage?
    private var appearanceObservation: NSKeyValueObservation?
    private var lastMenuBarAppearance: NSAppearance.Name?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    // App Nap opt-out: an LSUIElement app with no visible windows gets its timers
    // throttled when the display sleeps, which silently killed the threshold
    // automation (4s poll missed the SoC window). This assertion keeps OUR process
    // schedulable, and it never touches display sleep or powerd.
    private var napActivity: NSObjectProtocol?
    private var guiLockFd: Int32 = -1
    private var isStarted = false
    private var didRunTerminationCleanup = false

    static var guiLockPath: String { "/tmp/byp_gui.\(getuid()).lock" }
    static var guiPidPath: String { "/tmp/byp_gui.\(getuid()).pid" }
    private static let pidPathSize = Int(MAXPATHLEN) * 4

    static func readGuiPid() -> pid_t? {
        let fd = open(guiPidPath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var buf = [CChar](repeating: 0, count: 32)
        let n = read(fd, &buf, buf.count - 1)
        guard n > 0 else { return nil }
        buf[n] = 0
        let text = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = pid_t(text), pid > 0 else { return nil }
        return pid
    }

    static func isGuiLockHeld() -> Bool {
        let fd = open(guiLockPath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let res = flock(fd, LOCK_SH | LOCK_NB)
        if res != 0 && (errno == EWOULDBLOCK || errno == EAGAIN) {
            return true
        }
        if res == 0 {
            _ = flock(fd, LOCK_UN)
        }
        return false
    }

    static func isGuiLockHeld(by pid: pid_t) -> Bool {
        guard pid > 0, let recorded = readGuiPid(), recorded == pid else { return false }
        return isGuiLockHeld()
    }

    static func standaloneAppRunning() -> Bool {
        var capacity = 1024
        var pids = [pid_t]()
        var count = 0
        for _ in 0..<4 {
            pids = [pid_t](repeating: 0, count: capacity)
            let bytes = proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size))
            if bytes <= 0 { return false }
            count = Int(bytes) / MemoryLayout<pid_t>.size
            if count < capacity { break }
            capacity *= 2
        }
        var buf = [CChar](repeating: 0, count: pidPathSize)
        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }
            if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 {
                let path = String(cString: buf)
                if path.hasSuffix("/byper.app/Contents/MacOS/byper") {
                    return true
                }
            }
        }
        return false
    }

    private func acquireGuiPresence() {
        guard guiLockFd < 0 else { return }
        let fd = open(Self.guiLockPath, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return
        }
        guiLockFd = fd
        unlink(Self.guiPidPath)
        let pidFd = open(Self.guiPidPath, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        if pidFd >= 0 {
            let data = "\(getpid())\n".utf8
            data.withContiguousStorageIfAvailable { ptr in
                if let base = ptr.baseAddress {
                    _ = write(pidFd, base, ptr.count)
                }
            }
            close(pidFd)
        }
    }

    private func releaseGuiPresence() {
        guard guiLockFd >= 0 else { return }
        unlink(Self.guiPidPath)
        _ = flock(guiLockFd, LOCK_UN)
        close(guiLockFd)
        guiLockFd = -1
    }

    var isRunning: Bool { isStarted }
    var isPopoverShown: Bool { popover?.isShown ?? false }

    init(
        defaults: UserDefaults = .standard,
        manageLoginItem: Bool = true,
        onRequestQuit: (() -> Void)? = nil
    ) {
        self.defaults = defaults
        self.manageLoginItem = manageLoginItem
        self.onRequestQuit = onRequestQuit
        super.init()
    }

    static func registerFontsIfNeeded() {
        guard !fontsRegistered else { return }
        fontsRegistered = true
        guard let fontURL = Bundle.main.url(forResource: "fonts", withExtension: nil) else { return }
        guard let enumerator = FileManager.default.enumerator(at: fontURL, includingPropertiesForKeys: nil) else { return }

        var fontURLs: [URL] = []
        for case let fileURL as URL in enumerator {
            if fileURL.pathExtension == "ttf" {
                fontURLs.append(fileURL)
            }
        }
        if !fontURLs.isEmpty {
            CTFontManagerRegisterFontsForURLs(fontURLs as CFArray, .process, nil)
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        didRunTerminationCleanup = false

        Self.registerFontsIfNeeded()
        acquireGuiPresence()
        napActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "byper: threshold automation timer must fire while display is off"
        )

        let monitor = BatteryMonitor(
            defaults: defaults,
            manageLoginItem: manageLoginItem,
            onRequestQuit: onRequestQuit
        )
        self.monitor = monitor
        ByperIntentsBridge.monitorProvider = { [weak self] in self?.monitor }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = statusItem

        let view = BatteryDropdownView(
            monitor: monitor,
            onSelectPowerMode: { [weak self] mode in
                guard let self = self, let monitor = self.monitor else { return }
                monitor.setPowerMode(mode)
                if let button = self.statusItem?.button {
                    self.updateButton(button)
                }
            },
            onToggleLowPower: { [weak self] enabled in
                guard let self = self, let monitor = self.monitor else { return }
                monitor.isManualLowPowerMode = enabled
                monitor.isLowPowerMode = enabled
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = CLIEngineBridge.setLowPowerModeSync(enabled: enabled)
                    DispatchQueue.main.async {
                        // Manual switch outranks auto: turning it OFF hands
                        // control straight back to the per-app automation
                        // (re-engages if an auto app is frontmost, no-op otherwise).
                        if !enabled { monitor.reconcileAutoLPM() }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        monitor.refresh()
                    }
                }
            },
            onOpenSettings: { [weak self] in
                guard let self = self else { return }
                self.popover?.close()
                DispatchQueue.global(qos: .userInitiated).async {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first {
                            app.activate()
                        }
                    }
                }
            },
            onExportLog: { [weak self] in
                guard let self = self, let monitor = self.monitor else { return }
                monitor.exportSessionLog { path, success in
                    if let path = path, success {
                        monitor.exportMessage = "Saved to Desktop [ok]"
                        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
                    } else {
                        monitor.exportMessage = "Export failed"
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                        monitor.exportMessage = ""
                    }
                }
            }
        )

        // Borderless NSPanel + 1x1 NSPopover anchor: AppKit owns the menu bar
        // selection pill and clears it immediately on close without modal delay.
        let popover = PopoverController { view }
        popover.onShow = { [weak self] in
            self?.monitor?.startActivePolling()
        }
        popover.onClose = { [weak self] in
            guard let self = self, let monitor = self.monitor else { return }
            monitor.stopActivePolling()
            // Drop any in-progress preset rename so reopening starts clean
            monitor.renamingPreset = nil
            monitor.renameText = ""
        }
        self.popover = popover

        if let button = statusItem.button {
            updateButton(button)
            button.imagePosition = .imageOnly
            button.action = #selector(togglePopoverAction(_:))
            button.target = self
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])

            // Observe the status window's effective appearance rather than the
            // button's: the button thrashes through plain Aqua/DarkAqua dozens
            // of times per click, while the window flips cleanly once per
            // wallpaper change between VibrantLight and VibrantDark.
            let initial = (button.window?.effectiveAppearance ?? button.effectiveAppearance).name
            lastMenuBarAppearance = initial
            if let window = button.window {
                appearanceObservation = window.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, change in
                    guard let self = self, let name = change.newValue?.name else { return }
                    self.handleMenuBarAppearance(name)
                }
            } else {
                appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, change in
                    guard let self = self, let name = change.newValue?.name else { return }
                    self.handleMenuBarAppearance(name)
                }
            }
        }

        // Update the menu bar pill immediately when percentage changes so it stays
        // in sync with the popover header instead of waiting behind the throttle.
        monitor.$percentage
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self, let button = self.statusItem?.button else { return }
                self.updateButton(button)
            }
            .store(in: &cancellables)

        // Subscribe to monitor changes (only updates button image when percentage/state changes)
        monitor.objectWillChange
            .receive(on: DispatchQueue.main)
            // Throttle: every state change still reaches the icon promptly, without
            // re-rendering at the wave timer's 60fps rate
            .throttle(for: .milliseconds(120), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                guard let self = self, let button = self.statusItem?.button else { return }
                self.updateButton(button)
            }
            .store(in: &cancellables)

        installGlobalHotkey()
    }

    // Resume charging on quit if the user opted in, so the machine never stays bypassing
    // or resting on a Slow Charge hold with no UI running to undo it.
    func handleTerminationCleanup() {
        guard !didRunTerminationCleanup, let monitor = monitor else { return }
        didRunTerminationCleanup = true
        // The caffeinate child is a separate process: it outlives us unless it
        // is stopped here, and a child that survives holds its sleep assertions
        // forever. The launch reaper covers a kill that never reaches this.
        monitor.stopCaffeineForTermination()
        // The lid switch is a stored system setting, not an assertion: it outlives
        // the process that set it. Clear it on the way out so a quit never leaves
        // the machine unable to sleep, and let the launch reconcile re-arm it if
        // the condition is still armed. A flag byper does not own is left alone.
        _ = CLIEngineBridge.setLidSleep(armed: false)
        if monitor.disableBypassOnQuit, monitor.isPluggedIn,
           monitor.appliedPowerMode == .bypass || monitor.isHold {
            _ = CLIEngineBridge.setPowerModeSync(.charging)
        } else if monitor.slowChargeEnabled, monitor.slowChargeOffOnExit,
                  monitor.isPluggedIn, monitor.slowChargeCycleActive {
            _ = CLIEngineBridge.setPowerModeSync(.charging)
        }
    }

    func stop(saveResumeState: Bool = true) {
        guard isStarted else { return }
        if saveResumeState, let monitor = monitor {
            let wasBypassing = monitor.isPluggedIn && (monitor.isHold || monitor.appliedPowerMode == .bypass || monitor.powerMode == .bypass)
            defaults.set(wasBypassing, forKey: "byp_resume_bypass_on_launch")
        }
        handleTerminationCleanup()

        popover?.close(immediate: true)
        popover = nil
        monitor?.shutdown()
        monitor = nil
        cancellables.removeAll()
        appearanceObservation?.invalidate()
        appearanceObservation = nil
        lastMenuBarAppearance = nil
        lastRenderKey = ""
        cachedImage = nil
        uninstallGlobalHotkey()
        if let activity = napActivity {
            ProcessInfo.processInfo.endActivity(activity)
            napActivity = nil
        }
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        releaseGuiPresence()
        isStarted = false
    }

    deinit {
        stop(saveResumeState: false)
    }

    // Global hotkey: Cmd+Option+B toggles bypass from anywhere (Carbon, no dependencies)
    private func installGlobalHotkey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event = event, let userData = userData else { return noErr }
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            guard hkID.id == 1 else { return noErr }
            let controller = Unmanaged<ByperHostController>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                guard let monitor = controller.monitor else { return }
                let next: BatteryMonitor.PowerMode = monitor.appliedPowerMode == .bypass ? .charging : .bypass
                monitor.setPowerMode(next)
                if let button = controller.statusItem?.button {
                    controller.updateButton(button)
                }
            }
            return noErr
        }, 1, &eventType, selfPtr, &hotKeyHandler)
        guard status == noErr else { return }
        let hotKeyID = EventHotKeyID(signature: OSType(0x42595052), id: 1) // 'BYPR'
        RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(cmdKey | optionKey), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    private func uninstallGlobalHotkey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = hotKeyHandler {
            RemoveEventHandler(handler)
            hotKeyHandler = nil
        }
    }

    private func handleMenuBarAppearance(_ name: NSAppearance.Name) {
        guard name == .vibrantDark || name == .vibrantLight else { return }
        guard name != lastMenuBarAppearance else { return }
        lastMenuBarAppearance = name
        refreshIcon()
    }

    private func syncMenuBarAppearance(from button: NSStatusBarButton) {
        handleMenuBarAppearance((button.window?.effectiveAppearance ?? button.effectiveAppearance).name)
    }

    /// Drops the cached render and rebuilds the icon. The drawing handler
    /// reads the menu bar appearance when it runs, so a bar change needs a
    /// fresh image to force that handler to run again.
    private func refreshIcon() {
        guard let button = statusItem?.button else { return }
        lastRenderKey = ""
        updateButton(button)
    }

    func updateButton(_ button: NSStatusBarButton) {
        guard let monitor = monitor else { return }
        let isPluggedIn = monitor.isPluggedIn
        // Hardware-first icon state. Bypass = engine hold OR the pending/intent
        // union (bypassActiveOrPending covers powerMode, in-flight applies and
        // slider passes), so the copper pill is up the instant the toggle flips
        // and survives any poller race. Charging = the battery is REALLY
        // charging (hardware flag), never a mode label, so a stale
        // appliedPowerMode must not paint green over an active hold.
        // Bypass only when the apply is DONE: engine-confirmed hold or the
        // engine-confirmed applied mode. Intent/transitioning states are
        // excluded on purpose, so the copper lands when the counter snaps back
        // to 0.00s, not while the toggle is still in flight.
        let isBypass = isPluggedIn && (monitor.isHold || monitor.appliedPowerMode == .bypass)
        // Bolt the moment charging is requested (applied mode) and while the
        // hardware flag confirms it. The PMU takes a few seconds to leave the
        // hold state after `off`, so hardware-only derivation idled in between.
        // Safe now that automations commit appliedPowerMode on success.
        let isCharging = isPluggedIn && !isBypass && (monitor.isCharging || monitor.appliedPowerMode == .charging)

        // The pill inverts with the menu bar, which follows the wallpaper
        // rather than the popover's locked dark look. That value is read
        // inside the drawing handler, so it stays out of the render key.
        let key = "\(monitor.percentage)_\(isPluggedIn)_\(isCharging)_\(isBypass)_\(monitor.isLowPowerMode)_\(monitor.isTransitioning)_\(monitor.transitionMessage)"

        if key == lastRenderKey, let cached = cachedImage {
            if button.image !== cached {
                button.image = cached
            }
            return
        }

        let state: BatteryPillIcon.State = isCharging ? .charging
            : isBypass ? .bypass
            : monitor.isLowPowerMode ? .lowPower
            : .idle
        let img = BatteryPillIcon.image(
            level: monitor.percentage,
            state: state
        )
        lastRenderKey = key
        cachedImage = img
        button.image = img
        button.imagePosition = .imageOnly
    }

    var statusItemScreenFrame: NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        let inWindow = button.convert(button.bounds, to: nil)
        return window.convertToScreen(inWindow)
    }

    func openPopover() {
        guard let button = statusItem?.button, let popover = popover else { return }
        syncMenuBarAppearance(from: button)
        if !popover.isShown {
            popover.show(relativeTo: button)
        }
    }

    func closePopover(immediate: Bool = false) {
        popover?.close(immediate: immediate)
    }

    func togglePopover() {
        guard let button = statusItem?.button, let popover = popover else { return }
        syncMenuBarAppearance(from: button)
        popover.toggle(relativeTo: button)
    }

    @objc private func togglePopoverAction(_ sender: AnyObject?) {
        togglePopover()
    }
}
