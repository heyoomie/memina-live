import SwiftUI

@main
struct MeminaApp: App {
    /// Decided once per process: the app session is created here and nowhere else.
    @State private var launch = MeminaLaunch.make()
    @State private var incomingAgentTalk: TalkRoute?

    init() {
        MeminaMeetingReminders.installPresenter()
    }

    var body: some Scene {
        WindowGroup {
            launch.root(agentTalk: $incomingAgentTalk)
                .onOpenURL { url in
                    if let route = MeminaAgentTalkLink.route(for: url) { incomingAgentTalk = route }
                }
                .buttonStyle(MeminaButtonGestureFeedbackStyle())
                .modifier(MDSAppFoundation())
                .modifier(MeminaMotionPreferences())
                .preferredColorScheme(.dark)
                .modifier(MeminaLanguageEnvironment())
        }
    }
}

@MainActor struct MeminaLaunch {
    enum Content {
        case shell(AppSession)
        case openingProduct(MeminaProductLaunch)
    }

    let content: Content
    // Small files are cheaper to open directly than to mount a separate launch cover.
    private static let backgroundLibraryMinimumSize = 2 * 1024 * 1024

    static func make() -> MeminaLaunch {
        let url = PeopleStoreSnapshot.fileURL(in: MeminaLibraryWorkspace.productDirectory)
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size >= backgroundLibraryMinimumSize {
            return MeminaLaunch(content: .openingProduct(MeminaProductLaunch(libraryURL: url)))
        }
        return MeminaLaunch(content: .shell(.product()))
    }

    @ViewBuilder func root(agentTalk: Binding<TalkRoute?>) -> some View {
        switch content {
        case .shell(let session):
            MeminaNavigationCanvas(session: session, agentTalk: agentTalk)
        case .openingProduct(let launch):
            if let session = launch.session {
                MeminaNavigationCanvas(session: session, agentTalk: agentTalk)
            } else {
                MeminaLaunchCover()
            }
        }
    }
}

/// Start reading with the app, including background launches without a mounted window.
@MainActor @Observable
final class MeminaProductLaunch {
    private(set) var session: AppSession?

    init(libraryURL: URL) {
        // Begin decoding immediately, while UIKit prepares the first window.
        let opening = Task.detached(priority: .userInitiated) {
            PeopleStoreSnapshot.Opened(url: libraryURL)
        }
        Task { [weak self] in
            let opened = await opening.value
            self?.session = .product(openedLibrary: opened)
        }
    }
}

/// The app preference can reduce motion further, never override system accessibility.
struct MeminaMotionPreferences: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemStill
    @State private var preferences = MeminaAppPreferences.shared
    func body(content: Content) -> some View {
        content.environment(\.meminaPieceReduceMotion, systemStill)
            .environment(\.meminaUserReduceMotion, preferences.reduceAnimations)
    }
}
