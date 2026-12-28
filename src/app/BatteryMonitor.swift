//
// BatteryMonitor.swift
// Native macOS Battery Menu Bar Companion App
//

import Foundation
import AppKit
import SwiftUI
import Combine
import IOKit.pwr_mgt
import IOKit.ps
import ServiceManagement

struct InstalledAppInfo: Identifiable, Equatable {
    let bundleID: String
    let name: String
    let path: String
    var id: String { bundleID }
}

final class BatteryMonitor: ObservableObject {
    enum PowerMode: String, CaseIterable, Codable {
        case charging = "charging"
        case bypass = "bypass"
    }

    // The four caffeinate conditions. They are independent and combinable: any
    // number can be armed at once, and caffeinate engages while any armed
    // condition is true. The manual switch is not a condition, it is the
    // always-on override, so it is deliberately absent from this list.
    enum CaffeineCondition: String, CaseIterable, Codable {
        case bypass
        case lidClose = "lid_close"
        case charger
        case app

        var label: String {
            switch self {
            case .bypass: return "On bypass"
            case .lidClose: return "On lid close"
            case .charger: return "On charger"
            case .app: return "Per app"
            }
        }

        // Short form for the row summary, which has a single line to work with.
        var shortLabel: String {
            switch self {
            case .bypass: return "byp"
            case .lidClose: return "lid"
            case .charger: return "ch"
            case .app: return "p.app"
            }
        }
    }

    // The three settings automations, in dropdown order. They are independent
    // checkboxes, so the row summary lists them the same way caffeinate's does.
    enum SettingsAutomation: String, CaseIterable {
        case connect
        case login
        case display

        var shortLabel: String {
            switch self {
            case .connect: return "conn"
            case .login: return "login"
            case .display: return "disp"
            }
        }
    }
    
    private let defaults: UserDefaults
    private let manageLoginItem: Bool
    private let onRequestQuit: (() -> Void)?
    private var isShutDown = false

    @Published var powerMode: PowerMode = .charging {
        didSet {
            defaults.set(powerMode.rawValue, forKey: "byp_power_mode")
        }
    }
    // Engine-confirmed mode: drives the status-bar icon and waits for the CLI apply.
    // powerMode is UI-facing and flips instantly on slider passes.
    @Published var appliedPowerMode: PowerMode = .charging
    private var pendingEngineApply = false
    private var pendingEngineMode: PowerMode?
    private var lastIOKitAmps: Int = 0
    private var lastIOKitNCR: UInt32 = 0
    // Master-slider drag state: while the mouse is held, bypass changes are UI-only;
    // the real engine switch fires on release (finishMasterDrag()).
    var isDraggingMaster = false
    private var pendingDragPowerMode: PowerMode?
    // Graph counter: counts up while a bypass switch is in flight, snaps back to 0.00s on apply.
    @Published var counterValue: Double = 0
    @Published var counterCounting: Bool = false
    private var counterStart = Date()
    private var counterTicker: Timer?
    @Published var targetPowerMode: PowerMode? = nil
    
    @Published var percentage: Int = 100
    @Published var isCharging: Bool = false
    @Published var isPluggedIn: Bool = true
    @Published var isHold: Bool = false
    @Published var powerSourceTitle: String = "Battery Power"
    @Published var isLowPowerMode: Bool = false
    @Published var highEnergyApps: [String] = []

    // Per-App Auto Low Power Mode state
    @Published var installedApps: [InstalledAppInfo] = []
    @Published var isAppPickerExpanded: Bool = false
    // The per-app submenu inside the powersave dropdown, the same second level
    // caffeinate's "Per app" row has. Both are in the panel refit chain.
    @Published var isAppPickerSubmenuExpanded: Bool = false
    @Published var autoLPMBundleIds: Set<String> = [] {
        didSet {
            if autoLPMBundleIds != oldValue {
                defaults.set(Array(autoLPMBundleIds), forKey: "byp_auto_lpm_bundle_ids")
                reconcileAutoLPM()
            }
        }
    }
    var isManualLowPowerMode: Bool = false
    var isAutoLPMTriggered: Bool = false

    // Auto Bypass at Threshold state
    @Published var isThresholdMenuExpanded: Bool = false
    @Published var isCaffeineMenuExpanded: Bool = false
    @Published var isSlowChargeMenuExpanded: Bool = false
    @Published var isBypassOptionsExpanded: Bool = false
    // Quit hook: resume charging so the machine is not left bypassing with no UI running
    @Published var disableBypassOnQuit: Bool = false {
        didSet {
            defaults.set(disableBypassOnQuit, forKey: "byp_disable_bypass_on_quit")
        }
    }
    @Published var autoBypassThresholdEnabled: Bool = false {
        didSet {
            defaults.set(autoBypassThresholdEnabled, forKey: "byp_auto_bypass_threshold_enabled")
            if autoBypassThresholdEnabled {
                checkAutoBypassThreshold()
            }
        }
    }
    @Published var autoBypassThreshold: Int = 40 {
        didSet {
            defaults.set(autoBypassThreshold, forKey: "byp_auto_bypass_threshold")
            checkAutoBypassThreshold()
        }
    }
    private var thresholdSnoozed = false

    // Slow Charge: duty-cycled burst charging. SMC charge-rate keys are read-only on
    // Apple Silicon (probed: CHBI write rejected), so a slow net rate is achieved by
    // alternating between hold (0 mA) and charging bursts. Net rate ≈ burst rate ×
    // burstFraction. Persisted; re-arms on plug/mode changes via the pipelines below.
    // USER BYPASS ALWAYS WINS: appliedPowerMode == .bypass (set only by user actions,
    // never by the 4s reconcile) suspends the cycle; reconcile-driven powerMode flips
    // during the rest phase are ignored so the cycle can't self-cancel.
    @Published var slowChargeEnabled: Bool = false {
        didSet {
            // Slow Charge is not offered (known issue where the duty cycle
            // re-engages bypass after some time). Force the flag off so no
            // stale persisted state can ever arm the cycle.
            if slowChargeEnabled {
                slowChargeEnabled = false
                defaults.set(false, forKey: "byp_slow_charge_enabled")
            }
            defaults.set(slowChargeEnabled, forKey: "byp_slow_charge_enabled")
            updateSlowChargeCycle()
        }
    }
    // "Always On": the cycle keeps governing the charger whenever plugged and not
    // bypassing, including at full battery (holds it instead of letting macOS
    // idle top-off charge it). Without it the cycle stands down at 100%.
    // Mutually exclusive with "Off on exit": enabling one while the other is on
    // is REFUSED at the model level (the UI lock is cosmetic only, custom
    // ToggleStyle bodies do not reliably honor .disabled()).
    @Published var slowChargeAlwaysOn: Bool = false {
        didSet {
            if slowChargeAlwaysOn && slowChargeOffOnExit {
                slowChargeAlwaysOn = false // refuse: the other option is active
                return
            }
            defaults.set(slowChargeAlwaysOn, forKey: "byp_slow_charge_always")
            updateSlowChargeCycle()
        }
    }
    // "Off on exit": quitting the app resumes normal charging instead of leaving
    // a rest-phase hold in place. Same mutual exclusion, enforced here too.
    @Published var slowChargeOffOnExit: Bool = false {
        didSet {
            if slowChargeOffOnExit && slowChargeAlwaysOn {
                slowChargeOffOnExit = false // refuse: the other option is active
                return
            }
            defaults.set(slowChargeOffOnExit, forKey: "byp_slow_charge_off_exit")
        }
    }
    // Seconds charging per cycle (burst) vs seconds holding per cycle (rest).
    // 20s on / 40s off with a ~2.4A burst ≈ 0.8A net ≈ 10W, "slow charger" pace.
    private let slowBurstSeconds: TimeInterval = 20
    private let slowRestSeconds: TimeInterval = 40
    private enum SlowPhase { case idle, burst, rest }
    private var slowPhase: SlowPhase = .idle
    private var slowCycleTimer: Timer?
    var slowChargeCycleActive: Bool { slowPhase != .idle }

