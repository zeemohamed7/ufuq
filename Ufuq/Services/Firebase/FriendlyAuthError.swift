import FirebaseAuth
import Foundation

/// Turns raw Firebase sign-in errors into short messages a student can act on.
/// Errors from our own account checks already have friendly text and pass through.
enum FriendlyAuthError {
    static func message(for error: Error) -> String {
        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain else {
            if error is LocalizedError { return error.localizedDescription }
            return "We couldn't sign you in. Please try again."
        }
        switch nsError.code {
        case AuthErrorCode.invalidCredential.rawValue,
             AuthErrorCode.wrongPassword.rawValue,
             AuthErrorCode.userNotFound.rawValue,
             AuthErrorCode.invalidEmail.rawValue:
            // One message for all four, so the app never reveals which emails have accounts.
            return "Your email or password is incorrect. Check them and try again."
        case AuthErrorCode.userDisabled.rawValue:
            return "This account has been disabled. Contact your coordinator."
        case AuthErrorCode.tooManyRequests.rawValue:
            return "Too many attempts. Wait a few minutes and try again."
        case AuthErrorCode.networkError.rawValue:
            return "We can't reach the server. Check your internet connection and try again."
        case AuthErrorCode.requiresRecentLogin.rawValue,
             AuthErrorCode.userTokenExpired.rawValue:
            return "Your session has expired. Please sign in again."
        default:
            return "We couldn't sign you in. Please try again."
        }
    }
}
