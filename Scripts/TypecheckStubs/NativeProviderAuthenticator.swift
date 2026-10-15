// Type-check stand-in for Sources/Core/Auth/Provider/NativeProviderAuthenticator.swift, which
// imports GoogleSignIn. Keep the signatures equal to the real file.
import AuthenticationServices

@MainActor
struct NativeProviderAuthenticator {
    func googleCredential() async throws -> ProviderCredential { throw ProviderSignInError.unavailable }
    func appleCredential(from authorization: ASAuthorization) throws -> ProviderCredential {
        throw ProviderSignInError.unavailable
    }
}
