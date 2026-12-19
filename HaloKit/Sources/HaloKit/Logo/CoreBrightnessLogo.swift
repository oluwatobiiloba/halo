import Foundation
import ObjectiveC
import IOKit
import CoreGraphics

/// The lid logo through CoreBrightness's private `BrightnessSystemClient`.
///
/// Findings behind this file are in docs/logo-api-notes.md. This is the only place in Halo that
/// uses the private API, so a macOS update that changes it only needs fixing here.
/// Works without root from an unsandboxed app.
@MainActor
public final class CoreBrightnessLogo: LogoHardware {
    private typealias CopyFn = @convention(c) (NSObject, Selector, NSString) -> Unmanaged<AnyObject>?
    private typealias SetFn = @convention(c) (NSObject, Selector, AnyObject, NSString) -> Bool
    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let client: NSObject?
    private let copySel = NSSelectorFromString("copyPropertyForKey:")
    private let setSel = NSSelectorFromString("setProperty:forKey:")
    private var copyImp: CopyFn?
    private var setImp: SetFn?
    private var getBrightness: GetBrightnessFn?
    private var setBrightness: SetBrightnessFn?

    public private(set) var isSupported = false

    public init() {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

        if let cls = NSClassFromString("BrightnessSystemClient") as? NSObject.Type {
            let c = cls.init()
            client = c
            if c.responds(to: copySel), c.responds(to: setSel) {
                copyImp = unsafeBitCast(c.method(for: copySel), to: CopyFn.self)
                setImp = unsafeBitCast(c.method(for: setSel), to: SetFn.self)
            }
        } else {
            client = nil
        }
        if let ds = displayServices,
           let g = dlsym(ds, "DisplayServicesGetBrightness"),
           let s = dlsym(ds, "DisplayServicesSetBrightness") {
            getBrightness = unsafeBitCast(g, to: GetBrightnessFn.self)
            setBrightness = unsafeBitCast(s, to: SetBrightnessFn.self)
        }
        isSupported = Self.hasLogoLED() && readState() != nil && readMode() != nil
    }

    /// True if this Mac has the PWM-driven logo LED (`bklb-backlight`).
    public static func hasLogoLED() -> Bool {
        guard let matching = IOServiceMatching("AppleARMPWMDevice") else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        var found = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            if IORegistryEntryCreateCFProperty(service, "pwm-backlight-control" as CFString, kCFAllocatorDefault, 0) != nil {
                found = true
            }
            IOObjectRelease(service)
        }
        return found
    }

    // MARK: LogoHardware

    public func setOn(_ on: Bool) {
        set("LEBacklightMode", NSNumber(value: on ? 2 : 0))
    }

    public func setFadeDuration(_ seconds: Double) {
        set("LEPWMFactorFadeDuration", NSNumber(value: max(0, seconds)))
    }

    public func setCurve(_ curve: LogoCurve, kind: LogoCurve.Kind) {
        guard curve.isWellFormed else { return }
        set(kind.rawValue, curve.points as NSArray)
    }

    /// Re-setting the screen to the brightness it already has makes CoreBrightness re-evaluate the
    /// logo. The screen doesn't change. Only call this at human speed (it uses the screen's
    /// brightness path), never per animation frame.
    public func applyCurvesNow() {
        guard let get = getBrightness, let set = setBrightness else { return }
        let display = Self.builtInDisplay() ?? CGMainDisplayID()
        var value: Float = 0
        guard get(display, &value) == 0, value.isFinite else { return }
        _ = set(display, value)
    }

    public func readState() -> LogoReadout? {
        guard let s = copy("LEPWMState") as? [String: Any] else { return nil }
        func d(_ k: String) -> Double { (s[k] as? NSNumber)?.doubleValue ?? 0 }
        return LogoReadout(appliedNits: d("AppliedNits"), finalNits: d("FinalNits"), displayNits: d("DisplayNits"),
                           lux: d("Lux"), minNits: d("MinNitsRestriction"), maxNits: d("MaxNitsRestriction"))
    }

    public func readCurve(_ kind: LogoCurve.Kind) -> LogoCurve? {
        guard let raw = copy(kind.rawValue) as? [[NSNumber]] else { return nil }
        let curve = LogoCurve(points: raw.map { $0.map(\.doubleValue) })
        return curve.isWellFormed ? curve : nil
    }

    public func readMode() -> Int? {
        (copy("LEBacklightMode") as? NSNumber)?.intValue
    }

    public func reportClamshell(closed: Bool) {
        set("ClamshellUpdate", NSNumber(value: closed))
    }

    // MARK: Private

    @discardableResult
    private func set(_ key: String, _ value: AnyObject) -> Bool {
        guard let client, let setImp else { return false }
        return setImp(client, setSel, value, key as NSString)
    }

    private func copy(_ key: String) -> AnyObject? {
        guard let client, let copyImp else { return nil }
        return copyImp(client, copySel, key as NSString)?.takeRetainedValue()
    }

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}
