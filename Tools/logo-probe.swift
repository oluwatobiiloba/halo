// logo-probe: spike tool for the MacBook Pro (PROLED XDR) lid logo LED.
//
// Talks to CoreBrightness's private BrightnessSystemClient to discover which
// logo ("LE") properties can be read and written without root.
//
// Usage: swift Tools/logo-probe.swift <command> [args]
//   state                              print LEBacklightMode + LEPWMState
//   get <key>                          read any BrightnessSystemClient key
//   watch [seconds]                    sample LEPWMState at 10 Hz
//   set <key> <number>                 setProperty:forKey: then sample for 2 s
//   setdisp <key> <number> <id>        setProperty:withKey:andDisplay: then sample
//   square <key> <lo> <hi> <hz> <sec>  square-wave a key, sample AppliedNits
//   clamshell <0|1>                    IOPMrootDomain clamshell-sleep disable
//   restore                            LEBacklightMode=2, NitsMultiplier=1, Factor=1
//
// If the logo ever gets stuck off, Apple's recovery command is:
//   sudo defaults delete com.apple.CoreBrightness LEBacklightMode

import Foundation
import ObjectiveC
import IOKit
import IOKit.pwr_mgt
import CoreGraphics

setvbuf(stdout, nil, _IOLBF, 0)

guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
      let clientClass = NSClassFromString("BrightnessSystemClient") as? NSObject.Type else {
    print("CoreBrightness / BrightnessSystemClient not available"); exit(1)
}
let client = clientClass.init()

typealias CopyFn = @convention(c) (NSObject, Selector, NSString) -> Unmanaged<AnyObject>?
typealias SetFn = @convention(c) (NSObject, Selector, AnyObject, NSString) -> Bool
typealias SetDispFn = @convention(c) (NSObject, Selector, AnyObject, NSString, UInt64) -> Bool

let copySel = NSSelectorFromString("copyPropertyForKey:")
let setSel = NSSelectorFromString("setProperty:forKey:")
let setDispSel = NSSelectorFromString("setProperty:withKey:andDisplay:")
let copyImp = unsafeBitCast(client.method(for: copySel), to: CopyFn.self)
let setImp = unsafeBitCast(client.method(for: setSel), to: SetFn.self)
let setDispImp = unsafeBitCast(client.method(for: setDispSel), to: SetDispFn.self)

func get(_ key: String) -> AnyObject? { copyImp(client, copySel, key as NSString)?.takeRetainedValue() }
func set(_ key: String, _ value: AnyObject) -> Bool { setImp(client, setSel, value, key as NSString) }

func pwmState() -> [String: Any] { (get("LEPWMState") as? [String: Any]) ?? [:] }

func fmt(_ s: [String: Any]) -> String {
    let keys = ["AppliedNits", "FinalNits", "DisplayNits", "NitsMultiplier", "Factor", "Lux", "MinNitsRestriction", "MaxNitsRestriction"]
    return keys.map { k in
        let v = s[k].map { "\($0)" } ?? "-"
        return "\(k)=\(v)"
    }.joined(separator: " ")
}

func sample(seconds: Double, hz: Double = 10) {
    let start = Date()
    while Date().timeIntervalSince(start) < seconds {
        let t = Date().timeIntervalSince(start)
        print(String(format: "%6.2fs ", t) + "mode=\(get("LEBacklightMode").map { "\($0)" } ?? "nil") " + fmt(pwmState()))
        Thread.sleep(forTimeInterval: 1 / hz)
    }
}

// Apple's default curves, read from this Mac before any change (see docs/logo-api-notes.md).
let defaultCurves: [String: [[Double]]] = [
    "LEPWMBrightnessNitsMapping": [[0, 0], [0.1000000014901161, 12.5], [16.84000015258789, 12.5],
                                   [34.11999893188477, 28.6200008392334], [50, 45.36999893188477],
                                   [69.11000061035156, 65.51999664306641], [140, 150], [300, 300],
                                   [600, 1000], [3.402823466385289e38, 1000]],
    "LEPWMLuxToMaxNitsRestrictionMapping": [[0, 180], [190, 1000], [3.402823e38, 1000]],
    "LEPWMLuxToMinNitsRestrictionMapping": [[0, 12.5], [190, 150], [560, 300], [1350, 1000], [3.402823e38, 1000]],
]

// Re-setting the screen to its current brightness makes CoreBrightness re-apply the logo curve.
let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
typealias DSGet = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
typealias DSSet = @convention(c) (UInt32, Float) -> Int32
func poke() {
    guard let ds = displayServices, let g = dlsym(ds, "DisplayServicesGetBrightness"), let s = dlsym(ds, "DisplayServicesSetBrightness") else { return }
    let display = CGMainDisplayID()
    var b: Float = 0
    guard unsafeBitCast(g, to: DSGet.self)(display, &b) == 0 else { return }
    _ = unsafeBitCast(s, to: DSSet.self)(display, b)
}

func setFlatLevel(_ nits: Double) {
    _ = set("LEPWMBrightnessNitsMapping", [[0, nits], [3.4e38, nits]] as NSArray)
    poke()
}

func restore() {
    let a = set("LEBacklightMode", NSNumber(value: 2))
    let f = set("LEPWMFactorFadeDuration", NSNumber(value: 0))
    var curves = true
    for (k, v) in defaultCurves { curves = set(k, v as NSArray) && curves }
    poke()
    print("restore: LEBacklightMode=2 -> \(a), fade=default -> \(f), Apple curves -> \(curves)")
    print("If the logo is still off: sudo defaults delete com.apple.CoreBrightness LEBacklightMode")
}

