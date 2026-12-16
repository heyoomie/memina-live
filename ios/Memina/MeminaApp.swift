import SwiftUI

@main
struct MeminaApp: App {
    /// Decided once per process: the app session is created here and nowhere else.
    @State private var launch = MeminaLaunch.make(options: .current)
    @State private var incomingAgentTalk: TalkRoute?

    init() {
        if !MeminaLaunchOptions.current.isHostingUnitTests {
            MeminaMeetingReminders.installPresenter()
        }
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
                .preferredColorScheme(launch.followsSystemAppearance ? nil : .dark)
                .modifier(MeminaLanguageEnvironment())
                .environment(\.meminaLaunchOptions, .current)
        }
    }
}

/// The launch factory: what this process shows and the one session it uses.
/// Release always opens the product. DEBUG launches may open a UI-test stage or a developer gallery
/// (MeminaDebugLaunch), and unit tests hosted in the app get an empty screen and no session.
@MainActor struct MeminaLaunch {
    enum Content {
        /// Unit tests run inside the app; nothing opens the Keychain, calendar or recordings.
        case unitTestHost
        case shell(AppSession, MeminaCanvasStage)
        case openingProduct(MeminaProductLaunch)
        #if DEBUG
        case gallery(MeminaDebugGallery)
        #endif
    }

    let content: Content
    var followsSystemAppearance = false
    // Small files are cheaper to open directly than to mount a separate launch cover.
    private static let backgroundLibraryMinimumSize = 2 * 1024 * 1024

    static func make(options: MeminaLaunchOptions) -> MeminaLaunch {
        if options.isHostingUnitTests { return MeminaLaunch(content: .unitTestHost) }
        #if DEBUG
        if let launch = MeminaDebugLaunch.make(options: options) { return launch }
        #endif
        let url = PeopleStoreSnapshot.fileURL(in: MeminaLibraryWorkspace.productDirectory)
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size >= backgroundLibraryMinimumSize {
            return MeminaLaunch(content: .openingProduct(MeminaProductLaunch(libraryURL: url)))
        }
        return MeminaLaunch(content: .shell(.product(), .product))
    }

    @ViewBuilder func root(agentTalk: Binding<TalkRoute?>) -> some View {
        switch content {
        case .unitTestHost:
            Color.black.ignoresSafeArea().accessibilityHidden(true)
        case .shell(let session, let stage):
            MeminaNavigationCanvas(session: session, stage: stage, agentTalk: agentTalk)
        case .openingProduct(let launch):
            if let session = launch.session {
                MeminaNavigationCanvas(session: session, stage: .product, agentTalk: agentTalk)
            } else {
                MeminaLaunchCover()
            }
        #if DEBUG
        case .gallery(let gallery):
            gallery.view
        #endif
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
