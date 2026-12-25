import Foundation

@MainActor
enum LightingPolicyWiring {
    static func onChange(_ lighting: LightingController,
                         log: @escaping @MainActor (String) -> Void)
        -> @MainActor (LightingPolicyOutput, String) -> Void {
        { [lighting] output, reason in
            let delivered = lighting.setPolicyOutput(output)
            if delivered {
                log("підсвітка: \(output == .off ? "вимкнено" : "увімкнено") (\(reason))")
            } else {
                log("підсвітка: (\(reason)), пристрій не відповів")
            }
        }
    }
}
