/// Category occupies bits 11 and 12 of the control word. The high half is the trigger serial.
enum AgentCue: UInt32, CaseIterable {
    case complete, input, permission

    var bits: UInt32 { rawValue << 11 }

    func settings(_ config: Atmosphere) -> (voice: String, level: Double) {
        switch self {
        case .complete: (config.stopVoice, config.stopLevel)
        case .input: (config.inputVoice, config.inputLevel)
        case .permission: (config.permissionVoice, config.permissionLevel)
        }
    }
}
