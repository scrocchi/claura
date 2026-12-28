import Foundation
import IOKit.ps

/// Whether the Mac should save energy: on battery or in Low Power Mode.
public enum Power {
    public static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }

    public static var saving: Bool { onBattery || ProcessInfo.processInfo.isLowPowerModeEnabled }
}

extension Atmosphere {
    /// Reactive gating while saving energy: the synthesizer stops between tasks.
    /// The stored mode is untouched and returns with the charger.
    public func adjustedForPower(_ saving: Bool) -> Self {
        guard saving, batterySaver ?? true, mode != "reactive" else { return self }
        var p = self
        p.mode = "reactive"
        return p
    }
}
