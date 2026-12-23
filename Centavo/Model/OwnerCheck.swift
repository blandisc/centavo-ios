import CentavoCore
import LocalAuthentication

/// «Is this the owner?»: Face ID or Touch ID, or the phone's passcode when they fail. Used by
/// the backup's restore and «Cambiar contraseña» (2026-11-02 audit).
///
/// A phone with no passcode at all has nothing to check against: it passes, as the phone
/// itself does (2026-10-31).
enum OwnerCheck {
    @MainActor
    static func confirm(reason: String, context: LAContext = LAContext()) async -> Bool {
        var problem: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) else {
            return problem?.code == LAError.passcodeNotSet.rawValue
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

}