func number(_ s: String) -> NSNumber {
    if let i = Int(s) { return NSNumber(value: i) }
    return NSNumber(value: Double(s) ?? 0)
}

// MARK: - IOPMrootDomain clamshell sleep

func setClamshellSleepDisabled(_ disabled: Bool) {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != 0 else { print("no IOPMrootDomain"); return }
    defer { IOObjectRelease(service) }
    var connect: io_connect_t = 0
    var kr = IOServiceOpen(service, mach_task_self_, 0, &connect)
    print("IOServiceOpen -> \(kr) (\(String(cString: mach_error_string(kr))))")
    guard kr == KERN_SUCCESS else { return }
    defer { IOServiceClose(connect) }
    // kPMSetClamshellSleepState = 12 (xnu iokit/IOKit/pwr_mgt/IOPMLibDefs.h)
    var input: UInt64 = disabled ? 1 : 0
    kr = IOConnectCallScalarMethod(connect, 12, &input, 1, nil, nil)
    print("kPMSetClamshellSleepState(\(input)) -> \(kr) (\(String(cString: mach_error_string(kr))))")
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    for key in ["AppleClamshellCausesSleep", "AppleClamshellState", "SleepDisabled"] {
        let v = IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        print("  \(key) = \(v.map { "\($0)" } ?? "nil")")
    }
    IOObjectRelease(root)
}

// MARK: - Commands

var args = Array(CommandLine.arguments.dropFirst())
let cmd = args.isEmpty ? "state" : args.removeFirst()

signal(SIGINT) { _ in restore(); exit(130) }

switch cmd {
case "state":
    print("LEBacklightMode =", get("LEBacklightMode") ?? "nil" as AnyObject)
    print("LEPWMState =", pwmState())

case "get":
    for k in args { print("\(k) =", get(k).map { "\($0)" } ?? "nil") }

case "watch":
    sample(seconds: Double(args.first ?? "5") ?? 5)

case "set":
    guard args.count >= 2 else { print("set <key> <number>"); exit(2) }
    print("before:", fmt(pwmState()))
    let ok = set(args[0], number(args[1]))
    print("setProperty:\(args[1]) forKey:\(args[0]) -> \(ok)")
    sample(seconds: 2)

case "setjson":
    guard args.count >= 2, let data = args[1].data(using: .utf8),
          let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
        print("setjson <key> <json>"); exit(2)
    }
    print("before:", fmt(pwmState()))
    let ok = set(args[0], value as AnyObject)
    print("setProperty:\(args[1]) forKey:\(args[0]) -> \(ok)")
    print("readback \(args[0]) =", get(args[0]).map { "\($0)" } ?? "nil")
    sample(seconds: Double(args.count > 2 ? args[2] : "2") ?? 2)

case "setdisp":
    guard args.count >= 3, let id = UInt64(args[2].replacingOccurrences(of: "0x", with: ""), radix: args[2].hasPrefix("0x") ? 16 : 10) else {
        print("setdisp <key> <number> <id>"); exit(2)
    }
    let ok = setDispImp(client, setDispSel, number(args[1]), args[0] as NSString, id)
    print("setProperty:\(args[1]) withKey:\(args[0]) andDisplay:\(id) -> \(ok)")
    sample(seconds: 2)

case "square":
    guard args.count >= 5 else { print("square <key> <lo> <hi> <hz> <sec>"); exit(2) }
    let key = args[0], lo = number(args[1]), hi = number(args[2])
    let hz = Double(args[3]) ?? 2, total = Double(args[4]) ?? 4
    let half = 1 / hz / 2
    let start = Date()
    var high = false
    var nextFlip = 0.0
    while Date().timeIntervalSince(start) < total {
        let t = Date().timeIntervalSince(start)
        if t >= nextFlip {
            high.toggle()
            _ = set(key, high ? hi : lo)
            nextFlip += half
        }
        let s = pwmState()
        print(String(format: "%6.3fs target=%@ applied=%@ final=%@", t, (high ? hi : lo).stringValue, "\(s["AppliedNits"] ?? "-")", "\(s["FinalNits"] ?? "-")"))
        Thread.sleep(forTimeInterval: 0.025)
    }
    restore()

case "blink":
    // blink <count> <fadeSeconds> <onSeconds> <offSeconds>
    let count = Int(args.first ?? "3") ?? 3
    let fade = Double(args.count > 1 ? args[1] : "0.1") ?? 0.1
    let on = Double(args.count > 2 ? args[2] : "0.4") ?? 0.4
    let off = Double(args.count > 3 ? args[3] : "0.4") ?? 0.4
    print("fade \(fade)s ->", set("LEPWMFactorFadeDuration", NSNumber(value: fade)))
    for i in 1...count {
        _ = set("LEBacklightMode", NSNumber(value: 0)); Thread.sleep(forTimeInterval: off)
        _ = set("LEBacklightMode", NSNumber(value: 2)); Thread.sleep(forTimeInterval: on)
        print("blink \(i)")
    }
    restore()

case "level":
    // level <nits> [<nits> ...] [hold seconds = 2]: steady brightness via curve + same-value poke
    let hold = 2.0
    for a in args { if let n = Double(a) { print("level \(n) nits"); setFlatLevel(n); sample(seconds: hold, hz: 4) } }
    restore()

case "poke":
    poke(); print("poked")

case "clamshell":
    setClamshellSleepDisabled((args.first ?? "1") == "1")

case "restore":
    restore()

default:
    print("unknown command \(cmd)")
}
