import AuthenticationServices
import Foundation
import GoogleSignIn
import UIKit

@MainActor
struct NativeProviderAuthenticator {
    func googleCredential() async throws -> ProviderCredential {
        guard let presentingViewController = UIApplication.shared.providerPresentingViewController else {
            throw ProviderSignInError.unavailable
        }

        do {
            let result = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: presentingViewController
            )
            guard let token = result.user.idToken?.tokenString.nilIfBlank else {
                throw ProviderSignInError.tokenMissing
            }
            return .google(idToken: token)
        } catch let error as GIDSignInError where error.code == .canceled {
            throw ProviderSignInError.cancelled
        }
    }

    func appleCredential(from authorization: ASAuthorization) throws -> ProviderCredential {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let identityTokenData = credential.identityToken,
              let identityToken = String(data: identityTokenData, encoding: .utf8)?.nilIfBlank
        else {
            throw ProviderSignInError.tokenMissing
        }

        return .apple(
            identityToken: identityToken,
            fullName: credential.fullName.flatMap {
                PersonNameComponentsFormatter().string(from: $0).nilIfBlank
            }
        )
    }
}

private extension UIApplication {
    var providerPresentingViewController: UIViewController? {
        let root = connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: { $0.isKeyWindow })?
            .rootViewController

        var presented = root
        while let next = presented?.presentedViewController {
            presented = next
        }
        return presented
    }
}

private extension String {
    var nilIfBlank: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