    private func updateSlowChargeCycle() {
        let wasResting = slowPhase == .rest
        slowCycleTimer?.invalidate()
        slowCycleTimer = nil
        let userBypass = appliedPowerMode == .bypass
        let fullStandDown = !slowChargeAlwaysOn && percentage >= 100
        guard slowChargeEnabled, isPluggedIn, !isTransitioning, !userBypass, !fullStandDown else {
            // Stand down: if the cycle left a rest hold engaged and bypass isn't
            // the reason we're stopping, hand the charger back (full-rate charge).
            if wasResting && !userBypass {
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    guard self != nil else { return }
                    _ = CLIEngineBridge.disableHoldSync()
                }
            }
            slowPhase = .idle
            return
        }
        startSlowBurst()
    }

    private func startSlowBurst() {
        // A hold we don't own (user bypass via appliedPowerMode, or an automation
        // engage) must never be overridden by a burst. Our own rest hold is fine.
        guard slowChargeEnabled, isPluggedIn, appliedPowerMode != .bypass, !isHold || slowPhase == .rest else {
            slowPhase = .idle
            return
        }
        slowPhase = .burst
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = CLIEngineBridge.disableHoldSync() // burst: charge at full rate
        }
        let t = Timer(timeInterval: slowBurstSeconds, repeats: false) { [weak self] _ in
            self?.startSlowRest()
        }
        RunLoop.main.add(t, forMode: .common)
        slowCycleTimer = t
    }

    private func startSlowRest() {
        // Bypass engaged mid-burst: it owns the charger (already holding); stand down silently.
        guard slowChargeEnabled, isPluggedIn, appliedPowerMode != .bypass else {
            slowPhase = .idle
            return
        }
        slowPhase = .rest
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = CLIEngineBridge.enableHoldSync() // rest: hold at current SoC
        }
        let t = Timer(timeInterval: slowRestSeconds, repeats: false) { [weak self] _ in
            self?.startSlowBurst()
        }
        RunLoop.main.add(t, forMode: .common)
        slowCycleTimer = t
    }


    private var focusObserver: NSObjectProtocol?
    private var deactivateObserver: NSObjectProtocol?
    private var hasLoadedInstalledApps = false
    private var isDiscoveringApps = false
    private var autoLPMReconcileTimer: Timer?
    private var appIconCache: [String: NSImage] = [:]

    static func loadAutoLPMBundleIds(from defaults: UserDefaults = .standard) -> Set<String> {
        if let ids = defaults.object(forKey: "byp_auto_lpm_bundle_ids") as? Set<String> {
            return ids
        }
        if let ids = defaults.array(forKey: "byp_auto_lpm_bundle_ids") as? [String] {
            return Set(ids)
        }
        return []
    }
    
    @Published var temperature: Double = 32.0
    @Published var temperatureHistory: [Double] = []
    @Published var adapterInfo: String = ""
    @Published var currentWatts: Double = 0.0
    
    @Published var isTransitioning: Bool = false
    @Published var transitionStartTime: Date? = nil
    @Published var transitionElapsed: TimeInterval = 0
    private var transitionTicker: Timer?
    @Published var transitionEndTime: Date? = nil
    @Published var transitionMessage: String = ""
    private var powerModeRoundId: UInt64 = 0
    @Published var isPopoverVisible: Bool = false
    @Published var exportMessage: String = ""
    @Published var isHoveringSettings: Bool = false
    
    // Live Background Log Recording State
    @Published var isRecordingLog: Bool = false
    @Published var recordingDurationSec: Int = 0
    @Published var recordedSampleCount: Int = 0
    
    // Automation Preferences
    @Published var isBypassMenuExpanded: Bool = false
    @Published var showLoggerInfo: Bool = false
    @Published var wavePhase: Double = 0.0
    private var lastWaveTime: TimeInterval = 0.0
    @Published var autoHoldOnPlug: Bool = false {
        didSet {
            defaults.set(autoHoldOnPlug, forKey: "byp_auto_hold_on_plug")
            if autoHoldOnPlug && isPluggedIn && !isHold {
                engageAutoHoldOnPlug()
            }
        }
    }
    @Published var autoHoldOnDisplay: Bool = true {
        didSet {
            defaults.set(autoHoldOnDisplay, forKey: "byp_auto_hold_on_display")
            if autoHoldOnDisplay && isPluggedIn && !isHold && Self.hasExternalDisplayConnected() {
                engageAutoHoldOnPlug()
            }
        }
    }
    @Published var lastHoldPriorToUnplug: Bool = false
    @Published var autoHoldAtLogin: Bool = false {
        didSet {
            defaults.set(autoHoldAtLogin, forKey: "byp_auto_hold_at_login")
            updateLoginItem(enabled: autoHoldAtLogin)
            if autoHoldAtLogin && isPluggedIn && !isHold {
                engageAutoHoldOnPlug()
            }
        }
    }
    @Published var autoCaffeineOnBypass: Bool = false {
        didSet {
            defaults.set(autoCaffeineOnBypass, forKey: "byp_auto_caffeine_on_bypass")
        }
    }
    @Published var caffeineAlwaysOn: Bool = false {
        didSet {
            defaults.set(caffeineAlwaysOn, forKey: "byp_caffeine_always_on")
        }
    }
    // The three newer caffeinate conditions. Same domain, same naming as the pair
    // above, and independent of it: arming one never disarms another.
    @Published var autoCaffeineOnLidClose: Bool = false {
        didSet {
            defaults.set(autoCaffeineOnLidClose, forKey: "byp_auto_caffeine_on_lid_close")
            reconcileLidSleep()
        }
    }
    @Published var autoCaffeineOnCharger: Bool = false {
        didSet {
            defaults.set(autoCaffeineOnCharger, forKey: "byp_auto_caffeine_on_charger")
        }
    }
    // Per-app caffeinate, the same shape as byp_auto_lpm_bundle_ids: a set of
    // bundle ids, so the picker and the reconciler are the LPM ones reused. The
    // arming flag is separate from the set on purpose: selecting "Per app" before
    // picking anything must stick, and switching away and back must not drop the
    // selection.
    @Published var autoCaffeinePerApp: Bool = false {
        didSet {
            defaults.set(autoCaffeinePerApp, forKey: "byp_auto_caffeine_per_app")
        }
    }
    @Published var autoCaffeineBundleIds: Set<String> = [] {
        didSet {
            if autoCaffeineBundleIds != oldValue {
                defaults.set(Array(autoCaffeineBundleIds), forKey: "byp_auto_caffeine_bundle_ids")
            }
        }
    }
    @Published var isCaffeineAppPickerExpanded: Bool = false
    // Live sensor mirrors for the two modes that have no existing published signal.
    @Published var lidClosed: Bool = false
    @Published var frontmostAppBundleID: String? = nil

    // Check order for the summary lines. Each row keeps a small log beside its
    // persisted flags, because the flags alone cannot say which box was ticked
    // first. The log is reconciled against the flags on read: an item that is no
    // longer checked is dropped, and one that was checked outside the UI (the
    // CLI, a preset, the master slider) is appended in row order. A summary can
    // therefore never show an unchecked item, and re-checking an item moves it
    // to the end, which is what "in the order the user checked them" means.
    private func orderedChecked<T: Hashable>(_ checked: [T], _ log: [T]) -> [T] {
        let live = Set(checked)
        let kept = log.filter { live.contains($0) }
        return kept + checked.filter { !kept.contains($0) }
    }

    private var caffeineArmedOrder: [CaffeineCondition] = []

    private static func loadCaffeineArmedOrder(from defaults: UserDefaults = .standard) -> [CaffeineCondition] {
        let raw = defaults.stringArray(forKey: "byp_caffeine_armed_order") ?? []
        var seen = Set<CaffeineCondition>()
        return raw.compactMap { CaffeineCondition(rawValue: $0) }.filter { seen.insert($0).inserted }
    }

    private func persistCaffeineArmedOrder() {
        defaults.set(caffeineArmedOrder.map(\.rawValue), forKey: "byp_caffeine_armed_order")
    }

    // The armed set, in the order the user checked it. Derived from the persisted
    // flags so the CLI keeps owning the same keys and the two front ends cannot
    // disagree.
    var caffeineArmedConditions: [CaffeineCondition] {
        orderedChecked(CaffeineCondition.allCases.filter { isCaffeineArmed($0) }, caffeineArmedOrder)
    }

    func isCaffeineArmed(_ condition: CaffeineCondition) -> Bool {
        switch condition {
        case .bypass: return autoCaffeineOnBypass
        case .lidClose: return autoCaffeineOnLidClose
        case .charger: return autoCaffeineOnCharger
        case .app: return autoCaffeinePerApp
        }
    }

    // Arms or disarms one condition and leaves the other three alone. This is the
    // only place the app writes a condition flag, so arming one can never disarm
    // another. The bundle id set is deliberately untouched: it is the picker's
    // memory, not the arming state.
    func setCaffeineArmed(_ condition: CaffeineCondition, _ armed: Bool) {
        switch condition {
        case .bypass: autoCaffeineOnBypass = armed
        case .lidClose: autoCaffeineOnLidClose = armed
        case .charger: autoCaffeineOnCharger = armed
        case .app: autoCaffeinePerApp = armed
        }
        if armed {
            if !caffeineArmedOrder.contains(condition) { caffeineArmedOrder.append(condition) }
        } else {
            caffeineArmedOrder.removeAll { $0 == condition }
        }
        persistCaffeineArmedOrder()
    }

    // The row's second line: the armed set, or the switch state when nothing is
    // armed. The abbreviations and the slash separator keep all four on one
    // line: the full labels joined with " + " measure 246pt and the row gives
    // the summary 138, so they would truncate.
    var caffeineSummary: String {
        let armed = caffeineArmedConditions
        if armed.isEmpty { return caffeineAlwaysOn ? "On" : "Off" }
        // The lid condition is the only one that needs a privileged switch, so
        // it is the only one that can be armed and not effective. The marker
        // keeps that visible while the dropdown is closed.
        return armed.map { $0 == .lidClose && lidSleepFailed ? "lid!" : $0.shortLabel }
            .joined(separator: "/")
    }

    // The Byper row's second line. "Off on exit" is the row's only checkbox, so
    // there is no order to keep.
    var bypassSummary: String {
        disableBypassOnQuit ? "off.on.exit" : ""
    }

    // The settings row's second line, in check order.
    private var settingsArmedOrder: [SettingsAutomation] = []

    private static func loadSettingsArmedOrder(from defaults: UserDefaults = .standard) -> [SettingsAutomation] {
        let raw = defaults.stringArray(forKey: "byp_settings_armed_order") ?? []
        var seen = Set<SettingsAutomation>()
        return raw.compactMap { SettingsAutomation(rawValue: $0) }.filter { seen.insert($0).inserted }
    }

    private func persistSettingsArmedOrder() {
        defaults.set(settingsArmedOrder.map(\.rawValue), forKey: "byp_settings_armed_order")
    }

    func isSettingsArmed(_ automation: SettingsAutomation) -> Bool {
        switch automation {
        case .connect: return autoHoldOnPlug
        case .login: return autoHoldAtLogin
        case .display: return autoHoldOnDisplay
        }
    }

    // The settings checkboxes are independent, so this arms or disarms exactly
    // one of them and leaves the other two alone.
    func setSettingsArmed(_ automation: SettingsAutomation, _ armed: Bool) {
        switch automation {
        case .connect: autoHoldOnPlug = armed
        case .login: autoHoldAtLogin = armed
        case .display: autoHoldOnDisplay = armed
        }
        if armed {
            if !settingsArmedOrder.contains(automation) { settingsArmedOrder.append(automation) }
        } else {
            settingsArmedOrder.removeAll { $0 == automation }
        }
        persistSettingsArmedOrder()
    }

    var settingsArmedAutomations: [SettingsAutomation] {
        orderedChecked(SettingsAutomation.allCases.filter { isSettingsArmed($0) }, settingsArmedOrder)
    }

    var settingsSummary: String {
        settingsArmedAutomations.map(\.shortLabel).joined(separator: "/")
    }

    // Per-app Low Power Mode arming, the same shape as caffeinate's per-app
    // condition: the bundle id set is the picker's memory, this flag is the
    // arming state. An install that already has a selection and no key starts
    // armed, so the upgrade does not silently disable the automation.
    @Published var autoLPMPerApp: Bool = false {
        didSet {
            defaults.set(autoLPMPerApp, forKey: "byp_auto_lpm_per_app")
            reconcileAutoLPM()
        }
    }

    func setAutoLPMApp(_ bundleID: String, _ enabled: Bool) {
        if enabled {
            autoLPMBundleIds.insert(bundleID)
        } else {
            autoLPMBundleIds.remove(bundleID)
        }
    }

    // The powersave row's second line: the per-app condition's abbreviation,
    // exactly like caffeinate's "p.app". The selected apps are the picker's
    // memory, not the summary.
    var lpmSummary: String {
        autoLPMPerApp ? "p.app" : ""
    }

    private static func loadAutoCaffeineBundleIds(from defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: "byp_auto_caffeine_bundle_ids") ?? [])
    }
    // Master slider (0.0 = everything off, 1.0 = fully on). Dragging it down fades the
    // menu rows out chronologically and disables each feature as the knob passes its
    // row; sliding back up over a row restores the state it had when it was disabled.
    @Published var masterLevel: Double = 1.0 {
        didSet {
            defaults.set(masterLevel, forKey: "byp_master_level")
            masterLevelMoved = true
            handleMasterRowCrossings(oldValue: oldValue)
        }
    }
    var masterEnabled: Bool { masterLevel >= 0.999 }
    // Drag direction for the knob animation: spring bounce upward, plain ease downward
    @Published var masterLevelRising: Bool = true

    func setMasterLevel(_ newLevel: Double) {
        let clamped = min(max(newLevel, 0), 1)
        masterLevelRising = clamped >= masterLevel
        masterLevel = clamped
    }

    // Mouse release on the master slider: apply whatever bypass state the drag left pending.
    func finishMasterDrag() {
        isDraggingMaster = false
        guard let desired = pendingDragPowerMode else { return }
        pendingDragPowerMode = nil
        if desired != appliedPowerMode || pendingEngineApply || isTransitioning {
            setPowerMode(desired, blocksUI: false)
        }
    }

    // Quit button: capture the live bypass state, hand the charger back to macOS
    // (the status icon stops showing our hold), then terminate. The captured flag
    // re-engages bypass at the next launch, quitting never leaves effects running.
    func saveStateAndQuit() {
        updateCaffeineAssertion(active: false)
        let wasBypassing = isPluggedIn && (isHold || appliedPowerMode == .bypass || powerMode == .bypass)
        defaults.set(wasBypassing, forKey: "byp_resume_bypass_on_launch")
        if wasBypassing {
            DispatchQueue.global(qos: .userInitiated).async {
                _ = CLIEngineBridge.disableHoldSync()
            }
        }
        if let onRequestQuit = onRequestQuit {
            onRequestQuit()
        } else {
            NSApplication.shared.terminate(nil)
        }
    }
    // Per-row master-slider cutoffs: knob position (1 - level) over the menu body
    // disables each feature as it passes down and restores it sliding back up.
    static let masterRowOrder = ["bypass", "lpm", "caffeine", "settings"]
    static func masterRowBoundary(_ key: String) -> Double {
        switch key {
        case "bypass": return 0.20
        case "lpm": return 0.45
        case "caffeine": return 0.70
        case "settings": return 0.90
        default: return 1.1
        }
    }
    private var masterRowFractions: [String: Double] = [:]
    // Enclosure vertical bounds in masterZone space (probed live), the master
    // rail clamps itself to exactly these so it never overhangs the enclosure.
    @Published var masterEnclosureTop: CGFloat = 0
    @Published var masterEnclosureBottom: CGFloat = 0
    private var masterLevelMoved = false
    func rowBoundaryFraction(_ key: String) -> Double {
        masterRowFractions[key] ?? Self.masterRowBoundary(key)
    }
    // 0 → the fade line just touched the row's top, 1 → fully passed (matches the mask band).
    func rowFadeProgress(_ key: String) -> Double {
        let p = 1 - masterLevel
        return min(max((p - (rowBoundaryFraction(key) - 0.02)) / 0.04, 0), 1)
    }
    func masterRowEnabled(_ key: String) -> Bool {
        (1 - masterLevel) < rowBoundaryFraction(key)
    }
    // Row mid-points measured live from the menu layout (fraction of the enclosure
    // height, the same mapping the grey fade line uses) so switches flip exactly
    // when the line reaches them, whatever sections are expanded.
    func updateMasterRowGeometry(_ ys: [String: CGFloat]) {
        guard let h = ys["::height"], h > 1 else { return }
        // Enclosure bounds drive the master rail's vertical clamping (published so
        // MasterPowerSwitch re-renders when expandable rows change the height).
        if let t = ys["::enctop"], let b = ys["::encbottom"], b > t {
            if masterEnclosureTop != t { masterEnclosureTop = t }
            if masterEnclosureBottom != b { masterEnclosureBottom = b }
        }
        var changed = false
        for key in Self.masterRowOrder {
            if let y = ys[key] {
                let f = min(max(Double(y) / Double(h), 0.001), 0.999)
                if masterRowFractions[key] != f { masterRowFractions[key] = f; changed = true }
            }
        }
        guard changed, masterLevelMoved else { return }
        let p = 1 - masterLevel
        for key in Self.masterRowOrder {
            setRowDisabled(key, p >= rowBoundaryFraction(key))
        }
    }
    private func setRowDisabled(_ key: String, _ disabled: Bool) {
        let isDisabled = masterRowSnapshots[key] != nil
        if disabled && !isDisabled {
            disableMasterRow(key)
        } else if !disabled && isDisabled {
            restoreMasterRow(key)
        }
    }
    private struct MasterRowSnapshot {
        var bypass: PowerMode?
        var lpm: Bool?
        var threshold: Bool?
        // The switch and the four conditions are snapshotted separately: the
        // master slider has to restore exactly the armed set it found.
        var caffeineAlways: Bool?
        var caffeineBypass: Bool?
        var caffeineLidClose: Bool?
        var caffeineCharger: Bool?
        var caffeinePerApp: Bool?
        var autoPlug: Bool?
        var autoLogin: Bool?
        var autoDisplay: Bool?
        var slowCharge: Bool?
    }
    private var masterRowSnapshots: [String: MasterRowSnapshot] = [:]

    private func handleMasterRowCrossings(oldValue: Double) {
        let pOld = 1 - oldValue, pNew = 1 - masterLevel
        guard pNew != pOld else { return }
        for key in Self.masterRowOrder {
            let f = rowBoundaryFraction(key)
            if pOld < f && pNew >= f {
                disableMasterRow(key)
            } else if pOld >= f && pNew < f {
                restoreMasterRow(key)
            }
        }
    }

    private func disableMasterRow(_ key: String) {
        var snap = masterRowSnapshots[key] ?? MasterRowSnapshot()
        switch key {
        case "slowcharge":
            if snap.slowCharge == nil { snap.slowCharge = slowChargeEnabled }
            withAnimation(.easeInOut(duration: 0.25)) { slowChargeEnabled = false }
        case "bypass":
            if snap.bypass == nil { snap.bypass = powerMode }
            withAnimation(.easeInOut(duration: 0.25)) {
                if isDraggingMaster {
                    // UI-only while the slider is held down; the engine switch fires on release
                    if powerMode != .charging { powerMode = .charging }
                    pendingDragPowerMode = .charging
                } else if isPluggedIn && (powerMode == .bypass || isHold) {
                    setPowerMode(.charging, blocksUI: false)
                } else if powerMode != .charging {
                    powerMode = .charging
                    appliedPowerMode = .charging
                }
            }
        case "lpm":
            if snap.lpm == nil { snap.lpm = isManualLowPowerMode || isLowPowerMode }
            if isManualLowPowerMode || isLowPowerMode {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isManualLowPowerMode = false
                    isLowPowerMode = false
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = CLIEngineBridge.setLowPowerModeSync(enabled: false)
                }
            }
        case "threshold":
            if snap.threshold == nil { snap.threshold = autoBypassThresholdEnabled }
            withAnimation(.easeInOut(duration: 0.25)) { autoBypassThresholdEnabled = false }
        case "caffeine":
            if snap.caffeineAlways == nil { snap.caffeineAlways = caffeineAlwaysOn }
            if snap.caffeineBypass == nil { snap.caffeineBypass = autoCaffeineOnBypass }
            if snap.caffeineLidClose == nil { snap.caffeineLidClose = autoCaffeineOnLidClose }
            if snap.caffeineCharger == nil { snap.caffeineCharger = autoCaffeineOnCharger }
            if snap.caffeinePerApp == nil { snap.caffeinePerApp = autoCaffeinePerApp }
            withAnimation(.easeInOut(duration: 0.25)) {
                caffeineAlwaysOn = false
                autoCaffeineOnBypass = false
                autoCaffeineOnLidClose = false
                autoCaffeineOnCharger = false
                autoCaffeinePerApp = false
            }
        case "settings":
            if snap.autoPlug == nil { snap.autoPlug = autoHoldOnPlug }
            if snap.autoLogin == nil { snap.autoLogin = autoHoldAtLogin }
            if snap.autoDisplay == nil { snap.autoDisplay = autoHoldOnDisplay }
            withAnimation(.easeInOut(duration: 0.25)) {
                autoHoldOnPlug = false
                autoHoldAtLogin = false
                autoHoldOnDisplay = false
            }
        default:
            break
        }
        masterRowSnapshots[key] = snap
    }

    private func restoreMasterRow(_ key: String) {
        guard let snap = masterRowSnapshots.removeValue(forKey: key) else { return }
        switch key {
        case "slowcharge":
            if let v = snap.slowCharge { withAnimation(.easeInOut(duration: 0.25)) { slowChargeEnabled = v } }
        case "bypass":
            if snap.bypass == .bypass, isPluggedIn {
                withAnimation(.easeInOut(duration: 0.25)) {
                    if isDraggingMaster {
                        if powerMode != .bypass { powerMode = .bypass }
                        pendingDragPowerMode = .bypass
                    } else {
                        setPowerMode(.bypass, blocksUI: false)
                    }
                }
            }
        case "lpm":
            if snap.lpm == true {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isManualLowPowerMode = true
                    isLowPowerMode = true
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = CLIEngineBridge.setLowPowerModeSync(enabled: true)
                }
            }
        case "threshold":
            if let t = snap.threshold { withAnimation(.easeInOut(duration: 0.25)) { autoBypassThresholdEnabled = t } }
        case "caffeine":
            withAnimation(.easeInOut(duration: 0.25)) {
                if let v = snap.caffeineAlways { caffeineAlwaysOn = v }
                if let v = snap.caffeineBypass { autoCaffeineOnBypass = v }
                if let v = snap.caffeineLidClose { autoCaffeineOnLidClose = v }
                if let v = snap.caffeineCharger { autoCaffeineOnCharger = v }
                if let v = snap.caffeinePerApp { autoCaffeinePerApp = v }
            }
        case "settings":
            withAnimation(.easeInOut(duration: 0.25)) {
                if let v = snap.autoPlug { autoHoldOnPlug = v }
                if let v = snap.autoLogin { autoHoldAtLogin = v }
                if let v = snap.autoDisplay { autoHoldOnDisplay = v }
            }
        default:
            break
        }
    }
    private var caffeinateProcess: Process?
    private var caffeineDisplayAssertion: IOPMAssertionID = 0
    private var caffeineSystemAssertion: IOPMAssertionID = 0
    private var caffeineCancellable: AnyCancellable?
    private var displayCallback: CGDisplayReconfigurationCallBack?
    // The kernel's SleepDisabled flag, mirrored from IOPMrootDomain. "On lid
    // close" is the one condition that needs a privileged switch: pmset -a
    // disablesleep is the only thing that overrides a lid close, and powerd
    // commits to Clamshell Sleep the instant the lid shuts, so the flag is held
    // while the condition is armed rather than only while the lid is closed.
    // lidSleepFailed is armed but not effective, which is what the row shows.
    @Published var lidSleepDisabled: Bool = BatteryMonitor.sleepDisabled()
    @Published var lidSleepFailed: Bool = false
    private let lidSleepQueue = DispatchQueue(label: "com.gefaass.byper.lid-sleep")
    // @Published mirror of the effective caffeinate state (manual switch OR the
    // auto-on-bypass path). caffeineActive is a plain computed property, which
    // SwiftUI cannot observe; the row reads this instead.
    @Published var caffeineEngaged: Bool = false
    var caffeineActive: Bool {
        caffeineDisplayAssertion != 0 || caffeineSystemAssertion != 0 || (caffeinateProcess?.isRunning ?? false)
    }

    private var runLoopSource: CFRunLoopSource?
    private var powerObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var willSleepObserver: NSObjectProtocol?
    private var displayObserver: NSObjectProtocol?
    private var activePollTimer: Timer?
    private var backgroundPollTimer: Timer?
    private var waveTimer: Timer?
    private var lastHoldPriorToSleep: Bool = false
    private var lastPluggedState: Bool = true
    private var lastTempBinTime: TimeInterval = 0
    
    // Persistent Session Recording Buffer
    private var logRecordingTimer: Timer?
    private var recordingStartTime: Date?
    private var sessionLogRecords: [String] = []

    init(
        defaults: UserDefaults = .standard,
        manageLoginItem: Bool = true,
        onRequestQuit: (() -> Void)? = nil
    ) {
        self.defaults = defaults
        self.manageLoginItem = manageLoginItem
        self.onRequestQuit = onRequestQuit

        let initialMode = PowerMode(rawValue: defaults.string(forKey: "byp_power_mode") ?? "charging") ?? .charging
        self.powerMode = initialMode
        self.appliedPowerMode = initialMode
        let cachedPct = defaults.integer(forKey: "byp_cached_pct")
        self.percentage = cachedPct != 0 ? cachedPct : 100
        self.isCharging = defaults.bool(forKey: "byp_cached_charging")
        self.isPluggedIn = defaults.object(forKey: "byp_cached_plugged") != nil ? defaults.bool(forKey: "byp_cached_plugged") : true
        self.isHold = defaults.bool(forKey: "byp_cached_hold")
        let lpmIds = Self.loadAutoLPMBundleIds(from: defaults)
        self.autoLPMBundleIds = lpmIds
        self.disableBypassOnQuit = defaults.bool(forKey: "byp_disable_bypass_on_quit")
        self.autoBypassThresholdEnabled = defaults.bool(forKey: "byp_auto_bypass_threshold_enabled")
        let storedThreshold = defaults.integer(forKey: "byp_auto_bypass_threshold")
        self.autoBypassThreshold = (10...90).contains(storedThreshold) ? storedThreshold : 40
        self.slowChargeEnabled = defaults.bool(forKey: "byp_slow_charge_enabled")
        self.slowChargeAlwaysOn = defaults.bool(forKey: "byp_slow_charge_always")
        self.slowChargeOffOnExit = defaults.bool(forKey: "byp_slow_charge_off_exit")
        self.autoHoldOnPlug = defaults.bool(forKey: "byp_auto_hold_on_plug")
        self.autoHoldOnDisplay = defaults.object(forKey: "byp_auto_hold_on_display") == nil ? true : defaults.bool(forKey: "byp_auto_hold_on_display")
        self.autoHoldAtLogin = defaults.bool(forKey: "byp_auto_hold_at_login")
        self.autoCaffeineOnBypass = defaults.bool(forKey: "byp_auto_caffeine_on_bypass")
        self.caffeineAlwaysOn = defaults.bool(forKey: "byp_caffeine_always_on")
        self.autoCaffeineOnLidClose = defaults.bool(forKey: "byp_auto_caffeine_on_lid_close")
        self.autoCaffeineOnCharger = defaults.bool(forKey: "byp_auto_caffeine_on_charger")
        self.autoCaffeinePerApp = defaults.bool(forKey: "byp_auto_caffeine_per_app")
        self.autoCaffeineBundleIds = Self.loadAutoCaffeineBundleIds(from: defaults)
        self.caffeineArmedOrder = Self.loadCaffeineArmedOrder(from: defaults)
        self.settingsArmedOrder = Self.loadSettingsArmedOrder(from: defaults)
        self.autoLPMPerApp = defaults.object(forKey: "byp_auto_lpm_per_app") == nil ? !lpmIds.isEmpty : defaults.bool(forKey: "byp_auto_lpm_per_app")
        self.masterLevel = defaults.object(forKey: "byp_master_level") == nil ? 1.0 : min(max(defaults.double(forKey: "byp_master_level"), 0), 1)
        if let rawPreset = defaults.string(forKey: "byp_active_preset") {
            self.activePreset = Preset(rawValue: rawPreset)
        }
        self.presetSnapshots = Self.loadPresetSnapshots(from: defaults)
        self.preActivationSnapshot = Self.loadPreActivationSnapshot(from: defaults)

        // Reap any caffeinate child a previous instance left behind before this
        // one can spawn its own. A SIGKILL or a crash never reaches the stop
        // path, so the child outlives the app and holds its assertions forever.
        Self.reapOrphanedCaffeinateChildren()
        load24hTemperatureHistory()
        // App picker renders instantly from disk cache; restart kicks the background re-scan for newly installed apps
        installedApps = Self.loadCachedInstalledApps(from: defaults)
        hasLoadedInstalledApps = !installedApps.isEmpty
        refreshInstalledApps()
        updateLoginItem(enabled: autoHoldAtLogin)
        refresh() // Full synchronous hardware probe before any UI is rendered
        registerNotification()
        
        lastPluggedState = isPluggedIn
        if autoHoldAtLogin && isPluggedIn && !isHold {
            engageAutoHoldOnPlug()
        }
        if autoHoldOnDisplay && isPluggedIn && !isHold && Self.hasExternalDisplayConnected() {
            engageAutoHoldOnPlug()
        }
        // Re-seed the last user request from hardware truth: a stale persisted
        // .bypass (app quit while bypassing, charger since resumed) must not
        // block automations like Slow Charge for the whole session.
        if isPluggedIn && appliedPowerMode == .bypass && !isHold && isCharging {
            appliedPowerMode = .charging
            powerMode = .charging
        }
        // Slow Charge owns the charger policy while enabled: automations yield to
        // it and its own switch is locked, so no legitimate bypass can exist,
        // any hold found at launch is a stale rest hold from a previous session.
        // Clear it and let the cycle take over, or it deadlocks the whole policy:
        // the reconcile reads the hold as user bypass, locks the Slow Charge
        // switch, and the cycle can never arm.
        if isPluggedIn && slowChargeEnabled && isHold {
            appliedPowerMode = .charging
            powerMode = .charging
            DispatchQueue.global(qos: .userInitiated).async {
                _ = CLIEngineBridge.disableHoldSync()
            }
        }
        // Bypass was active at last quit: the quit button disabled it for the
        // session; re-engage it now (never over Slow Charge: it owns the policy).
        if defaults.bool(forKey: "byp_resume_bypass_on_launch") {
            defaults.set(false, forKey: "byp_resume_bypass_on_launch")
            if isPluggedIn && !slowChargeEnabled {
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = CLIEngineBridge.enableHoldSync()
                }
                appliedPowerMode = .bypass
                powerMode = .bypass
            }
        }
        // Persisted Slow Charge must re-arm at launch (the didSet never fires for
        // the defaults-seeded initial value). Also normalize the mutually
        // exclusive sub-options in case a stale build persisted both on.
        if slowChargeEnabled {
            slowChargeEnabled = false
            defaults.set(false, forKey: "byp_slow_charge_enabled")
        }
        updateSlowChargeCycle()
        
        let notifName = Notification.Name("NSProcessInfoPowerStateDidChangeNotification")
        powerObserver = NotificationCenter.default.addObserver(
            forName: notifName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshIOKitOnly()
        }
        
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.autoHoldOnDisplay && self.isPluggedIn && !self.isHold && Self.hasExternalDisplayConnected() {
                self.engageAutoHoldOnPlug()
            }
        }
        
        let dispCallback: CGDisplayReconfigurationCallBack = { display, flags, userInfo in
            guard let userInfo = userInfo else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async {
                if monitor.autoHoldOnDisplay && monitor.isPluggedIn && !monitor.isHold && BatteryMonitor.hasExternalDisplayConnected() {
                    monitor.engageAutoHoldOnPlug()
                }
            }
        }
        self.displayCallback = dispCallback
        let dispContext = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CGDisplayRegisterReconfigurationCallback(dispCallback, dispContext)
        
        // Sleep / Wake Continuity Hook
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.lastHoldPriorToSleep && self.isPluggedIn {
                self.engageAutoHoldOnPlug()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self.refreshIOKitOnly()
            }
        }
        
        willSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.lastHoldPriorToSleep = (self?.isHold ?? false) && self?.slowPhase != .rest
        }
        
        // Per-App Auto Low Power Mode: event-driven window focus tracking (zero CPU polling)
        focusObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.reconcileAutoLPM()
        }

        // Deactivation fires the instant the configured app loses focus, react on it too so
        // disengaging is as fast as engaging (activation alone can race the window-server order)
        deactivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reconcileAutoLPM()
        }
        
        // Gentle background polling timer to guarantee instant status bar updates even when popover is closed.
        // .common mode keeps it firing while menus are open or the screen is asleep,
        // the threshold trigger must work with the display off.
        let bgTimer = Timer(timeInterval: 4.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if !self.isPopoverVisible && !self.isTransitioning {
                self.refreshIOKitOnly()
            }
        }
        RunLoop.main.add(bgTimer, forMode: .common)
        backgroundPollTimer = bgTimer
        
        // Auto-LPM reconciler: closing/minimizing the last window keeps the app frontmost, so no
        // activation notification fires, reconcile frontmost-app window state on a light 1s tick.
        // The same tick refreshes the two caffeinate sensors that have no notification of their own.
        let reconcileTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.reconcileAutoLPM()
            self?.reconcileCaffeine()
        }
        RunLoop.main.add(reconcileTimer, forMode: .common)
        autoLPMReconcileTimer = reconcileTimer

        // Caffeinate: one desired-state pipeline. The manual switch is the
        // always-on override and the four conditions are independent, so the
        // desired state is a plain OR over the switch and every armed condition's
        // trigger. That replaces the old edge-latched scan, which existed only to
        // remember that "on bypass" had been armed during a bypass; with a plain
        // OR there is nothing to remember, and a condition that engages always
        // releases when its trigger drops.
        let bypassEngaged = Publishers.CombineLatest3($powerMode, $isHold, $isPluggedIn)
            .map { [weak self] mode, hold, plugged -> Bool in
                // A Slow Charge rest hold is not bypass: without this exclusion the
                // caffeine auto path would latch on every rest window and flap.
                plugged && (mode == .bypass || (hold && self?.slowPhase != .rest))
            }
            .removeDuplicates()
        let switchOn = $caffeineAlwaysOn
        let condBypass = Publishers.CombineLatest($autoCaffeineOnBypass, bypassEngaged)
            .map { armed, engaged in armed && engaged }
        let condLidClose = Publishers.CombineLatest($autoCaffeineOnLidClose, $lidClosed)
            .map { armed, closed in armed && closed }
        let condCharger = Publishers.CombineLatest($autoCaffeineOnCharger, $isPluggedIn)
            .map { armed, plugged in armed && plugged }
        let condApp = Publishers.CombineLatest($autoCaffeinePerApp, $frontmostAppBundleID)
            .combineLatest($autoCaffeineBundleIds)
            .map { armedAndFront, ids in
                guard armedAndFront.0, let front = armedAndFront.1 else { return false }
                return ids.contains(front)
            }
        caffeineCancellable = Publishers.CombineLatest4(switchOn, condBypass, condLidClose, condCharger)
            .combineLatest(condApp)
            .map { conditions, app in conditions.0 || conditions.1 || conditions.2 || conditions.3 || app }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                guard let self = self else { return }
                self.updateCaffeineAssertion(active: active)
                self.caffeineEngaged = active
            }

        // While a preset is active, every toggle change the user makes is saved into that mode
        let presetA = Publishers.CombineLatest4($powerMode, $autoBypassThresholdEnabled, $autoBypassThreshold, $autoCaffeineOnBypass)
        let presetB = Publishers.CombineLatest4($caffeineAlwaysOn, $autoHoldOnPlug, $autoHoldAtLogin, $autoHoldOnDisplay)
        let presetC = Publishers.CombineLatest4($autoCaffeineOnLidClose, $autoCaffeineOnCharger, $autoCaffeinePerApp, $autoCaffeineBundleIds)
        presetCaptureCancellable = Publishers.CombineLatest4(presetA, presetB, presetC, $isLowPowerMode)
            .map { [weak self] _ -> (BatteryMonitor.Preset, PresetSnapshot)? in
                guard let self = self, self.masterEnabled, let active = self.activePreset else { return nil }
                return (active, PresetSnapshot(from: self))
            }
            .removeDuplicates { $0?.0 == $1?.0 && $0?.1 == $1?.1 }
            .sink { [weak self] pair in
                guard let self = self, let (active, snap) = pair else { return }
                self.presetSnapshots[active] = snap
                self.persistPresetSnapshots()
            }

        // Launch recovery for the lid switch. SleepDisabled is a stored system
        // setting, not an assertion, so a crash or a kill leaves it set with no
        // process to release it. Reconciling here clears a flag byper left
        // behind when the condition is no longer armed, and re-arms it when the
        // condition survived the restart. A flag the user set themselves is not
        // owned by byper and is left alone.
        reconcileLidSleep()
    }

    func startActivePolling() {
        isPopoverVisible = true
        // The first poll shells out to the CLI engine and blocks the main
        // thread for about 150ms. Run it while the status item highlight is
        // still fading in and the button cannot redraw, and the highlight
        // drops out and snaps back: a visible blink on every click. Let the
        // popover settle first, then poll.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.isPopoverVisible else { return }
            self.refresh()
            self.refreshEnergyApps()
        }
        
        activePollTimer?.invalidate()
        // .common mode: keep polling while other menus track the cursor or the screen sleeps
        activePollTimer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isPopoverVisible, !self.isTransitioning else { return }
            self.refresh()
            self.refreshEnergyApps()
        }
        RunLoop.main.add(activePollTimer!, forMode: .common)
        
        // High-freq wave phase accumulator: 60fps, continuous regardless of speed changes
        waveTimer?.invalidate()
        lastWaveTime = Date().timeIntervalSinceReferenceDate
        let wt = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isPopoverVisible, self.masterEnabled else { return }
            let now = Date().timeIntervalSinceReferenceDate
            let dt = now - self.lastWaveTime
            self.lastWaveTime = now
            let base: Double = 1.3, fast: Double = 2.2
            let speed: Double
            if self.isTransitioning, let start = self.transitionStartTime {
                let elapsed = Date().timeIntervalSince(start)
                let t = min(elapsed / 0.8, 1.0)
                speed = base + (fast - base) * (t * t * t)
            } else if let end = self.transitionEndTime {
                let elapsed = Date().timeIntervalSince(end)
                if elapsed < 1.4 {
                    let t = elapsed / 1.4
                    let inv = 1.0 - t
                    speed = fast - (fast - base) * (1.0 - inv * inv * inv)
                } else {
                    speed = base
                }
            } else {
                speed = base
            }
            if dt > 0 && dt < 0.15 {
                self.wavePhase += dt * speed
            }
        }
        RunLoop.main.add(wt, forMode: .common)
        waveTimer = wt
    }

    func stopActivePolling() {
        isPopoverVisible = false
        activePollTimer?.invalidate()
        activePollTimer = nil
        waveTimer?.invalidate()
        waveTimer = nil
    }

    // MARK: - Persistent Background Telemetry Logger
    func startLogRecording() {
        guard !isRecordingLog else { return }
        isRecordingLog = true
        recordingStartTime = Date()
        recordingDurationSec = 0
        sessionLogRecords.removeAll()
        
        // Take initial snapshot
        recordSingleLogSample(elapsed: 0)
        recordedSampleCount = sessionLogRecords.count
        
        // Spawns background timer that persists across window close / open
        logRecordingTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isRecordingLog, let start = self.recordingStartTime else { return }
            let elapsed = Int(Date().timeIntervalSince(start))
            self.recordingDurationSec = elapsed
            self.recordSingleLogSample(elapsed: elapsed)
            self.recordedSampleCount = self.sessionLogRecords.count
        }
        RunLoop.main.add(timer, forMode: .common)
        logRecordingTimer = timer
    }

    func stopLogRecording() {
        guard isRecordingLog else { return }
        isRecordingLog = false
        logRecordingTimer?.invalidate()
        logRecordingTimer = nil
    }

    func resetLogRecording() {
        isRecordingLog = false
        logRecordingTimer?.invalidate()
        logRecordingTimer = nil
        recordingDurationSec = 0
        recordedSampleCount = 0
        sessionLogRecords.removeAll()
        exportMessage = "Reset [ok]"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            if self?.exportMessage == "Reset [ok]" {
                self?.exportMessage = ""
            }
        }
    }

    private func recordSingleLogSample(elapsed: Int) {
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm:ss"
        let tStr = timeFmt.string(from: Date())

        let status = CLIEngineBridge.getStatus()
        let amps = status?.amperage_mA ?? 0
        let temp = status?.temperature_C ?? self.temperature
        let watts = status?.wattage_W ?? self.currentWatts
        let volts = Double(status?.voltage_mV ?? 0) / 1000.0

        let stateStr: String
        if self.isHold {
            stateStr = "Bypass (Hold)"
        } else if self.isCharging {
            stateStr = "Fast Charging"
        } else if self.isPluggedIn {
            stateStr = "AC Attached"
        } else {
            stateStr = "On Battery"
        }

        let powerStr = String(format: "%.2f W", abs(watts))
        let tempStr = String(format: "%.2f°C", temp)
        let elapsedStr = String(format: "+%02d:%02d:%02d", elapsed / 3600, (elapsed / 60) % 60, elapsed % 60)
        let battStr = "\(self.percentage)%"
        let ncrStr = status?.notChargingReason.map { String(format: "0x%08X", $0) } ?? "-"
        let ncrDesc = status?.notChargingReasonDesc ?? ""
        let voltStr = String(format: "%.3f V", volts)
        let cyclesStr = "\(status?.cycleCount ?? 0)"
        let adapterW = status?.adapterWatts ?? 0
        let adapterStr = adapterW > 0 ? "\(adapterW) W" : "-"
        let lpmStr = self.isLowPowerMode ? "On" : "Off"
        let caffeineStr = self.caffeineActive ? "On" : "Off"
        let cellMin = status.map { s -> Int in
            // cell voltages aren't in the JSON snapshot; SoC pack voltage is the proxy
            s.voltage_mV ?? 0
        }
        let healthStr = status?.deviceName ?? "-"

        // Columns: Time, Elapsed, Batt %, Power State, Current (mA), Power (W),
        // Voltage (V), Temp (°C), NCR (hex), NCR Description, Cycles,
        // Adapter (W), LPM, Caffeinate, Battery Chip, Pack mV
        let line = "\(tStr),\(elapsedStr),\(battStr),\(stateStr),\(amps),\(powerStr),\(voltStr),\(tempStr),\(String(format: "0x%08X", status?.notChargingReason ?? 0)),\(ncrDesc),\(cyclesStr),\(adapterStr),\(lpmStr),\(caffeineStr),\(healthStr),\(cellMin ?? 0)"
        sessionLogRecords.append(line)
    }

    private static func generateSystemHardwareHeader(adapterInfo: String, isPluggedIn: Bool) -> [String] {
        var lines: [String] = []
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let dateStr = dateFormatter.string(from: Date())
        
        var model = "Mac"
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        if size > 0 {
            var modelBuf = [CChar](repeating: 0, count: size)
            sysctlbyname("hw.model", &modelBuf, &size, nil, 0)
            model = String(cString: modelBuf)
        }
        
        var cpuBrand = "Apple Silicon"
        size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        if size > 0 {
            var cpuBuf = [CChar](repeating: 0, count: size)
            sysctlbyname("machdep.cpu.brand_string", &cpuBuf, &size, nil, 0)
            cpuBrand = String(cString: cpuBuf)
        }
        
        var osVersion = ""
        size = 0
        sysctlbyname("kern.osproductversion", nil, &size, nil, 0)
        if size > 0 {
            var osBuf = [CChar](repeating: 0, count: size)
            sysctlbyname("kern.osproductversion", &osBuf, &size, nil, 0)
            osVersion = String(cString: osBuf)
        }
        var osBuild = ""
        size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        if size > 0 {
            var buildBuf = [CChar](repeating: 0, count: size)
            sysctlbyname("kern.osversion", &buildBuf, &size, nil, 0)
            osBuild = String(cString: buildBuf)
        }
        let fullOs = "macOS \(osVersion) (Build \(osBuild))"
        
        let status = CLIEngineBridge.getStatus()
        let cycles = status?.cycleCount ?? 0
        let adInfo = adapterInfo.isEmpty ? (status?.adapterDesc ?? (isPluggedIn ? "USB-PD / MagSafe Charger" : "Unplugged (On Battery)")) : adapterInfo
        
        lines.append("BYPER POWER & BATTERY LOG,,,,,,")
        lines.append(String(format: "Timestamp: %@,,,,,,", dateStr))
        lines.append(String(format: "Mac Model: %@ (%d CPU Cores),,,,,,", model, ProcessInfo.processInfo.activeProcessorCount))
        lines.append(String(format: "Processor: %@,,,,,,", cpuBrand))
        lines.append(String(format: "Operating Sys: %@,,,,,,", fullOs))
        lines.append(String(format: "Battery Info: %d Charge Cycles,,,,,,", cycles))
        lines.append(String(format: "Power Adapter: %@,,,,,,", adInfo))
        lines.append(",,,,,,")
        lines.append(",")
        lines.append("Time,Elapsed,Batt %,Power State,Current (mA),Power (W),Voltage (V),Temp (°C),NCR (hex),NCR Description,Cycles,Adapter (W),LPM,Caffeinate,Battery Chip,Pack mV")
        return lines
    }

    func exportSessionLog(completion: @escaping (String?, Bool) -> Void) {
        // Snapshot main-thread UI/published state before hopping to a worker
        // queue so concurrent timer ticks cannot race on sessionLogRecords or
        // @Published properties.
        let recordsSnapshot = self.sessionLogRecords
        let sampleCount = recordsSnapshot.count
        let pctSnapshot = self.percentage
        let holdSnapshot = self.isHold
        let chargingSnapshot = self.isCharging
        let pluggedSnapshot = self.isPluggedIn
        let tempSnapshot = self.temperature
        let wattsSnapshot = self.currentWatts
        let lpmSnapshot = self.isLowPowerMode
        let caffeineSnapshot = self.caffeineActive
        let adapterSnapshot = self.adapterInfo

        DispatchQueue.global(qos: .userInitiated).async {
            let timeFmt = DateFormatter()
            timeFmt.dateFormat = "yyyyMMdd-HHmmss"
            let timeStamp = timeFmt.string(from: Date())
            let desktopUrl = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: "/tmp")
            let fileUrl = desktopUrl.appendingPathComponent("byper-session-\(timeStamp).csv")
            
            let headerLines = Self.generateSystemHardwareHeader(
                adapterInfo: adapterSnapshot,
                isPluggedIn: pluggedSnapshot
            )
            var bodyLines: [String] = []
            
            if !recordsSnapshot.isEmpty {
                bodyLines = recordsSnapshot
            } else {
                let timeFmtSample = DateFormatter()
                timeFmtSample.dateFormat = "HH:mm:ss"
                let tStr = timeFmtSample.string(from: Date())
                let status = CLIEngineBridge.getStatus()
                let amps = status?.amperage_mA ?? 0
                let temp = status?.temperature_C ?? tempSnapshot
                let watts = status?.wattage_W ?? wattsSnapshot
                let stateStr = holdSnapshot ? "Bypass (Hold)" : (chargingSnapshot ? "Fast Charging" : (pluggedSnapshot ? "AC Connected" : "On Battery"))

                bodyLines.append("\(tStr),+00:00:00,\(pctSnapshot)%,\(stateStr),\(amps),\(String(format: "%.2f W", abs(watts))),\(String(format: "%.3f V", Double(status?.voltage_mV ?? 0) / 1000.0)),\(String(format: "%.2f°C", temp)),\(String(format: "0x%08X", status?.notChargingReason ?? 0)),\(status?.notChargingReasonDesc ?? ""),\(status?.cycleCount ?? 0),\(status?.adapterWatts ?? 0),\(lpmSnapshot ? "On" : "Off"),\(caffeineSnapshot ? "On" : "Off"),\(status?.deviceName ?? "-"),\(status?.voltage_mV ?? 0)")
            }
            
            let fullContent = (headerLines + bodyLines + [
                ",,,,,,",
                String(format: "SUMMARY: %d samples recorded | Log File: %@", max(1, sampleCount), fileUrl.lastPathComponent)
            ]).joined(separator: "\n") + "\n"
            
            do {
                try fullContent.write(to: fileUrl, atomically: true, encoding: .utf8)
                DispatchQueue.main.async {
                    completion(fileUrl.path, true)
                }
            } catch {
                DispatchQueue.main.async {
                    completion(nil, false)
                }
            }
        }
    }

    // AC detach makes any in-flight bypass apply moot: the engine needs the
    // charger, and a still-running CLI round would race the replug re-engage for
    // the LLDB lock. Kill it and bump the round so its completion is discarded.
    // Without this, `pendingEngineApply` survives the unplug and the replug
    // re-engage is silently swallowed by setPowerMode's same-mode early return,
    // the UI latches bypass while the hardware never engages it.
    private func cancelInFlightApplyForUnplug() {
        guard isTransitioning || pendingEngineApply else { return }
        CLIEngineBridge.cancelActivePowerCommand()
        transitionTicker?.invalidate()
        transitionTicker = nil
        transitionStartTime = nil
        transitionEndTime = nil
        transitionMessage = ""
        counterValue = 0
        counterCounting = false
        counterTicker?.invalidate()
        counterTicker = nil
        isTransitioning = false
        pendingEngineApply = false
        pendingEngineMode = nil
        targetPowerMode = nil
        powerModeRoundId += 1 // discard the killed round's completion
    }

    // Ultra-lightweight in-process IOKit query (0.0% CPU, no subprocess spawning)
    func refreshIOKitOnly() {
        var foundSmartBattery = false
        
        let matchDict = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMasterPortDefault, matchDict)
        if service != 0 {
            var propDict: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propDict, kCFAllocatorDefault, 0) == kIOReturnSuccess,
               let dict = propDict?.takeRetainedValue() as? [String: Any] {
                foundSmartBattery = true
                
                if let cur = dict["CurrentCapacity"] as? Int,
                   let maxCap = dict["MaxCapacity"] as? Int, maxCap > 0 {
                    // Avoid IEEE-754 truncation (e.g. (58.0 / 100.0) * 100.0 == 57.99999999999999).
                    let pct = maxCap == 100 ? cur : Int((Double(cur) * 100.0 / Double(maxCap)).rounded())
                    let clamped = min(max(pct, 0), 100)
                    if self.percentage != clamped {
                        self.percentage = clamped
                    }
                }
                
                let extConn = dict["ExternalConnected"] as? Bool ?? false
                let isChargingRaw = dict["IsCharging"] as? Bool ?? false
                let amps = (dict["Amperage"] as? Int) ?? (dict["InstantAmperage"] as? Int) ?? 0
                
                var notChargingReason: UInt32 = 0
                var pmuConfigured: Int = 0
                var isChargingCD: Int = 0
                if let chargerData = dict["ChargerData"] as? [String: Any] {
                    notChargingReason = UInt32((chargerData["NotChargingReason"] as? Int) ?? 0)
                    pmuConfigured = (chargerData["PMUConfigured"] as? Int) ?? 0
                    isChargingCD = (chargerData["IsCharging"] as? Int) ?? 0
                }
                
                let nowPlugged = extConn
                self.lastIOKitAmps = amps
                self.lastIOKitNCR = notChargingReason
                if nowPlugged && !self.lastPluggedState {
                    self.isPluggedIn = true
                    let shouldBypass = self.autoHoldOnPlug || self.lastHoldPriorToUnplug || self.powerMode == .bypass || self.appliedPowerMode == .bypass
                    self.lastHoldPriorToUnplug = false
                    if shouldBypass {
                        self.engageAutoHoldOnPlug()
                    }
                } else if !nowPlugged && self.lastPluggedState {
                    let wasBypassing = (self.isHold || self.appliedPowerMode == .bypass || self.powerMode == .bypass) && slowPhase != .rest
                    self.lastHoldPriorToUnplug = wasBypassing
                    if wasBypassing {
                        self.powerMode = .bypass
                    }
                    self.cancelInFlightApplyForUnplug()
                }
                let wasPlugged = self.isPluggedIn
                self.lastPluggedState = nowPlugged
                self.isPluggedIn = nowPlugged
                if nowPlugged != wasPlugged { self.updateSlowChargeCycle() }
                
                if nowPlugged {
                    // At full battery a user-requested bypass shows as plain
                    // idle/full (NCR 0), that IS the goal state, so with bypass
                    // intent set, full-idle counts as holding.
                    let fullIdle = percentage >= 95 && !isChargingRaw && abs(amps) < 100
                    let isBypassActive = (((notChargingReason & 0x01000000) != 0) && abs(amps) < 100 && !isChargingRaw) ||
                                         (appliedPowerMode == .bypass && fullIdle)
                    self.isHold = isBypassActive
                    
                    if isBypassActive || (notChargingReason & 0x01000000) != 0 || isChargingCD == 0 || !isChargingRaw || amps <= 0 {
                        self.isCharging = false
                    } else if notChargingReason == 0 && (pmuConfigured > 0 || isChargingCD == 1 || isChargingRaw) && amps > 0 {
                        self.isCharging = true
                    } else {
                        self.isCharging = isChargingRaw
                    }
                } else {
                    self.isHold = false
                    self.isCharging = false
                    self.isTransitioning = false
                    self.transitionStartTime = nil
                    self.transitionMessage = ""
                }
                
                if let tempRaw = (dict["BatteryData"] as? [String: Any])?["Temperature"] as? Int, tempRaw > 0 {
                    var c = (Double(tempRaw) / 100.0) - 273.15
                    if c < 0 || c > 100 {
                        c = Double(tempRaw) / 10.0
                    }
                    if c > 0 && c < 100 {
                        self.temperature = c
                        self.update24hTemperatureSample(c)
                    }
                }
            }
            IOObjectRelease(service)
        }
        
        if !foundSmartBattery {
            self.lastIOKitAmps = 0
            self.lastIOKitNCR = 0
            // Fallback to IOPS
            if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
               let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
                for ps in sources {
                    guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
                    if let cur = desc[kIOPSCurrentCapacityKey] as? Int,
                       let maxCap = desc[kIOPSMaxCapacityKey] as? Int, maxCap > 0 {
                        let pct = maxCap == 100 ? cur : Int((Double(cur) * 100.0 / Double(maxCap)).rounded())
                        let clamped = min(max(pct, 0), 100)
                        if self.percentage != clamped {
                            self.percentage = clamped
                        }
                    }
                    self.isCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
                    if let psState = desc[kIOPSPowerSourceStateKey] as? String {
                        let nowPlugged = (psState == kIOPSACPowerValue)
                        if nowPlugged && !self.lastPluggedState {
                            self.isPluggedIn = true
                            let shouldBypass = self.autoHoldOnPlug || self.lastHoldPriorToUnplug || self.powerMode == .bypass || self.appliedPowerMode == .bypass
                            self.lastHoldPriorToUnplug = false
                            if shouldBypass {
                                self.engageAutoHoldOnPlug()
                            }
                        } else if !nowPlugged && self.lastPluggedState {
                            let wasBypassing = (self.isHold || self.appliedPowerMode == .bypass || self.powerMode == .bypass) && slowPhase != .rest
                            self.lastHoldPriorToUnplug = wasBypassing
                            if wasBypassing {
                                self.powerMode = .bypass
                            }
                            self.cancelInFlightApplyForUnplug()
                        }
                        self.lastPluggedState = nowPlugged
                        self.isPluggedIn = nowPlugged
                        if !nowPlugged {
                            self.isHold = false
                            self.isCharging = false
                            self.isTransitioning = false
                    self.transitionStartTime = nil
                            self.transitionMessage = ""
                        }
                    }
                }
            }
        }
        
        if #available(macOS 12.0, *) {
            let systemLPM = ProcessInfo.processInfo.isLowPowerModeEnabled
            if !systemLPM && self.isManualLowPowerMode {
                self.isManualLowPowerMode = false
            }
            if !systemLPM && self.isAutoLPMTriggered {
                self.isAutoLPMTriggered = false
            }
            self.isLowPowerMode = systemLPM
        } else {
            // macOS 11 has no public low-power query; manual + auto-LPM flags still drive the UI
            self.isLowPowerMode = self.isAutoLPMTriggered || self.isManualLowPowerMode
        }
        checkAutoBypassThreshold()
        
        // Reconcile powerMode/appliedPowerMode from hardware truth when plugged in,
        // in steady state (no apply in flight) and not mid slider drag.
        // The previous `!bypassActiveOrPending` gate was self-blocking: that flag is
        // true whenever powerMode == .bypass, so a bypass whose hardware hold had
        // silently dropped could never be walked back and the icon lied forever.
        // `!isTransitioning` keeps a legitimate in-flight apply authoritative.
        if self.isPluggedIn && !pendingEngineApply && !isTransitioning && !isDraggingMaster {
            if self.isHold {
                // A Slow Charge rest hold is ours, not user bypass, don't let the
                // reconcile flip the bypass switch on during rest windows.
                if slowPhase != .rest {
                    if powerMode != .bypass { powerMode = .bypass }
                    if appliedPowerMode != .bypass { appliedPowerMode = .bypass }
                }
            } else if self.isCharging || ((self.lastIOKitNCR & 0x01000000) == 0 && self.lastIOKitAmps > 50) {
                if powerMode != .charging { powerMode = .charging }
                if appliedPowerMode != .charging { appliedPowerMode = .charging }
            }
        }
        
        // Format Subtitle
        if !self.isPluggedIn {
            self.powerSourceTitle = "Battery Power"
            self.isHold = false
            self.isCharging = false
        } else if self.isHold || self.powerMode == .bypass {
            self.powerSourceTitle = "Power Adapter (Hold)"
        } else if self.isCharging {
            self.powerSourceTitle = "Power Adapter (Charging)"
        } else {
            self.powerSourceTitle = "Power Adapter (Full)"
        }
    }

    // Only one or another: true from the moment a bypass is requested (including
    // the multi-second CLI/LLDB apply window, when powerMode/appliedPowerMode
    // still read .charging) until it is disengaged.
    var bypassActiveOrPending: Bool {
        powerMode == .bypass || isHold || (isTransitioning && targetPowerMode == .bypass)
    }

    func setPowerMode(_ mode: PowerMode, blocksUI: Bool = true) {
        // Restored from the working backup: no same-mode short-circuit and no
        // isTransitioning guard, both could wedge on stale state and silently
        // swallow enable/disable. Every toggle issues a real CLI round-trip.
        // blocksUI=false (master-slider passes): the CLI round-trip still runs and
        // powerMode only flips on apply, but the transition UI/flag is skipped so
        // the slider is never frozen by the bypass milisec timer.
        guard isPluggedIn else { return }
        // Only one or another: bypass cannot engage while Slow Charge owns the
        // policy. Refused at the model so every caller (switch, master slider,
        // App Intents) is covered - the UI lock alone was bypassable during the
        // LLDB apply window.
        if mode == .bypass && slowChargeEnabled { return }
        // Same-mode apply already in flight: stacking a second CLI round-trip
        // restarts the transition/counter timers on every completion and the
        // counter loops. Ignore repeats of the request that is running.
        if isTransitioning, targetPowerMode == mode { return }
        if pendingEngineApply, pendingEngineMode == mode { return }

        // Interrupt any in-flight apply moving in the opposite direction
        if isTransitioning || pendingEngineApply {
            CLIEngineBridge.cancelActivePowerCommand()
            transitionTicker?.invalidate()
            transitionTicker = nil
            transitionStartTime = nil
            transitionEndTime = nil
            transitionMessage = ""
            counterValue = 0
            counterCounting = false
            counterTicker?.invalidate()
            counterTicker = nil
            isTransitioning = false
            pendingEngineApply = false
            pendingEngineMode = nil
            targetPowerMode = nil

            // cancelActivePowerCommand() is best-effort: the killed CLI may have
            // already landed on hardware, and its completion handler is discarded
            // by the round guard below. Re-poll IOKit after a short settle delay
            // and reconcile from hardware truth instead of trusting the snapshot.
            // Only clear signals win: isHold -> bypass, isCharging -> charging.
            // Ambiguous idle keeps the snapshot. Skipped when a newer round is
            // already in flight (fall-through below), its completion syncs.
            let interruptRound = powerModeRoundId + 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, self.powerModeRoundId == interruptRound,
                      !self.isTransitioning, !self.pendingEngineApply else { return }
                self.refreshIOKitOnly()
                if self.isHold {
                    self.appliedPowerMode = .bypass
                    self.powerMode = .bypass
                } else if self.isCharging || ((self.lastIOKitNCR & 0x01000000) == 0 && self.lastIOKitAmps > 50) {
                    self.appliedPowerMode = .charging
                    self.powerMode = .charging
                }
                self.refresh()
            }

            // If returning to the already-applied mode before the in-flight apply took effect:
            if appliedPowerMode == mode {
                powerModeRoundId = interruptRound
                powerMode = mode
                refresh()
                return
            }
        }

        powerModeRoundId += 1
        let currentRound = powerModeRoundId
        if blocksUI {
            counterStart = Date()
            startCounterTicker()
            targetPowerMode = mode
            if mode == .charging {
                // Manual resume while below threshold: suppress threshold re-engage until SoC rises above it
                thresholdSnoozed = true
            }
            isTransitioning = true
            transitionStartTime = Date()
            transitionMessage = (mode == .bypass ? "Engaging bypass..." : "Resuming charging...")
            startTransitionTicker()
        } else {
            if mode == .charging { thresholdSnoozed = true }
            powerMode = mode  // UI flips instantly; status icon waits for the apply
            pendingEngineApply = true
            pendingEngineMode = mode
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result = CLIEngineBridge.setPowerModeSync(mode)
            // C-level powerui already polled IOKit and confirmed the hardware state, no need to re-poll here
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.powerModeRoundId == currentRound else {
                    // This round was interrupted by a newer toggle. Discard its results.
                    return
                }
                if result.exitCode == 0 {
                    self.powerMode = mode
                    self.appliedPowerMode = mode
                } else {
                    // Apply failed after full verify window. Sync BOTH the UI mode and
                    // the engine-confirmed mode to hardware truth so we never strand the
                    // icon latched on .bypass when the engine couldn't land the hold
                    // (or latched on .charging when a stale hold is still live).
                    if self.isHold {
                        self.powerMode = .bypass
                        self.appliedPowerMode = .bypass
                    } else {
                        self.powerMode = .charging
                        self.appliedPowerMode = .charging
                    }
                    self.refresh()
                }
                // Never-both invariant: if a race latched Slow Charge while bypass
                // was applying, bypass wins and the flag clears.
                if mode == .bypass && self.slowChargeEnabled {
                    self.slowChargeEnabled = false
                }
                if blocksUI {
                    self.isTransitioning = false
                    self.transitionTicker?.invalidate()
                    self.transitionStartTime = nil
                    self.transitionEndTime = Date()
                    self.targetPowerMode = nil
                    self.transitionMessage = ""
                    self.counterValue = 0
                    self.counterCounting = false
                    self.counterTicker?.invalidate()
                    self.counterTicker = nil
                } else {
                    self.pendingEngineApply = false
                    self.pendingEngineMode = nil
                }
                self.updateSlowChargeCycle()
                self.refresh()
            }
        }
    }

    // MARK: - Presets (Travel / Docked, click to activate, click again to restore; long-press a name to rename)

    enum Preset: String, CaseIterable, Codable {
        case travel
        case docked
    }

    struct PresetSnapshot: Codable, Equatable {
        var powerModeRaw: String
        var lpmOn: Bool
        var thresholdEnabled: Bool
        var threshold: Int
        var caffeineAuto: Bool
        var caffeineAlways: Bool
        // Optional so snapshots written before the extra conditions existed still
        // decode. A missing value means "not armed", which is what those builds
        // could express.
        var caffeineOnLidClose: Bool?
        var caffeineOnCharger: Bool?
        var caffeinePerApp: Bool?
        var autoOnPlug: Bool
        var autoAtLogin: Bool
        var autoOnDisplay: Bool

        init(from m: BatteryMonitor) {
            powerModeRaw = m.powerMode.rawValue
            lpmOn = m.isLowPowerMode
            thresholdEnabled = m.autoBypassThresholdEnabled
            threshold = m.autoBypassThreshold
            caffeineAuto = m.autoCaffeineOnBypass
            caffeineAlways = m.caffeineAlwaysOn
            caffeineOnLidClose = m.autoCaffeineOnLidClose
            caffeineOnCharger = m.autoCaffeineOnCharger
            caffeinePerApp = m.autoCaffeinePerApp
            autoOnPlug = m.autoHoldOnPlug
            autoAtLogin = m.autoHoldAtLogin
            autoOnDisplay = m.autoHoldOnDisplay
        }

        func apply(to m: BatteryMonitor) {
            let mode = BatteryMonitor.PowerMode(rawValue: powerModeRaw) ?? .charging
            if m.isPluggedIn {
                m.setPowerMode(mode)
            } else {
                m.powerMode = mode
                m.appliedPowerMode = mode
            }
            m.isManualLowPowerMode = lpmOn
            m.isLowPowerMode = lpmOn
            DispatchQueue.global(qos: .userInitiated).async {
                _ = CLIEngineBridge.setLowPowerModeSync(enabled: lpmOn)
            }
            m.autoBypassThresholdEnabled = thresholdEnabled
            m.autoBypassThreshold = threshold
            m.autoCaffeineOnBypass = caffeineAuto
            m.caffeineAlwaysOn = caffeineAlways
            // A snapshot from before the extra conditions existed carries only the
            // two flags above, and the optional ones decode as nil, so it restores
            // exactly the set it could express.
            m.autoCaffeineOnLidClose = caffeineOnLidClose ?? false
            m.autoCaffeineOnCharger = caffeineOnCharger ?? false
            m.autoCaffeinePerApp = caffeinePerApp ?? false
            m.autoHoldOnPlug = autoOnPlug
            m.autoHoldAtLogin = autoAtLogin
            m.autoHoldOnDisplay = autoOnDisplay
        }
    }

    // Neither mode is active on a fresh install
    @Published var activePreset: Preset? = nil {
        didSet {
            if let p = activePreset { defaults.set(p.rawValue, forKey: "byp_active_preset") }
            else { defaults.removeObject(forKey: "byp_active_preset") }
        }
    }
    // Rename state (long-press a mode name in the popover to edit it)
    @Published var renamingPreset: Preset? = nil
    @Published var renameText: String = ""

    private var presetSnapshots: [Preset: PresetSnapshot] = [:]
    private var preActivationSnapshot: PresetSnapshot? = nil
    private var presetCaptureCancellable: AnyCancellable?

    private static func loadPresetSnapshots(from defaults: UserDefaults = .standard) -> [Preset: PresetSnapshot] {
        guard let data = defaults.data(forKey: "byp_preset_snapshots"),
              let decoded = try? JSONDecoder().decode([Preset: PresetSnapshot].self, from: data) else { return [:] }
        return decoded
    }

    private static func loadPreActivationSnapshot(from defaults: UserDefaults = .standard) -> PresetSnapshot? {
        guard let data = defaults.data(forKey: "byp_preset_pre_activation"),
              let decoded = try? JSONDecoder().decode(PresetSnapshot.self, from: data) else { return nil }
        return decoded
    }

    private func persistPresetSnapshots() {
        if let data = try? JSONEncoder().encode(presetSnapshots) {
            defaults.set(data, forKey: "byp_preset_snapshots")
        }
    }

    func togglePreset(_ preset: Preset) {
        if activePreset == preset {
            deactivatePreset()
        } else {
            activatePreset(preset)
        }
    }

    func activatePreset(_ preset: Preset) {
        // Remember the user's current setup so deactivating restores it exactly
        preActivationSnapshot = PresetSnapshot(from: self)
        if let data = try? JSONEncoder().encode(preActivationSnapshot) {
            defaults.set(data, forKey: "byp_preset_pre_activation")
        }
        activePreset = preset
        if let saved = presetSnapshots[preset] {
            saved.apply(to: self)
        } else {
            applyFactoryPreset(preset)
        }
        // A fresh activation starts from the factory defaults; only re-activating
        // after a manual customization (captured by the Combine pipeline) reuses them
        presetSnapshots[preset] = nil
        persistPresetSnapshots()
    }

    private func deactivatePreset() {
        activePreset = nil
        if let snap = preActivationSnapshot {
            snap.apply(to: self)
            preActivationSnapshot = nil
            defaults.removeObject(forKey: "byp_preset_pre_activation")
        }
    }

    // Factory defaults, used the first time a mode is activated (no saved customization yet)
    private func applyFactoryPreset(_ preset: Preset) {
        switch preset {
        case .travel:
            isManualLowPowerMode = true
            isLowPowerMode = true
            DispatchQueue.global(qos: .userInitiated).async {
                _ = CLIEngineBridge.setLowPowerModeSync(enabled: true)
            }
            caffeineAlwaysOn = true
        case .docked:
            autoCaffeineOnBypass = true
            if isPluggedIn {
                setPowerMode(.bypass)
            }
        }
    }

    func presetDisplayName(_ preset: Preset) -> String {
        defaults.string(forKey: "byp_preset_name_\(preset.rawValue)")
            ?? (preset == .travel ? "Travel" : "Docked")
    }

    func setPresetName(_ preset: Preset, _ name: String) {
        let key = "byp_preset_name_\(preset.rawValue)"
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == presetDisplayName(preset) {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(trimmed, forKey: key)
        }
        objectWillChange.send()
    }

    // MARK: - Per-App Automatic Low Power Mode

    func loadInstalledAppsIfNeeded() {
        guard !hasLoadedInstalledApps, !isDiscoveringApps else { return }
        refreshInstalledApps()
    }

    // Restarts re-scan in background; list renders instantly from disk cache in the meantime
    private func refreshInstalledApps() {
        guard !isDiscoveringApps else { return }
        isDiscoveringApps = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apps = Self.scanInstalledApps()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isDiscoveringApps = false
                self.hasLoadedInstalledApps = true
                guard !apps.isEmpty || self.installedApps.isEmpty else { return }
                self.installedApps = apps
                Self.persistInstalledApps(apps, to: self.defaults)
            }
        }
    }

    private static let installedAppsCacheKey = "byp_cached_installed_apps"

    private static func loadCachedInstalledApps(from defaults: UserDefaults = .standard) -> [InstalledAppInfo] {
        guard let raw = defaults.array(forKey: installedAppsCacheKey) as? [[String: String]] else { return [] }
        return raw.compactMap { dict in
            guard let bundleID = dict["bundleID"], let name = dict["name"], let path = dict["path"] else { return nil }
            return InstalledAppInfo(bundleID: bundleID, name: name, path: path)
        }
    }

    private static func persistInstalledApps(_ apps: [InstalledAppInfo], to defaults: UserDefaults = .standard) {
        let raw = apps.map { ["bundleID": $0.bundleID, "name": $0.name, "path": $0.path] }
        defaults.set(raw, forKey: installedAppsCacheKey)
    }

    private static func scanInstalledApps() -> [InstalledAppInfo] {
        let fileManager = FileManager.default
        var seenBundleIDs = Set<String>()
        var apps: [InstalledAppInfo] = []
        for directory in ["/Applications", "/System/Applications", "/System/Applications/Utilities"] {
            guard let contents = try? fileManager.contentsOfDirectory(atPath: directory) else { continue }
            for item in contents where item.hasSuffix(".app") {
                let path = directory + "/" + item
                guard let bundle = Bundle(url: URL(fileURLWithPath: path)),
                      let bundleID = bundle.bundleIdentifier,
                      seenBundleIDs.insert(bundleID).inserted else { continue }
                // Strict folder-visible name, exactly as listed in Finder
                let name = (item as NSString).deletingPathExtension
                apps.append(InstalledAppInfo(bundleID: bundleID, name: name, path: path))
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // Auto-LPM counts a listed app as focused only while one of its windows is the frontmost
    // real window on screen. Clicking a menu bar icon, the desktop files or the wallpaper never
    // takes the front window away, so Battery Saver stays enabled through those.
    func reconcileAutoLPM() {
        // The manual switch outranks the per-app automation: while it is on the
        // reconciler never touches LPM. Master slider stand-down wins too (the
        // row was deliberately disabled, auto must not sneak it back on).
        guard masterRowEnabled("lpm"), !isManualLowPowerMode else { return }
        // The per-app checkbox is the arming state, so unchecking it releases a
        // hold this path owns even while the armed app is still frontmost. A
        // windowless frontmost app reads as no owner, which releases too.
        let ownerBundleID = Self.frontmostRealWindowOwnerBundleID()
        let shouldEngage = autoLPMPerApp && ownerBundleID.map { autoLPMBundleIds.contains($0) } ?? false
        // Desired-state comparison, not edge-only: re-engages after the manual
        // switch goes off with an auto app still frontmost, clears a latched
        // engagement when the selection empties, and self-heals a failed apply.
        // The per-app trigger also outranks the OS-level LPM: if macOS LPM is
        // somehow off while an auto app is frontmost, re-assert it.
        if shouldEngage {
            // The armed app is frontmost, so the automation owns LPM. Claim it
            // even when LPM is already on: a restart inherits the previous
            // session's hold, and without the claim the release below would
            // never fire. Re-assert it if something turned it off.
            isAutoLPMTriggered = true
            if !isLowPowerMode {
                isLowPowerMode = true
                CLIEngineBridge.setLowPowerMode(enabled: true)
            }
        } else if isAutoLPMTriggered {
            isAutoLPMTriggered = false
            isLowPowerMode = false
            CLIEngineBridge.setLowPowerMode(enabled: false)
        }
    }

    // MARK: - Caffeinate sensors

    // AppleClamshellState on IOPMrootDomain is the lid switch. It is a CFBoolean
    // that reads false with the lid open and true once the lid is shut, and it is
    // present on every Apple laptop; a desktop has no IOPMrootDomain property and
    // reads false, which leaves "On lid close" armed but never satisfied.
    static func clamshellClosed() -> Bool {
        let service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(
            service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() else { return false }
        // CFBoolean is toll-free bridged to NSNumber, so no force cast is needed.
        return (value as? NSNumber)?.boolValue ?? false
    }

    // Refreshes the two caffeinate triggers that have no published signal of their
    // own. Both are guarded on change: @Published fires objectWillChange on every
    // assignment, and a 1s tick that republished the same value would re-render the
    // whole popover once a second for nothing.
    func reconcileCaffeine() {
        let lid = Self.clamshellClosed()
        if lid != lidClosed { lidClosed = lid }
        let front = Self.frontmostRealWindowOwnerBundleID()
        if front != frontmostAppBundleID { frontmostAppBundleID = front }
    }

    // SleepDisabled on IOPMrootDomain is the kernel's own answer to "may this
    // machine sleep". pmset -a disablesleep writes it, and reading it needs no
    // root, which is what makes the read-back below possible.
    static func sleepDisabled() -> Bool {
        let service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(
            service, "SleepDisabled" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() else { return false }
        return (value as? NSNumber)?.boolValue ?? false
    }

    // Applies the privileged lid switch to match the armed condition. Serialized
    // on its own queue so a fast arm/disarm pair cannot land out of order, and
    // never prompts: this is a background reconcile, not a user action. The
    // state is read back from the kernel rather than parsed from the CLI, so a
    // CLI that reports success without the flag actually moving cannot fool the
    // row into claiming the lid is covered.
    func reconcileLidSleep() {
        let armed = autoCaffeineOnLidClose
        lidSleepQueue.async { [weak self] in
            let result = CLIEngineBridge.setLidSleep(armed: armed)
            let disabled = BatteryMonitor.sleepDisabled()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.lidSleepDisabled = disabled
                self.lidSleepFailed = armed && !disabled
                if armed && !disabled {
                    NSLog("byper: lid sleep switch not confirmed: \(result.output)")
                }
            }
        }
    }

    // The active app, but only while it owns a normal-level (layer 0) window with
    // real bounds. Menu bar (24), status items (25), popovers and the desktop
    // layer sit outside layer 0 and are skipped.
    //
    // The scan is restricted to the active app on purpose. Scanning every
    // on-screen window front to back returned the last app that still had a
    // window, so switching to a windowless app (Finder with no windows open)
    // left the previous app's window in front and the per-app hold never
    // released. A windowless active app now reads as no owner, which releases.
    static func frontmostRealWindowOwnerBundleID() -> String? {
        guard let active = NSWorkspace.shared.frontmostApplication,
              let bundleID = active.bundleIdentifier,
              let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for window in windowList {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double, width > 0,
                  let height = bounds["Height"] as? Double, height > 0,
                  let pid = window[kCGWindowOwnerPID as String] as? Int,
                  pid == active.processIdentifier else { continue }
            return bundleID
        }
        return nil
    }

    // Cached native icons: the picker re-renders with the 60fps wave timer while the popover is
    // open, NSWorkspace icon lookups per row per frame made scrolling janky
    func icon(for app: InstalledAppInfo) -> NSImage {
        if let cached = appIconCache[app.bundleID] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        appIconCache[app.bundleID] = icon
        return icon
    }

    // Auto Bypass at Threshold: engage hold once SoC drops to the configured threshold.
    // Manual resume snoozes the trigger until the battery climbs back above the threshold.
    func checkAutoBypassThreshold() {
        // The threshold automation is not offered (it currently only engages
        // while this switch is freshly toggled and has known reliability
        // issues). Stale persisted state must not auto-engage.
        if autoBypassThresholdEnabled {
            autoBypassThresholdEnabled = false
        }
    }

    func engageAutoHoldOnPlug() {
        // Slow Charge owns the charger policy while enabled: no automation
        // (display, plug memory, wake, login, threshold) may engage bypass over
        // it. The cycle's rest holds are the only holds it should ever see.
        guard !slowChargeEnabled else {
            return
        }
        guard !isTransitioning else {
            return
        }
        guard isPluggedIn && !isHold else {
            return
        }
        setPowerMode(.bypass, blocksUI: false)
    }

    static func hasExternalDisplayConnected() -> Bool {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return displays.contains { CGDisplayIsBuiltin($0) == 0 }
    }

    // 30fps elapsed readout for the in-row transition timer (TimelineView needs macOS 14+)
    private func startTransitionTicker() {
        transitionTicker?.invalidate()
        transitionElapsed = 0
        let t0 = Date()
        let ticker = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isTransitioning else { return }
            self.transitionElapsed = Date().timeIntervalSince(t0)
            // Hard cap: if the apply never completes (CLI wedged, pipe held by a
            // grandchild, helper prompt dismissed), end the transition after 60 s
            // instead of counting forever. The user can re-toggle.
            if self.transitionElapsed > 60 {
                self.isTransitioning = false
                self.targetPowerMode = nil
                self.transitionStartTime = nil
                self.transitionMessage = ""
                self.transitionTicker?.invalidate()
                self.transitionTicker = nil
            }
        }
        RunLoop.main.add(ticker, forMode: .common)
        transitionTicker = ticker
    }

    // 30fps graph counter: counts up while a switch is in flight (including master-slider
    // passes, which skip the transition UI), then snaps back to 0.00s on apply.
    private func startCounterTicker() {
        counterTicker?.invalidate()
        counterCounting = true
        let t0 = counterStart
        let ticker = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.isTransitioning || self.pendingEngineApply {
                // Hard cap: same ceiling as the transition ticker. A wedged
                // pendingEngineApply must not count forever.
                let elapsed = Date().timeIntervalSince(t0)
                if elapsed > 60 {
                    self.counterValue = 0
                    self.counterCounting = false
                    self.counterTicker?.invalidate()
                    self.counterTicker = nil
                } else {
                    self.counterValue = elapsed
                }
            } else {
                self.counterValue = 0
                self.counterCounting = false
                self.counterTicker?.invalidate()
                self.counterTicker = nil
            }
        }
        RunLoop.main.add(ticker, forMode: .common)
        counterTicker = ticker
    }

    // MARK: - Auto Caffeine (Prevent Display Sleep & System Sleep)

    // The child record is one file, the same shape the CLI uses for its own
    // caffeinate at /tmp/byp_caffeine.<uid>.pid. It holds the child pid, the
    // pid of the app instance that spawned it and the child's start time. The
    // CLI's file is a different path, so nothing here can ever match it.
    private static var caffeinateChildPath: String {
        "/tmp/byp_app_caffeine.\(getuid())"
    }

    // PROC_PIDPATHINFO_MAXSIZE is a C macro Swift cannot import: 4 * MAXPATHLEN.
    private static let pidPathSize = Int(MAXPATHLEN) * 4

    private static func processPath(_ pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: pidPathSize)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func processIsCaffeinate(_ pid: pid_t) -> Bool {
        processPath(pid) == "/usr/bin/caffeinate"
    }

    // The start time is the process identity: a pid that has been recycled
    // carries a different one, so a stale record can never signal a stranger.
    private static func processStartTime(_ pid: pid_t) -> (sec: UInt64, usec: UInt64)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return (info.pbi_start_tvsec, info.pbi_start_tvusec)
    }

    // A live byper still owns the child, so the reaper leaves it alone. A pid
    // that has been recycled by something else is not an owner.
    private static func processIsLiveByper(_ pid: pid_t) -> Bool {
        guard kill(pid, 0) == 0 || errno == EPERM else { return false }
        if let path = processPath(pid), path.hasSuffix("/byper.app/Contents/MacOS/byper") {
            return true
        }
        return ByperHostController.isGuiLockHeld(by: pid)
    }

    private func recordCaffeinateChild(_ pid: pid_t) {
        guard let start = Self.processStartTime(pid) else { return }
        try? "\(pid) \(getpid()) \(start.sec) \(start.usec)\n".write(
            toFile: Self.caffeinateChildPath,
            atomically: true,
            encoding: .utf8
        )
    }

    private func forgetCaffeinateChild(_ pid: pid_t) {
        let path = Self.caffeinateChildPath
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let fields = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        // Only drop the record if it is still ours: a second instance may have
        // replaced it with its own child.
        guard fields.count == 4, pid_t(fields[0]) == pid else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    // Reaps a child left behind by an app instance that died without running
    // its stop path (SIGKILL, a crash, a force quit). Only the pid in our own
    // record is a candidate, so a caffeinate the user started by hand and the
    // one the CLI's automation runner owns are never touched.
    static func reapOrphanedCaffeinateChildren() {
        let path = caffeinateChildPath
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let fields = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        guard fields.count == 4,
              let child = pid_t(fields[0]),
              let owner = pid_t(fields[1]),
              let recordedSec = UInt64(fields[2]),
              let recordedUsec = UInt64(fields[3]) else {
            try? FileManager.default.removeItem(atPath: path)
            return
        }
        if owner > 0, processIsLiveByper(owner) { return }
        // The pid must still be the process we spawned. A recycled pid belongs
        // to someone else, so it is dropped without a signal.
        if let start = processStartTime(child),
           start.sec == recordedSec, start.usec == recordedUsec,
           processIsCaffeinate(child) {
            kill(child, SIGTERM)
        }
        try? FileManager.default.removeItem(atPath: path)
    }

    // terminate() only posts SIGTERM. Without the wait the pid is still live
    // when the next arm spawns a replacement, and a quit can exit before the
    // signal lands, which is how the children were left behind.
    private func terminateCaffeinateChild(_ proc: Process) {
        let pid = proc.processIdentifier
        if proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(2)
            while proc.isRunning && Date() < deadline {
                usleep(20000)
            }
            if proc.isRunning {
                kill(pid, SIGKILL)
                proc.waitUntilExit()
            }
        }
        forgetCaffeinateChild(pid)
    }

    private func updateCaffeineAssertion(active: Bool) {
        if active {
            // 1. In-process IOPMAssertions (prevent both display and system idle sleep)
            if caffeineDisplayAssertion == 0 {
                var dispID = IOPMAssertionID(0)
                if IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "byper: display sleep prevented" as CFString,
                    &dispID
                ) == kIOReturnSuccess {
                    caffeineDisplayAssertion = dispID
                }
            }
            if caffeineSystemAssertion == 0 {
                var sysID = IOPMAssertionID(0)
                if IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "byper: system sleep prevented" as CFString,
                    &sysID
                ) == kIOReturnSuccess {
                    caffeineSystemAssertion = sysID
                }
            }
            // 2. Native macOS caffeinate subprocess (-d for display, -i for system idle)
            // System-wide recognized by macOS powerd and pmset -g assertions
            if caffeinateProcess == nil || !(caffeinateProcess?.isRunning ?? false) {
                let proc = Process()
                proc.launchPath = "/usr/bin/caffeinate"
                proc.arguments = ["-d", "-i"]
                do {
                    try proc.run()
                    caffeinateProcess = proc
                    recordCaffeinateChild(proc.processIdentifier)
                } catch {
                    // In-process assertions above provide fallback
                }
            }
        } else {
            // Release in-process assertions
            if caffeineDisplayAssertion != 0 {
                IOPMAssertionRelease(caffeineDisplayAssertion)
                caffeineDisplayAssertion = 0
            }
            if caffeineSystemAssertion != 0 {
                IOPMAssertionRelease(caffeineSystemAssertion)
                caffeineSystemAssertion = 0
            }
            // Terminate native caffeinate subprocess
            if let proc = caffeinateProcess {
                terminateCaffeinateChild(proc)
                caffeinateProcess = nil
            }
        }
    }

    // Called from applicationWillTerminate. The monitor's deinit is not
    // guaranteed to run before exit, so the quit path stops the child itself.
    func stopCaffeineForTermination() {
        updateCaffeineAssertion(active: false)
        caffeineEngaged = false
    }

    func refresh() {
        refreshIOKitOnly()
        
        // Query Unified CLI Engine for Hardware Bypass Hold State & Telemetry
        if let status = CLIEngineBridge.getStatus() {
            if let ac = status.acAttached {
                let wasPlugged = self.isPluggedIn
                self.isPluggedIn = ac
                if !ac {
                    // Mirror the IOKit unplug edge: record the hold BEFORE
                    // clearing it, or a CLI poll that wins the race erases the
                    // bypass memory and the replug never re-engages (the random
                    // "bypass forgotten" flip).
                    if wasPlugged {
                        let wasBypassing = (self.isHold || self.appliedPowerMode == .bypass || self.powerMode == .bypass) && self.slowPhase != .rest
                        self.lastHoldPriorToUnplug = wasBypassing
                        if wasBypassing {
                            self.powerMode = .bypass
                        }
                        self.lastPluggedState = false
                        self.cancelInFlightApplyForUnplug()
                    }
                    self.isHold = false
                    self.isCharging = false
                } else if !wasPlugged {
                    // This poller saw the re-plug first: run the same connect
                    // edge as the IOKit path. lastPluggedState must be synced
                    // here too or BOTH pollers fire their edge independently.
                    self.lastPluggedState = true
                    let shouldBypass = self.autoHoldOnPlug || self.lastHoldPriorToUnplug || self.powerMode == .bypass || self.appliedPowerMode == .bypass
                    self.lastHoldPriorToUnplug = false
                    if shouldBypass && !self.isTransitioning {
                        self.engageAutoHoldOnPlug()
                    }
                }
            }
            if let ch = status.isCharging {
                self.isCharging = self.isPluggedIn && ch
            }
            let ncr = status.notChargingReason ?? 0
            let holdActive = status.holdActive ?? false
            let amps = status.amperage_mA ?? 0
            self.isHold = self.isPluggedIn && (holdActive || ((ncr & 0x01000000) != 0 && abs(amps) < 50 && !self.isCharging))
            if let pct = status.percentage, self.percentage != pct {
                self.percentage = pct
            }
            if let temp = status.temperature_C, temp > 0 {
                self.temperature = temp
                update24hTemperatureSample(temp)
            }
            if self.isPluggedIn, let adW = status.adapterWatts, adW > 0 {
                let v = Double(status.adapterVoltage_mV ?? 20000) / 1000.0
                let a = Double(status.adapterCurrent_mA ?? 2250) / 1000.0
                self.adapterInfo = String(format: "%.0fV @ %.2fA (%dW)", v, a, adW)
            } else if !self.isPluggedIn {
                let v = Double(status.voltage_mV ?? 12000) / 1000.0
                let w = status.wattage_W ?? 0.0
                self.adapterInfo = String(format: "%.1fW @ %.1fV", w, v)
            } else {
                self.adapterInfo = ""
            }
            
            self.currentWatts = status.wattage_W ?? 0.0

            // Reconcile mode from SMC-backed telemetry too: IORegistry's
            // IsCharging and Amperage can lag 8+ seconds behind real B0AC
            // current after `byper off`, which otherwise leaves the bypass
            // pill stuck on while tens of watts charge the battery.
            if self.isPluggedIn && !self.pendingEngineApply && !self.isTransitioning && !self.isDraggingMaster {
                if self.isHold {
                    if self.slowPhase != .rest {
                        if self.powerMode != .bypass { self.powerMode = .bypass }
                        if self.appliedPowerMode != .bypass { self.appliedPowerMode = .bypass }
                    }
                } else if self.isCharging || ((ncr & 0x01000000) == 0 && amps > 50) {
                    if self.powerMode != .charging { self.powerMode = .charging }
                    if self.appliedPowerMode != .charging { self.appliedPowerMode = .charging }
                }
            }
        } else {
            if !self.isPluggedIn {
                self.isHold = false
                self.isCharging = false
                self.adapterInfo = ""
            }
        }
        

    }
    
    private func load24hTemperatureHistory() {
        if let saved = defaults.array(forKey: "byp_24h_temp_history") as? [Double], saved.count == 24 {
            self.temperatureHistory = saved
        } else {
            let base = 32.0
            self.temperatureHistory = (0..<24).map { i in
                let hourVariation = sin(Double(i) / 24.0 * .pi * 2.0) * 0.8
                return base + hourVariation
            }
            save24hTemperatureHistory()
        }
        lastTempBinTime = Date().timeIntervalSince1970
    }
    
    private func update24hTemperatureSample(_ temp: Double) {
        let now = Date().timeIntervalSince1970
        guard !temperatureHistory.isEmpty else {
            temperatureHistory = Array(repeating: temp, count: 24)
            return
        }

        var history = temperatureHistory
        let lastIdx = history.count - 1
        // Reject sensor glitches: a jump larger than 8°C between polls is a
        // misread (the Kelvin/deci-celsius fallback flips scale on bad
        // registers), not physics. Skipping it removes the sudden graph cuts.
        if abs(temp - history[lastIdx]) > 8.0 && history[lastIdx] > 0 {
            return
        }
        history[lastIdx] = (0.02 * temp) + (0.98 * history[lastIdx])

        if now - lastTempBinTime >= 3600 {
            history.removeFirst()
            history.append(temp)
            lastTempBinTime = now
            save24hTemperatureHistory()
        }

        self.temperatureHistory = history
    }
    
    private func save24hTemperatureHistory() {
        defaults.set(temperatureHistory, forKey: "byp_24h_temp_history")
    }
    
    func refreshEnergyApps() {
        guard isPopoverVisible else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apps = CLIEngineBridge.fetchHighEnergyApps()
            DispatchQueue.main.async {
                self?.highEnergyApps = apps
            }
        }
    }

    private func updateLoginItem(enabled: Bool) {
        guard manageLoginItem else { return }
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    if SMAppService.mainApp.status != .enabled {
                        try SMAppService.mainApp.register()
                    }
                } else {
                    if SMAppService.mainApp.status == .enabled {
                        try SMAppService.mainApp.unregister()
                    }
                }
            } catch {
                NSLog("byper: SMAppService updateLoginItem failed: \(error)")
            }
        }
    }

    private func registerNotification() {
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        runLoopSource = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx = ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { monitor.refreshIOKitOnly() }
        }, context)?.takeRetainedValue()

        if let source = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, CFRunLoopMode.commonModes)
        }
    }

    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        updateCaffeineAssertion(active: false)
        caffeineEngaged = false
        caffeineCancellable?.cancel()
        caffeineCancellable = nil
        presetCaptureCancellable?.cancel()
        presetCaptureCancellable = nil
        if let callback = displayCallback {
            let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
            CGDisplayRemoveReconfigurationCallback(callback, context)
            displayCallback = nil
        }
        if let dispObs = displayObserver {
            NotificationCenter.default.removeObserver(dispObs)
            displayObserver = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, CFRunLoopMode.commonModes)
            runLoopSource = nil
        }
        if let obs = powerObserver {
            NotificationCenter.default.removeObserver(obs)
            powerObserver = nil
        }
        if let wakeObs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObs)
            wakeObserver = nil
        }
        if let sleepObs = willSleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObs)
            willSleepObserver = nil
        }
        if let focusObs = focusObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(focusObs)
            focusObserver = nil
        }
        if let deactivateObs = deactivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(deactivateObs)
            deactivateObserver = nil
        }
        backgroundPollTimer?.invalidate()
        backgroundPollTimer = nil
        activePollTimer?.invalidate()
        activePollTimer = nil
        waveTimer?.invalidate()
        waveTimer = nil
        logRecordingTimer?.invalidate()
        logRecordingTimer = nil
        autoLPMReconcileTimer?.invalidate()
        autoLPMReconcileTimer = nil
        slowCycleTimer?.invalidate()
        slowCycleTimer = nil
        transitionTicker?.invalidate()
        transitionTicker = nil
        counterTicker?.invalidate()
        counterTicker = nil
        isPopoverVisible = false
        renamingPreset = nil
        renameText = ""
    }

    deinit {
        shutdown()
    }
}
