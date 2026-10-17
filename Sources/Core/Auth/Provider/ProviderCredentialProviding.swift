import AuthenticationServices

/// Where a screen gets an Apple or Google credential: the providers' own sheets in a running app
/// (`NativeProviderCredentials`), a canned answer in a test. The app composes one per screen, so a
/// test never drives the Apple or Google UI.
@MainActor
protocol ProviderCredentialProviding: AnyObject {
    /// Apple's sheet; a cancel throws `CancellationError`.
    func appleCredential(requestedScopes: [ASAuthorization.Scope]) async throws -> ProviderCredential
    /// Google's sheet; a cancel throws `ProviderSignInError.cancelled`.
    func googleCredential() async throws -> ProviderCredential
}
