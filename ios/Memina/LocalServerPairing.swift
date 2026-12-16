import Foundation
import Observation
import Security

@MainActor @Observable
final class LocalServerPairing {
    private(set) var baseURLText: String
    private var storedToken: String
    var token: String {
        if baseURLText.isEmpty, tokenReadState != .ready {
            loadToken(preserveExistingError: tokenReadState == .deferred)
        }
        return storedToken
    }
    /// The last time this iPhone reached the paired server with its token.
    private(set) var lastSuccessfulCheck: Date?
    var errorMessage: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let inMemory: Bool
    @ObservationIgnored private let session: URLSession?
    @ObservationIgnored private let keychain: PairingKeychain
    private enum TokenReadState { case deferred, retry, ready }
    @ObservationIgnored private var tokenReadState: TokenReadState = .ready
    private struct Credentials {
        let url: URL
        let token: String
    }

    private struct ResolvedPairing {
        let address: String
        let token: String
        let credentials: Credentials?
        var client: LocalAudioClient?
    }

    @ObservationIgnored private var resolvedPairing: ResolvedPairing?
    private static let addressKey = "band.local-audio.base-url"
    private static let checkKey = "band.local-audio.last-check"

    /// inMemory avoids both UserDefaults writes and all Keychain access for previews and tests
    init(defaults: UserDefaults = .standard, inMemory: Bool = false, baseURLText: String = "",
         token: String = "", session: URLSession? = nil, keychainAccount: String? = nil) {
        self.defaults = defaults
        self.inMemory = inMemory
        self.session = session
        keychain = PairingKeychain(account: keychainAccount ?? "server-token")
        if inMemory {
            self.baseURLText = baseURLText
            storedToken = token
        } else {
            self.baseURLText = defaults.string(forKey: Self.addressKey) ?? ""
            lastSuccessfulCheck = defaults.object(forKey: Self.checkKey) as? Date
            storedToken = ""
            if self.baseURLText.isEmpty {
                // Without an address the token can only be used when setting up the connection.
                tokenReadState = .deferred
            } else {
                loadToken()
            }
        }
    }

    var isConfigured: Bool { resolvePairing()?.credentials != nil }

    var client: LocalAudioClient? {
        guard var pairing = resolvePairing(), let credentials = pairing.credentials else { return nil }
        if let client = pairing.client { return client }
        let client = LocalAudioClient(baseURL: credentials.url, token: credentials.token, session: session ?? .shared)
        pairing.client = client
        resolvedPairing = pairing
        return client
    }

    private func resolvePairing() -> ResolvedPairing? {
        let address = baseURLText
        guard !address.isEmpty else { return nil }
        reloadTokenIfNeeded()
        let token = storedToken
        if let resolvedPairing, resolvedPairing.address == address, resolvedPairing.token == token {
            return resolvedPairing
        }
        let credentials: Credentials?
        if let url = try? LocalAudioClient.validatedBaseURL(address),
           let credential = try? LocalAudioClient.validatedToken(token) {
            credentials = Credentials(url: url, token: credential)
        } else {
            credentials = nil
        }
        let pairing = ResolvedPairing(address: address, token: token, credentials: credentials)
        resolvedPairing = pairing
        return pairing
    }

    /// Retry an unreadable token after unlock, or explicitly load a deferred one.
    func reloadTokenIfNeeded() {
        guard tokenReadState != .ready, !inMemory else { return }
        loadToken()
    }

    private func loadToken(preserveExistingError: Bool = false) {
        let canUpdateError = !preserveExistingError || errorMessage == nil
        do {
            let stored = try keychain.load() ?? ""
            tokenReadState = .ready
            if storedToken != stored {
                resolvedPairing = nil
                storedToken = stored
            }
            if canUpdateError, errorMessage != nil { errorMessage = nil }
        } catch {
            tokenReadState = .retry
            // Views read the token while drawing; an unchanged message must not redraw them again.
            let message = error.localizedDescription
            if canUpdateError, errorMessage != message { errorMessage = message }
        }
    }

    func save(baseURLText: String, token: String) throws {
        do {
            let url = try LocalAudioClient.validatedBaseURL(baseURLText)
            let credential = try LocalAudioClient.validatedToken(token)
            if !inMemory {
                // A failed secure write must not pair a new address with an old credential
                try keychain.save(credential)
                defaults.set(url.absoluteString, forKey: Self.addressKey)
            }
            resolvedPairing = nil
            self.baseURLText = url.absoluteString
            storedToken = credential
            tokenReadState = .ready
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }

    func recordSuccessfulCheck(at date: Date = .now) {
        lastSuccessfulCheck = date
        if !inMemory { defaults.set(date, forKey: Self.checkKey) }
    }
}

@MainActor
private struct PairingKeychain {
    private static let service = "band.local-audio-pairing"
    let account: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: false]
    }

    func load() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else {
            throw PairingStorageError.read
        }
        return token
    }

    func save(_ token: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.merge(attributes) { _, new in new }
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw PairingStorageError.write }
        } else if status != errSecSuccess {
            throw PairingStorageError.write
        }
    }
}

nonisolated private enum PairingStorageError: Error, LocalizedError {
    case read, write

    var errorDescription: String? {
        switch self {
        case .read: String(memina: "The saved pairing token could not be read, unlock this device and enter the token again")
        case .write: String(memina: "The pairing token could not be saved securely, unlock this device and try again")
        }
    }
}
