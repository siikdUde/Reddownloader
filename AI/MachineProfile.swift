import Foundation

/// What this machine can run: its chip and how much memory a local model can use.
nonisolated struct MachineProfile: Sendable {
    let chip: String
    let memoryGB: Double
    let cores: Int

    static let current = MachineProfile()

    private init() {
        memoryGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        cores = ProcessInfo.processInfo.activeProcessorCount
        chip = Self.sysctlString("machdep.cpu.brand_string") ?? Self.sysctlString("hw.model") ?? String(localized: "This device")
    }

    /// How much of the memory a model can comfortably take while the app and system keep running.
    /// Apple silicon shares memory between the CPU and GPU, so about two thirds is usable.
    var modelBudgetGB: Double {
        memoryGB * 0.65
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let text = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
        return text.isEmpty ? nil : text
    }
}
