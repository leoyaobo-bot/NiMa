import Foundation
import IOKit.pwr_mgt
import Observation

@Observable
final class KeepAwake {
    private var assertions: [IOPMAssertionID] = []
    var isActive: Bool { !assertions.isEmpty }

    func setEnabled(_ enabled: Bool) throws {
        guard enabled else {
            try release()
            return
        }
        guard !isActive else { return }

        let types = [
            kIOPMAssertionTypePreventUserIdleSystemSleep,
            kIOPMAssertionTypePreventUserIdleDisplaySleep
        ]
        for type in types {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "NiuMa: Keep Awake" as CFString, &id
            )
            guard result == kIOReturnSuccess else {
                try release()
                throw PowerError(code: result)
            }
            assertions.append(id)
        }
    }

    private func release() throws {
        var firstFailure: IOReturn?
        assertions = assertions.filter { id in
            let result = IOPMAssertionRelease(id)
            guard result != kIOReturnSuccess else { return false }
            firstFailure = firstFailure ?? result
            return true
        }
        if let firstFailure { throw PowerError(code: firstFailure) }
    }
}

private struct PowerError: LocalizedError {
    let code: IOReturn
    var errorDescription: String? {
        L10n.text("无法切换防止休眠。系统错误代码：%d。", code)
    }
}
