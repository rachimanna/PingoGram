import LocalAuthentication
import UIKit

/// Asks for Face ID, or the phone's passcode when Face ID does not recognise the face.
public enum PingoFaceID {
    public enum Answer {
        case allowed
        case refused
        /// The phone has no passcode, so nothing can be asked.
        case unavailable
    }

    public static func ask(_ reason: String, _ done: @escaping (Answer) -> Void) {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            done(.unavailable)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { allowed, _ in
            DispatchQueue.main.async { done(allowed ? .allowed : .refused) }
        }
    }
}
