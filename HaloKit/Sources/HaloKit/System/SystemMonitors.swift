import Foundation
import AppKit
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import CoreGraphics

// MARK: - Power

/// Battery charge, charger state and Low Power Mode.
@MainActor
public final class PowerMonitor {
    public struct State: Equatable, Sendable {
        public var hasBattery = false
        public var charge = 1.0          // 0...1
        public var isPluggedIn = false
        public var isCharging = false
        public var isCharged = false
        public var lowPowerMode = false
    }

    public private(set) var state = State()
    public var onChange: ((State) -> Void)?
    private var runLoopSource: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?

    public init() {}

    public func start() {
        refresh()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }
        lowPowerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    public func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        runLoopSource = nil
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
    }

    public func refresh() {
        var s = State()
        s.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                      (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
                s.hasBattery = true
                let current = Double(d[kIOPSCurrentCapacityKey] as? Int ?? 100)
                let max = Double(d[kIOPSMaxCapacityKey] as? Int ?? 100)
                s.charge = max > 0 ? min(1, current / max) : 1
                s.isPluggedIn = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                s.isCharging = d[kIOPSIsChargingKey] as? Bool ?? false
                s.isCharged = (d[kIOPSIsChargedKey] as? Bool ?? false) || (s.isPluggedIn && !s.isCharging && s.charge >= 0.99)
            }
        }
        if s != state {
            state = s
            onChange?(s)
        }
    }
}

// MARK: - CPU / thermal load

/// CPU use across all cores (0...1), raised by thermal pressure.
@MainActor
public final class LoadMonitor {
    public private(set) var load = 0.0
    private var previous: [UInt32]?
    private var timer: Timer?

    public init() {}

    public func start() {
        guard timer == nil else { return }
        sample()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil; previous = nil }

    private func sample() {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        let ticks = (0..<Int(infoCount)).map { UInt32(bitPattern: info[$0]) }
        defer { previous = ticks }
        guard let previous, previous.count == ticks.count else { return }
        var busy: UInt64 = 0, total: UInt64 = 0
        for cpu in 0..<Int(cpuCount) {
            let base = cpu * Int(CPU_STATE_MAX)
            for state in 0..<Int(CPU_STATE_MAX) {
                let delta = UInt64(ticks[base + state] &- previous[base + state])
                total += delta
                if state != Int(CPU_STATE_IDLE) { busy += delta }
            }
        }
        let cpu = total > 0 ? Double(busy) / Double(total) : 0
        let thermal: Double = switch ProcessInfo.processInfo.thermalState {
            case .nominal: 0
            case .fair: 0.4
            case .serious: 0.75
            case .critical: 1
            @unknown default: 0
        }
        load = load + (max(cpu, thermal) - load) * 0.5
    }
}

// MARK: - Screen sleep / lock

/// Tells Halo when effects should pause: display asleep, screen locked, or Low Power Mode.
@MainActor
public final class ScreenStateMonitor {
    public private(set) var displayAsleep = false
    public private(set) var locked = false
    public var onChange: (() -> Void)?
    /// The screen is usable again (display woke, Mac woke, screen unlocked, or this user's session
    /// came back). Brightness changes made meanwhile may not have reached the logo, because macOS
    /// applies them through the built-in display; re-apply the light.
    public var onWake: (() -> Void)?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    public init() {}

    public func start() {
        let ws = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()
        observe(ws, NSWorkspace.screensDidSleepNotification) { $0.displayAsleep = true }
        observe(ws, NSWorkspace.screensDidWakeNotification) { $0.displayAsleep = false; $0.onWake?() }
        observe(ws, NSWorkspace.didWakeNotification) { $0.onWake?() }
        observe(dnc, Notification.Name("com.apple.screenIsLocked")) { $0.locked = true }
        observe(dnc, Notification.Name("com.apple.screenIsUnlocked")) { $0.locked = false; $0.onWake?() }
        observe(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.onWake?() }
    }

    public func stop() {
        for (center, token) in tokens { center.removeObserver(token) }
        tokens.removeAll()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor (ScreenStateMonitor) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                body(self)
                self.onChange?()
            }
        }
        tokens.append((center, token))
    }
}

// MARK: - Lid

/// Lid open/closed and whether an external display is attached.
@MainActor
public final class LidMonitor {
    public private(set) var isClosed = false
    public private(set) var hasExternalDisplay = false
    public var onChange: (() -> Void)?
    private var timer: Timer?

    public init() {}

    public func start() {
        guard timer == nil else { return }
        poll()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil }

    private func poll() {
        let closed = Self.clamshellClosed()
        let external = Self.externalDisplayConnected()
        if closed != isClosed || external != hasExternalDisplay {
            isClosed = closed
            hasExternalDisplay = external
            onChange?()
        }
    }

    public static func clamshellClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (value as? Bool) ?? false
    }

    public static func externalDisplayConnected() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }
}

// MARK: - Staying awake with the lid closed

/// Keeps the Mac awake with the lid closed for a limited time.
///
/// macOS sleeps on lid close (without an external display) regardless of ordinary sleep
/// assertions. Halo asks the power manager to disable clamshell sleep (an IOPMrootDomain
/// user-client call that may need admin rights; `isClamshellOverrideAvailable` reports whether it
/// worked) plus a PreventSystemSleep assertion, and always releases both after `maxDuration`,
/// when the Mac gets hot, or when Halo quits.
@MainActor
public final class SleepPreventer {
    public var maxDuration: TimeInterval = 30 * 60
    public private(set) var isActive = false
    public private(set) var isClamshellOverrideAvailable: Bool?
    private var assertion: IOPMAssertionID = 0
    private var deadline: Timer?
    private var thermalObserver: NSObjectProtocol?

    public init() {}

    public func begin() {
        guard !isActive else { return }
        isActive = true
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "Halo: keep the logo glowing with the lid closed" as CFString, &assertion)
        isClamshellOverrideAvailable = Self.setClamshellSleepDisabled(true)
        let t = Timer(timeInterval: maxDuration, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.end() } }
        RunLoop.main.add(t, forMode: .common)
        deadline = t
        thermalObserver = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                let s = ProcessInfo.processInfo.thermalState
                if s == .serious || s == .critical { self?.end() }
            }
        }
    }

    public func end() {
        guard isActive else { return }
        isActive = false
        deadline?.invalidate()
        deadline = nil
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        _ = Self.setClamshellSleepDisabled(false)
    }

    /// RootDomainUserClient selector kPMSetClamshellSleepState. Returns whether the call was accepted.
    static func setClamshellSleepDisabled(_ disabled: Bool) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connect) == KERN_SUCCESS else { return false }
        defer { IOServiceClose(connect) }
        var input: UInt64 = disabled ? 1 : 0
        let kPMSetClamshellSleepState: UInt32 = 12  // xnu IOPMLibDefs.h
        return IOConnectCallScalarMethod(connect, kPMSetClamshellSleepState, &input, 1, nil, nil) == KERN_SUCCESS
    }
}

// MARK: - Idle time

public enum UserIdle {
    /// Seconds since the last keyboard, mouse or trackpad input.
    public static func seconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}
