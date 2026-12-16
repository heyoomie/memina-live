import AVFoundation
import CryptoKit
import Darwin
import Foundation

nonisolated struct EnrollmentScript: Sendable, Codable {
    let language: String
    let recommendedSeconds: Int
    let minimumSpeechSeconds: Int
    let instructions: String
    let paragraphs: [String]
    let note: String

    enum CodingKeys: String, CodingKey {
        case language, instructions, paragraphs, note
        case recommendedSeconds = "recommended_seconds"
        case minimumSpeechSeconds = "minimum_speech_seconds"
    }
}

nonisolated struct ServerVoiceProfile: Sendable, Codable {
    let id: UUID
    let personID: UUID
    let name: String
    let modelID: String
    let sampleCount: Int
    let speechSeconds: Double

    enum CodingKeys: String, CodingKey {
        case id, name
        case personID = "person_id"
        case modelID = "model_id"
        case sampleCount = "sample_count"
        case speechSeconds = "speech_seconds"
    }
}

nonisolated struct EnrollmentJob: Sendable, Codable {
    let id: UUID
    let status: String
    let stage: String
    let profile: ServerVoiceProfile?
    let error: ServerJobError?

    enum CodingKeys: String, CodingKey {
        case id, status, stage, profile, error
    }
}

nonisolated struct ServerJobError: Sendable, Codable, Equatable {
    let code: String
    let message: String

    enum CodingKeys: String, CodingKey {
        case code, message
    }
}

nonisolated enum LocalAudioClientError: Error, LocalizedError, Sendable {
    case invalidURL
    case insecureHost
    case invalidToken
    case invalidName
    case unreadableAudio
    case emptyAudio
    case audioTooLarge
    case talkTooLarge
    case audioTooLong
    case conversationTooLong
    case invalidResponse
    case profileDeletionUnavailable
    case responseTooLarge
    case redirect
    case transport(URLError.Code)
    case http(status: Int, detail: String?)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return String(memina: "Enter the server address with http or https and a valid host, without credentials, a query or a fragment")
        case .insecureHost:
            return String(memina: "Use a local network address for http or use https")
        case .invalidToken:
            return String(memina: "Enter the pairing token provided by the server")
        case .invalidName:
            return String(memina: "Enter a name with 1 to 80 characters")
        case .unreadableAudio:
            return String(memina: "The recording could not be read, record a new sample")
        case .emptyAudio:
            return String(memina: "The recording is empty, record a new sample")
        case .talkTooLarge:
            return String(memina: "This talk is too large to send\nRecord talks up to 30 minutes")
        case .audioTooLarge:
            return String(memina: "The voice sample is too large, record a sample under 20 MiB")
        case .audioTooLong:
            return String(memina: "Record a voice sample no longer than 2 minutes")
        case .conversationTooLong:
            return String(memina: "Record a conversation no longer than 30 minutes")
        case .invalidResponse:
            return String(memina: "Unexpected response, check the server version")
        case .profileDeletionUnavailable:
            return String(memina: "Update the server before deleting a saved voice")
        case .responseTooLarge:
            return String(memina: "The server returned too much data")
        case .redirect:
            return String(memina: "The server redirected this request, check the saved server address")
        case .transport(let code):
            return switch code {
            case .timedOut:
                String(memina: "The server did not respond in time, check the connection and try again")
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                String(memina: "Cannot reach the server, check the address and your network connection")
            case .appTransportSecurityRequiresSecureConnection:
                String(memina: "The connection was blocked, check the local network address and app network settings")
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot:
                String(memina: "The secure connection could not be verified, check the server certificate")
            default:
                String(memina: "Connection failed, check the server and try again")
            }
        case .http(let status, let detail):
            if let detail, !detail.isEmpty { return detail }
            return switch status {
            case 401: String(memina: "Pairing was rejected, check the server’s pairing token")
            case 413: String(memina: "The audio upload is too large, record a shorter sample")
            case 422: String(memina: "The server could not accept this sample, check the recording and person name")
            case 429: String(memina: "The server queue is full, try again shortly")
            case 503: String(memina: "Speech models are not ready on the server")
            case 404: String(memina: "The recording job could not be found on this server")
            case 409: String(memina: "This upload ID was already used for different audio or settings, start a new sample")
            default: String(memina: "The server could not complete this request, try again later")
            }
        }
    }
}

