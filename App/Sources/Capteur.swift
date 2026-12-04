import Foundation
import IOKit.hid

/// Capteur d'angle de la charnière (MacBook Pro 2019+, MacBook Air M2+).
final class CapteurCharniere {
    private let manager: IOHIDManager  // gardé en vie : s'il est libéré, le capteur se ferme
    private let appareil: IOHIDDevice

    init?() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDOptionsType(kIOHIDOptionsTypeNone))
        // Capteur « lid angle » d'Apple : page d'usage Sensor (0x20), usage Orientation (0x8A)
        let critere: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC, kIOHIDProductIDKey: 0x8104,
            kIOHIDPrimaryUsagePageKey: 0x20, kIOHIDPrimaryUsageKey: 0x8A,
        ]
        IOHIDManagerSetDeviceMatching(manager, critere as CFDictionary)
        IOHIDManagerOpen(manager, IOHIDOptionsType(kIOHIDOptionsTypeNone))
        guard let appareils = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
              let a = appareils.first,
              IOHIDDeviceOpen(a, IOHIDOptionsType(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
        else { return nil }
        appareil = a
        if angle() == nil { return nil }
    }

    /// Angle en degrés (0 = fermé, ~180 = à plat), ou nil si la lecture échoue.
    func angle() -> Double? {
        var tampon = [UInt8](repeating: 0, count: 8)
        var longueur = CFIndex(tampon.count)
        let r = IOHIDDeviceGetReport(appareil, kIOHIDReportTypeFeature, 1, &tampon, &longueur)
        guard r == kIOReturnSuccess, longueur >= 3 else { return nil }
        return Double(UInt16(tampon[1]) | UInt16(tampon[2]) << 8)
    }
}
