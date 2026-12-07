import Darwin
import Foundation

public protocol SystemInspecting: Sendable {
    func inspectSystem() -> SystemStatus
}

public struct SystemInspector: SystemInspecting {
    public init() {}

    public func inspectSystem() -> SystemStatus {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let versionText =
            "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        let isSupported =
            osVersion.majorVersion > 14
            || (osVersion.majorVersion == 14 && osVersion.minorVersion >= 6)

        #if arch(arm64)
            let isAppleSilicon = true
        #else
            let isAppleSilicon = false
        #endif

        let rosettaRuntimeExists = FileManager.default.fileExists(
            atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime"
        )

        return SystemStatus(
            isAppleSilicon: isAppleSilicon,
            macOSVersion: versionText,
            isMacOSSupported: isSupported,
            isRosettaInstalled: !isAppleSilicon || rosettaRuntimeExists,
            isVirtualMachine: Self.isRunningInVirtualMachine()
        )
    }

    private static func isRunningInVirtualMachine() -> Bool {
        var vmmPresent: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let status = sysctlbyname("kern.hv_vmm_present", &vmmPresent, &size, nil, 0)
        return status == 0 && vmmPresent == 1
    }
}