/// This client sends only explicit calls and never retries an upload automatically
nonisolated struct LocalAudioClient: Sendable {
    static let maximumAudioBytes = 20 * 1024 * 1024
    /// Band talks are 16 kHz 16-bit WAV (32 kB/s), so 30 minutes need about 58 MB; the server accepts 150 MB.
    static let maximumConversationBytes = 64 * 1024 * 1024
    static let maximumResponseBytes = 2 * 1024 * 1024
    static let maximumStreamBytes = 16 * 1024 * 1024
    static let maximumEnrollmentSeconds: Double = 120
    static let maximumConversationSeconds: Double = 1800

    private let baseURL: URL
    private let token: String
    private let session: URLSession

    // Random pairing credentials identify a server across local IP changes.
    // Only this digest is persisted with a voice, never the credential itself.
    let serverIdentity: String
    private static let hexadecimalDigits = Array("0123456789abcdef".utf8)

    private static func identity(for token: String) -> String {
        let digest = SHA256.hash(data: Data(token.utf8))
        var bytes: [UInt8] = []
        bytes.reserveCapacity(SHA256.Digest.byteCount * 2)
        for byte in digest {
            bytes.append(hexadecimalDigits[Int(byte >> 4)])
            bytes.append(hexadecimalDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    func usesServer(_ address: String) -> Bool {
        (try? Self.validatedBaseURL(address)) == baseURL
    }

    private static let ephemeralSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 120
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    init(baseURL: URL, token: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = credential
        serverIdentity = Self.identity(for: credential)
        // Keep the injectable URLSession API without using shared credentials or caches
        self.session = session === URLSession.shared ? Self.ephemeralSession : session
    }

    func enrollmentScript() async throws -> EnrollmentScript {
        let request = try request(path: "v1/enrollment-script", authenticated: false)
        return try await perform(request)
    }

    /// Reading the audio and building the multipart body run off the main actor.
    @concurrent
    func enroll(fileURL: URL, name: String, personID: UUID, requestID: UUID) async throws -> EnrollmentJob {
        var request = try request(path: "v1/voice-profiles", authenticated: true)
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty, normalizedName.count <= 80 else { throw LocalAudioClientError.invalidName }
        try Task.checkCancellation()
        let audio = try await enrollmentAudio(at: fileURL)
        let boundary = "band-" + UUID().uuidString
        let body = Self.multipart(audio: audio, fileExtension: fileURL.pathExtension, name: normalizedName,
                                  personID: personID, requestID: requestID, boundary: boundary)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        request.httpBody = body
        return try await perform(request)
    }

    func job(id: UUID) async throws -> EnrollmentJob {
        try await perform(request(path: "v1/jobs/\(id.uuidString.lowercased())", authenticated: true))
    }

    /// A talk can be tens of megabytes; reading it and building the body run off the main actor.
    @concurrent
    func transcribe(fileURL: URL, requestID: UUID, recordedAt: Date? = nil, timeZoneID: String? = nil) async throws -> TranscriptionJob {
        var request = try request(path: "v1/transcriptions", authenticated: true)
        let audio = try await enrollmentAudio(at: fileURL, conversation: true)
        let boundary = "band-" + UUID().uuidString
        var fields = [("client_request_id", requestID.uuidString.lowercased()), ("language", "ru")]
        if let recordedAt {
            guard recordedAt.timeIntervalSince1970.isFinite else { throw LocalAudioClientError.invalidResponse }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions.insert(.withFractionalSeconds)
            fields.append(("recorded_at", formatter.string(from: recordedAt)))
        }
        if let timeZoneID {
            guard TimeZone(identifier: timeZoneID) != nil else { throw LocalAudioClientError.invalidResponse }
            fields.append(("time_zone", timeZoneID))
        }
        let body = Self.multipart(audio: audio, fileExtension: fileURL.pathExtension, fields: fields, boundary: boundary)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await perform(request)
    }

    func transcriptionJob(id: UUID) async throws -> TranscriptionJob {
        try await perform(request(path: "v1/transcriptions/\(id.uuidString.lowercased())", authenticated: true))
    }

    func analyzeTranscription(id: UUID, refresh: Bool = false) async throws -> TranscriptionJob {
        var call = try request(path: "v1/transcriptions/\(id.uuidString.lowercased())/analyze", authenticated: true)
        if refresh {
            var components = URLComponents(url: call.url!, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "refresh", value: "true")]
            call.url = components.url
        }
        call.httpMethod = "POST"
        return try await perform(call)
    }

    func summarizeTranscription(id: UUID) async throws -> TranscriptionJob {
        var call = try request(path: "v1/transcriptions/\(id.uuidString.lowercased())/summarize", authenticated: true)
        call.httpMethod = "POST"
        return try await perform(call)
    }

    func voiceProfiles() async throws -> [ServerVoiceProfile] {
        let response: ProfilesResponse = try await perform(request(path: "v1/voice-profiles", authenticated: true))
        return response.profiles
    }

    func deleteVoiceProfiles(personID: UUID, profileIDs: [UUID]) async throws {
        struct Payload: Encodable { let profile_ids: [String] }
        struct Receipt: Decodable { let deleted: Bool; let person_id: UUID }
        var call = try request(path: "v1/people/\(personID.uuidString.lowercased())/voice-profiles", authenticated: true)
        call.httpMethod = "DELETE"
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.httpBody = try JSONEncoder().encode(Payload(profile_ids: profileIDs.map { $0.uuidString.lowercased() }))
        let receipt: Receipt
        do {
            receipt = try await perform(call)
        } catch LocalAudioClientError.http(status: 404, detail: _) {
            throw LocalAudioClientError.profileDeletionUnavailable
        }
        guard receipt.deleted, receipt.person_id == personID else { throw LocalAudioClientError.invalidResponse }
    }

    func personalAgentRespond(_ payload: PersonalAgentRequest) async throws -> PersonalAgentResponse {
        var call = try request(path: "v1/agent/respond", authenticated: true)
        call.httpMethod = "POST"
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.httpBody = try JSONEncoder().encode(payload)
        return try await perform(call)
    }

    /// The reply as Claude writes it: each `delta` carries the text so far, then `done` brings the
    /// checked reply. A server without the stream route answers 404, and the plain route answers instead.
    func personalAgentStream(_ payload: PersonalAgentRequest,
                             onText: @escaping @Sendable (String) async -> Void) async throws -> PersonalAgentResponse {
        var call = try request(path: "v1/agent/respond/stream", authenticated: true)
        call.httpMethod = "POST"
        // Thinking longer can stay silent for a while; the server sends a keep-alive every 15 seconds.
        call.timeoutInterval = 120
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        call.httpBody = try JSONEncoder().encode(payload)
        do {
            return try await performStream(call, onText: onText)
        } catch LocalAudioClientError.http(status: 404, detail: _) {
            return try await personalAgentRespond(payload)
        }
    }

    func personalAgentUsage() async throws -> PersonalAgentUsage {
        try await perform(try request(path: "v1/agent/usage", authenticated: true))
    }

    static func validatedBaseURL(_ text: String) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.port.map({ (1...65535).contains($0) }) ?? true,
              !host.contains("%"), !host.contains(where: { $0.isWhitespace }),
              let url = components.url else {
            throw LocalAudioClientError.invalidURL
        }
        if scheme == "http", !isLocalHost(host) { throw LocalAudioClientError.insecureHost }
        return url
    }

    static func validatedToken(_ text: String) throws -> String {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (16...4096).contains(token.utf8.count),
              token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw LocalAudioClientError.invalidToken
        }
        return token
    }

    private static func isLocalHost(_ value: String) -> Bool {
        let host = value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count > 1, labels.last == "local",
           labels.allSatisfy({ label in
               !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                   && label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
           }) { return true }

        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            return isPrivateIPv4(UInt32(bigEndian: ipv4.s_addr))
        }
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            let bytes = withUnsafeBytes(of: &ipv6) { Array($0) }
            if bytes.prefix(15).allSatisfy({ $0 == 0 }), bytes[15] == 1 { return true }
            if bytes[0] & 0xfe == 0xfc { return true }
            if bytes[0] == 0xfe, bytes[1] & 0xc0 == 0x80 { return true }
            if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff {
                let address = bytes.suffix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                return isPrivateIPv4(address)
            }
        }
        return false
    }

    private static func isPrivateIPv4(_ address: UInt32) -> Bool {
        let first = address >> 24
        let second = (address >> 16) & 255
        return first == 10 || first == 127 || (first == 172 && (16...31).contains(second))
            || (first == 192 && second == 168) || (first == 169 && second == 254)
    }

    /// Technical iPhone events for the server log viewer.
    func sendClientEvents(_ batch: ClientEventBatch) async throws -> ClientEventReceipt {
        var call = try request(path: "v1/client-events", authenticated: true)
        call.httpMethod = "POST"
        call.timeoutInterval = 20
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.httpBody = try JSONEncoder().encode(batch)
        return try await perform(call)
    }

    private func request(path: String, authenticated: Bool) throws -> URLRequest {
        let base = try Self.validatedBaseURL(baseURL.absoluteString)
        var request = URLRequest(url: base.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated {
            request.setValue("Bearer \(try Self.validatedToken(token))", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    @concurrent
    private func enrollmentAudio(at url: URL, conversation: Bool = false) async throws -> Data {
        guard url.isFileURL else { throw LocalAudioClientError.unreadableAudio }
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize else { throw LocalAudioClientError.unreadableAudio }
            guard size > 0 else { throw LocalAudioClientError.emptyAudio }
            let limit = conversation ? Self.maximumConversationBytes : Self.maximumAudioBytes
            let tooLarge: LocalAudioClientError = conversation ? .talkTooLarge : .audioTooLarge
            guard size <= limit else { throw tooLarge }
            let duration = try await AVURLAsset(url: url).load(.duration).seconds
            guard duration.isFinite, duration > 0 else { throw LocalAudioClientError.unreadableAudio }
            guard duration <= (conversation ? Self.maximumConversationSeconds : Self.maximumEnrollmentSeconds) else {
                throw conversation ? LocalAudioClientError.conversationTooLong : LocalAudioClientError.audioTooLong
            }
            try Task.checkCancellation()
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            // Bound the read again in case a file changes after metadata validation
            let data = try handle.read(upToCount: limit + 1) ?? Data()
            guard !data.isEmpty else { throw LocalAudioClientError.emptyAudio }
            guard data.count <= limit else { throw tooLarge }
            return data
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as LocalAudioClientError {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw LocalAudioClientError.unreadableAudio
        }
    }

    private static func multipart(audio: Data, fileExtension: String, name: String, personID: UUID,
                                  requestID: UUID, boundary: String) -> Data {
        multipart(audio: audio, fileExtension: fileExtension,
                  fields: [("name", name), ("person_id", personID.uuidString.lowercased()), ("client_request_id", requestID.uuidString.lowercased())], boundary: boundary)
    }

    private static func multipart(audio: Data, fileExtension: String, fields: [(String, String)], boundary: String) -> Data {
        var body = Data()
        func append(_ text: String) { body.append(contentsOf: text.utf8) }
        for (field, value) in fields {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"\r\n\r\n\(value)\r\n")
        }
        let isWave = ["wav", "wave"].contains(fileExtension.lowercased())
        let isM4A = fileExtension.lowercased() == "m4a"
        let suffix = isWave ? "wav" : isM4A ? "m4a" : "audio"
        let contentType = isWave ? "audio/wav" : isM4A ? "audio/mp4" : "application/octet-stream"
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"voice-sample.\(suffix)\"\r\n")
        append("Content-Type: \(contentType)\r\n\r\n")
        body.append(audio)
        append("\r\n--\(boundary)--\r\n")
        return body
    }

    /// The response byte loop and JSON decoding run off the main actor for every request.
    @concurrent
    private func perform<Result: Decodable & Sendable>(_ request: URLRequest) async throws -> Result {
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(for: request, delegate: LocalAudioRequestDelegate())
            guard let response = response as? HTTPURLResponse else {
                bytes.task.cancel()
                throw LocalAudioClientError.invalidResponse
            }
            guard !(300...399).contains(response.statusCode) else {
                bytes.task.cancel()
                throw LocalAudioClientError.redirect
            }
            guard response.expectedContentLength <= Int64(Self.maximumResponseBytes) else {
                bytes.task.cancel()
                throw LocalAudioClientError.responseTooLarge
            }
            var data = Data()
            for try await byte in bytes {
                guard data.count < Self.maximumResponseBytes else {
                    bytes.task.cancel()
                    throw LocalAudioClientError.responseTooLarge
                }
                data.append(byte)
            }
            guard (200...299).contains(response.statusCode) else {
                let failure = try? JSONDecoder().decode(HTTPFailure.self, from: data)
                let detail = failure?.detail.messages.joined(separator: "; ")
                throw LocalAudioClientError.http(status: response.statusCode, detail: safeDetail(detail))
            }
            do {
                return try JSONDecoder().decode(Result.self, from: data)
            } catch {
                throw LocalAudioClientError.invalidResponse
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw LocalAudioClientError.transport(error.code)
        } catch let error as LocalAudioClientError {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw LocalAudioClientError.transport(.unknown)
        }
    }

    /// Reads server-sent events line by line with the same limits as `perform`. Every delta resends
    /// the whole reply so far, so the stream as a whole may be larger than one response.
    @concurrent
    private func performStream(_ request: URLRequest,
                               onText: @escaping @Sendable (String) async -> Void) async throws -> PersonalAgentResponse {
        struct Delta: Decodable { let text: String }
        struct Failure: Decodable { let status: Int; let detail: String }
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(for: request, delegate: LocalAudioRequestDelegate())
            guard let response = response as? HTTPURLResponse else {
                bytes.task.cancel()
                throw LocalAudioClientError.invalidResponse
            }
            guard !(300...399).contains(response.statusCode) else {
                bytes.task.cancel()
                throw LocalAudioClientError.redirect
            }
            guard (200...299).contains(response.statusCode) else {
                var data = Data()
                for try await byte in bytes {
                    guard data.count < Self.maximumResponseBytes else { break }
                    data.append(byte)
                }
                bytes.task.cancel()
                let failure = try? JSONDecoder().decode(HTTPFailure.self, from: data)
                let detail = failure?.detail.messages.joined(separator: "; ")
                throw LocalAudioClientError.http(status: response.statusCode, detail: safeDetail(detail))
            }
            var event = "message", line = Data(), received = 0
            for try await byte in bytes {
                received += 1
                guard received <= Self.maximumStreamBytes else {
                    bytes.task.cancel()
                    throw LocalAudioClientError.responseTooLarge
                }
                guard byte == 0x0A else {
                    guard line.count < Self.maximumResponseBytes else {
                        bytes.task.cancel()
                        throw LocalAudioClientError.responseTooLarge
                    }
                    if byte != 0x0D { line.append(byte) }
                    continue
                }
                defer { line.removeAll(keepingCapacity: true) }
                let text = String(decoding: line, as: UTF8.self)
                if text.hasPrefix("event:") {
                    event = text.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    continue
                }
                guard text.hasPrefix("data:") else { continue }
                let data = Data(text.dropFirst(5).drop { $0 == " " }.utf8)
                switch event {
                case "delta":
                    if let delta = try? JSONDecoder().decode(Delta.self, from: data) { await onText(delta.text) }
                case "done":
                    bytes.task.cancel()
                    do { return try JSONDecoder().decode(PersonalAgentResponse.self, from: data) }
                    catch { throw LocalAudioClientError.invalidResponse }
                case "error":
                    bytes.task.cancel()
                    let failure = try? JSONDecoder().decode(Failure.self, from: data)
                    throw LocalAudioClientError.http(status: failure?.status ?? 502,
                        detail: safeDetail(failure?.detail ?? "agent_unavailable"))
                default: continue
                }
            }
            // The server closed the stream before the reply was ready.
            throw LocalAudioClientError.transport(.networkConnectionLost)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw LocalAudioClientError.transport(error.code)
        } catch let error as LocalAudioClientError {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw LocalAudioClientError.transport(.unknown)
        }
    }

    private func safeDetail(_ detail: String?) -> String? {
        guard let detail else { return nil }
        var text = detail
        if !token.isEmpty { text = text.replacingOccurrences(of: token, with: "[redacted]") }
        text = Copy.clean(text.components(separatedBy: .controlCharacters).joined(separator: " "))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(500))
    }

    private struct ProfilesResponse: Decodable, Sendable {
        let profiles: [ServerVoiceProfile]
    }

    private struct HTTPFailure: Decodable {
        let detail: Detail

        enum Detail: Decodable {
            case text(String)
            case validation([ValidationIssue])

            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let text = try? container.decode(String.self) { self = .text(text) }
                else { self = .validation(try container.decode([ValidationIssue].self)) }
            }

            var messages: [String] {
                switch self {
                case .text(let text): [text]
                case .validation(let issues): issues.map(\.msg)
                }
            }
        }

        struct ValidationIssue: Decodable {
            let msg: String
        }
    }
}

/// A redirect must never forward either a pairing credential or the person's audio
nonisolated private final class LocalAudioRequestDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}
