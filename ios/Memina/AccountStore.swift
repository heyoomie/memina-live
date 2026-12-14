import Foundation
import Observation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct AccountProfile: Codable, Equatable, Sendable {
    var firstName = ""
    var lastName = ""
    let avatar: AvatarRecipe
    var photoData: Data?
    var languages: [ConversationLanguage] = []

    init(id: UUID = UUID()) { avatar = AvatarRecipe(voiceID: id) }

    private enum CodingKeys: String, CodingKey { case firstName, lastName, avatar, photoData, languages }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        firstName = try values.decode(String.self, forKey: .firstName)
        lastName = try values.decode(String.self, forKey: .lastName)
        avatar = try values.decode(AvatarRecipe.self, forKey: .avatar)
        photoData = try values.decodeIfPresent(Data.self, forKey: .photoData)
        // Existing accounts predate personal languages and must retain their identity.
        languages = try values.decodeIfPresent([ConversationLanguage].self, forKey: .languages) ?? []
    }

    var fullName: String {
        [firstName, lastName].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Local account identity stays independent of the People demo store
@Observable
final class AccountStore {
    private(set) var profile: AccountProfile
    private(set) var errorMessage: String?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var canWrite = true
    @ObservationIgnored private var identityValidationFailed = false

    init(directory: URL? = nil, inMemory: Bool = false) {
        fileURL = inMemory ? nil : (directory ?? URL.applicationSupportDirectory.appending(path: "band", directoryHint: .isDirectory))
            .appending(path: "account.json")
        profile = AccountProfile()
        guard let fileURL else { return }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                profile = try JSONDecoder().decode(AccountProfile.self, from: Data(contentsOf: fileURL))
            } catch {
                // Keep an unreadable saved profile intact rather than silently replacing its photo
                canWrite = false
                errorMessage = String(memina: "Could not open your saved profile\nReopen Memina to try again")
            }
        } else {
            _ = save(profile)
        }
    }

    @discardableResult
    func save(_ draft: AccountProfile) -> Bool {
        guard canWrite else { return false }
        var updated = profile
        updated.firstName = draft.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.lastName = draft.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.photoData = draft.photoData
        updated.languages = ConversationLanguage.allCases.filter { draft.languages.contains($0) }
        guard updated.firstName.count <= 80, updated.lastName.count <= 80 else {
            identityValidationFailed = true
            errorMessage = String(memina: "Use 80 characters or fewer for each name")
            return false
        }
        identityValidationFailed = false
        do {
            if let fileURL {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(updated).write(to: fileURL, options: [.atomic, .completeFileProtection])
            }
            profile = updated
            errorMessage = nil
            return true
        } catch {
            errorMessage = String(memina: "Could not save your profile\nTry again")
            return false
        }
    }

    /// Discard only the error belonging to the abandoned identity draft.
    /// Read/write failures describe stored data and must remain visible.
    func dismissIdentityValidationError() {
        guard identityValidationFailed else { return }
        identityValidationFailed = false
        errorMessage = nil
    }
}

/// Downsample before decoding full camera images and strip photo metadata
actor AccountPhotoLoader {
    static let shared = AccountPhotoLoader()

    func prepare(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 720,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw PhotoError.unreadable }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoError.unreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoError.unreadable }
        return output as Data
    }

    enum PhotoError: Error { case unreadable }
}
