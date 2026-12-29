import Foundation
import StoreKit
import Security
import AuthenticationServices
import SwiftUI

private struct CloudSession: Codable {
    let token: String
    let accountToken: UUID
}

private enum SessionKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Stride") + ".cloud",
         kSecAttrAccount as String: "session"]
    }
    static func load() -> CloudSession? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(CloudSession.self, from: data)
    }
    static func save(_ session: CloudSession) throws {
        let data = try JSONEncoder().encode(session)
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw URLError(.cannotCreateFile)
        }
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}

private struct EmptyMessage: Codable {}
private struct ChallengeResponse: Decodable { let nonce: String }
private struct AppleLogin: Encodable { let identityToken: String; let authorizationCode: String; let nonce: String }
private struct SyncRequest: Encodable { let transactionJWS: String; let archive: ActivityArchive }
private struct SyncResponse: Decodable { let archive: ActivityArchive }
private struct CloudResult: Decodable { let ok: Bool }

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Never forward fitness data or credentials to an unexpected URL.
        completionHandler(nil)
    }
}

private enum CloudAPI {
    static var baseURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "StrideCloudAPIURL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.host != "example.com", url.query == nil, url.fragment == nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    static func send<Body: Encodable, Response: Decodable>(
        _ path: String, method: String = "POST", body: Body, token: String? = nil
    ) async throws -> Response {
        guard let base = baseURL else { throw URLError(.unsupportedURL) }
        let url = path.split(separator: "/").reduce(base) { $0.appendingPathComponent(String($1)) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(body)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "StrideCloud", code: http.statusCode, userInfo: nil)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

@MainActor
final class MembershipStore: ObservableObject {
    @Published private(set) var products: [Product] = []
    @Published private(set) var isPremium = false
    @Published private(set) var loading = false
    @Published private(set) var purchasing = false
    @Published private(set) var message: String?
    @Published private(set) var signInNonce: String?
    @Published private(set) var isSignedIn = false
    @Published private(set) var cloudEnabled = false
    @Published private(set) var syncing = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var syncMessage = "Cloud backup is off."

    private var session: CloudSession?
    private var verifiedJWS: String?
    private var entitlementAccount: UUID?
    private var watcher: Task<Void, Never>?
    private var queuedSync: Task<Void, Never>?
    private var syncAgain = false
    private weak var store: WorkoutStore?

    let monthlyID = Bundle.main.object(forInfoDictionaryKey: "StrideMonthlyProductID") as? String ?? ""
    let annualID = Bundle.main.object(forInfoDictionaryKey: "StrideAnnualProductID") as? String ?? ""
    var productIDs: [String] { [monthlyID, annualID].filter { !$0.isEmpty } }
    private func policyURL(_ key: String) -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
    var privacyURL: URL? { policyURL("StridePrivacyPolicyURL") }
    var termsURL: URL? { policyURL("StrideTermsURL") }
    var configured: Bool { CloudAPI.baseURL != nil && !productIDs.isEmpty && privacyURL != nil && termsURL != nil }
    var cloudReady: Bool {
        configured && isPremium && session != nil && entitlementAccount == session?.accountToken
    }
    var cloudActive: Bool { cloudReady && cloudEnabled }
    var storageLabel: String {
        if cloudActive { return syncing ? "Syncing with cloud…" : "Device + cloud" }
        return "Stored on this iPhone"
    }

    private let consentKey = "stride.cloudConsentAccount"
    private let ownerKey = "stride.archiveOwnerAccount"

    init() {
        session = SessionKeychain.load()
        isSignedIn = session != nil
        if let account = session?.accountToken.uuidString {
            cloudEnabled = UserDefaults.standard.string(forKey: consentKey) == account
        }
    }

    func start(store: WorkoutStore) {
        self.store = store
        guard watcher == nil else { return }
        watcher = Task { [weak self] in
            await self?.refreshEntitlements()
            self?.scheduleSync()
            for await update in StoreKit.Transaction.updates {
                guard let self, !Task.isCancelled else { return }
                if case .verified(let transaction) = update,
                   self.productIDs.contains(transaction.productID) {
                    await transaction.finish()
                    await self.refreshEntitlements()
                    self.scheduleSync()
                }
            }
        }
    }

    func refreshEntitlements() async {
        var active: (StoreKit.Transaction, String)?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let tx) = result, productIDs.contains(tx.productID),
                  tx.revocationDate == nil, !tx.isUpgraded else { continue }
            if active == nil || tx.appAccountToken == session?.accountToken {
                active = (tx, result.jwsRepresentation)
            }
        }
        isPremium = active != nil
        entitlementAccount = active?.0.appAccountToken
        verifiedJWS = active?.1
        if !cloudReady && cloudEnabled { syncMessage = "Cloud sync paused. Check the subscription and cloud account." }
    }

    func loadProducts() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        // A production offer must not be sold before its cloud service is configured.
        guard configured else {
            message = "Premium is not available in this build until the secure cloud service is configured."
            return
        }
        do {
            let available = try await Product.products(for: productIDs)
            products = available.filter { $0.type == .autoRenewable }
            message = products.isEmpty ? "No subscription products are available yet." : nil
        } catch { message = "Couldn't load App Store subscriptions. Try again." }
    }

    func prepareSignIn() async {
        guard configured else { message = "Cloud service is not configured."; return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let result: ChallengeResponse = try await CloudAPI.send("v1/auth/challenge", body: EmptyMessage())
            signInNonce = result.nonce
            message = nil
        } catch { message = "Could not prepare sign-in. Check your connection." }
    }

    func completeSignIn(_ result: Result<ASAuthorization, Error>) async {
        guard let nonce = signInNonce else { return }
        signInNonce = nil
        switch result {
        case .failure:
            message = "Sign-in was not completed."
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8),
                  let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8) else {
                message = "Apple sign-in credentials were unavailable."
                return
            }
            loading = true
            defer { loading = false }
            do {
                let login: CloudSession = try await CloudAPI.send("v1/auth/apple", body: AppleLogin(identityToken: token, authorizationCode: code, nonce: nonce))
                try SessionKeychain.save(login)
                session = login
                isSignedIn = true
                cloudEnabled = UserDefaults.standard.string(forKey: consentKey) == login.accountToken.uuidString
                message = nil
                await refreshEntitlements()
                scheduleSync()
            } catch { message = "Could not sign in to your cloud account. Please retry." }
        }
    }

    func buy(_ product: Product) async {
        guard configured, let account = session?.accountToken,
              productIDs.contains(product.id), !purchasing else { return }
        purchasing = true
        defer { purchasing = false }
        message = nil
        do {
            switch try await product.purchase(options: [.appAccountToken(account)]) {
            case .success(let result):
                guard case .verified(let transaction) = result else {
                    message = "Purchase verification failed. Use Restore Purchases to retry."
                    return
                }
                await transaction.finish()
                await refreshEntitlements()
                if isPremium { message = "Plus is active. Enable cloud backup when you're ready." }
            case .pending: message = "Purchase approval is pending."
            case .userCancelled: break
            @unknown default: message = "Purchase status is unavailable."
            }
        } catch { message = "Purchase could not be completed." }
    }

    func restore() async {
        guard !purchasing else { return }
        purchasing = true
        defer { purchasing = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            message = isPremium ? "Premium subscription restored." : "No active Premium subscription found."
        } catch { message = "Could not restore purchases. Please try again." }
    }

    func enableCloud() {
        guard cloudReady, let account = session?.accountToken.uuidString, store?.canSync == true else {
            syncMessage = "Sign in with the account linked to your active subscription."
            return
        }
        if let owner = UserDefaults.standard.string(forKey: ownerKey), owner != account {
            syncMessage = "This archive belongs to another cloud account. To protect that data, sync has not been enabled."
            return
        }
        UserDefaults.standard.set(account, forKey: ownerKey)
        UserDefaults.standard.set(account, forKey: consentKey)
        cloudEnabled = true
        syncMessage = "Cloud backup enabled. Waiting to sync."
        scheduleSync(immediate: true)
    }

    func disableCloud() {
        UserDefaults.standard.removeObject(forKey: consentKey)
        cloudEnabled = false
        queuedSync?.cancel()
        syncAgain = false
        syncMessage = "Future uploads are off. Existing cloud data is retained."
    }

    func scheduleSync(immediate: Bool = false) {
        guard cloudActive else { return }
        if syncing { syncAgain = true; return }
        queuedSync?.cancel()
        queuedSync = Task { [weak self] in
            if !immediate {
                do { try await Task.sleep(nanoseconds: 8_000_000_000) } catch { return }
            }
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard cloudActive, let store, store.canSync, let session, !syncing else { return }
        syncing = true
        syncAgain = false
        syncMessage = "Synchronizing your activity…"
        defer { syncing = false }
        await refreshEntitlements()
        guard cloudActive, let jws = verifiedJWS, !Task.isCancelled else { return }
        let revision = store.revision
        do {
            let response: SyncResponse = try await CloudAPI.send("v1/cloud/sync",
                body: SyncRequest(transactionJWS: jws, archive: store.archive), token: session.token)
            guard cloudActive, self.session?.accountToken == session.accountToken else { return }
            guard store.applyCloudArchive(response.archive) else {
                syncMessage = "Cloud data received but local save failed. Retry when storage is available."
                return
            }
            lastSync = Date()
            syncMessage = "Activity backed up successfully."
            if store.revision != revision || syncAgain {
                // Schedule after the current task releases the syncing flag.
                Task { @MainActor [weak self] in self?.scheduleSync() }
            }
        } catch {
            if cloudActive {
                let code = (error as NSError)
                if code.domain == "StrideCloud", code.code == 401 {
                    syncMessage = "Your cloud session expired. Sign out and sign in again. Your activity remains local."
                } else if code.domain == "StrideCloud", code.code == 403 {
                    syncMessage = "Cloud subscription verification failed. Check your subscription and linked account."
                } else if code.domain == "StrideCloud", code.code == 413 {
                    syncMessage = "Cloud archive limit reached. Your activity remains saved locally."
                } else {
                    syncMessage = "Sync unavailable. Your activity remains saved locally. Try again."
                }
            }
        }
    }

    func signOut() async {
        disableCloud()
        let old = session
        session = nil
        isSignedIn = false
        SessionKeychain.clear()
        if let old {
            let _: CloudResult? = try? await CloudAPI.send("v1/auth/logout", body: EmptyMessage(), token: old.token)
        }
    }

    func deleteCloudAccount() async {
        guard let session, !syncing else { return }
        disableCloud()
        do {
            let _: CloudResult = try await CloudAPI.send("v1/cloud/account", method: "DELETE", body: EmptyMessage(), token: session.token)
            SessionKeychain.clear()
            self.session = nil
            isSignedIn = false
            UserDefaults.standard.removeObject(forKey: ownerKey)
            lastSync = nil
            syncMessage = "Cloud account and its archive deleted. Local activity was kept."
        } catch { syncMessage = "Cloud account deletion failed. Please retry or contact support." }
    }

    /// Group sharing is separate from archive backup; only the explicit command
    /// (nickname, invite code, or a weekly total) is transmitted.
    func groupCommand(_ command: GroupCommand) async throws -> GroupResponse {
        guard let session, configured else { throw URLError(.userAuthenticationRequired) }
        var outgoing = command
        if ["create", "join", "board", "publish", "invite"].contains(command.action) {
            await refreshEntitlements()
            guard cloudReady, let jws = verifiedJWS else { throw URLError(.userAuthenticationRequired) }
            outgoing.transactionJWS = jws
        }
        let result: GroupResponse = try await CloudAPI.send("v1/groups/action", body: outgoing, token: session.token)
        guard self.session?.accountToken == session.accountToken else { throw URLError(.userAuthenticationRequired) }
        return result
    }

    func billingPeriod(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return "subscription" }
        let name: String
        switch period.unit {
        case .day: name = "day"
        case .week: name = "week"
        case .month: name = "month"
        case .year: name = "year"
        @unknown default: name = "period"
        }
        return period.value == 1 ? name : "\(period.value) \(name)s"
    }
}
