import SwiftUI

/// Bundled T3 glyphs followed by previously approved product drawings.
struct BandIcon: View {
    let name: String
    private let baseSize: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    nonisolated init(_ name: String, size: CGFloat = 20) {
        self.name = name
        baseSize = size
    }

    var body: some View {
        Image(Self.asset(for: name))
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: baseSize * min(scale, 1.6), height: baseSize * min(scale, 1.6))
            .overlay(alignment: .bottomTrailing) {
                if name == "mic.badge.plus" {
                    BandIcon("plus", size: baseSize * 0.48)
                        .padding(1).background(Palette.background, in: RoundedRectangle(cornerRadius: 3))
                        .offset(x: baseSize * 0.12, y: baseSize * 0.05)
                }
            }
            .accessibilityHidden(true)
    }

    func iconSize(_ size: CGFloat) -> BandIcon { BandIcon(name, size: size) }

    static func asset(for name: String) -> String {
        let huge = BandIconCatalog.asset(for: name)
        if let name = names[huge] {
            if let t3 = MDSIcon.t3Asset(for: name) { return t3 }
            if MDSIcon.isBundled(name) { return "MDS-" + name }
        }
        return huge
    }

    private static let names: [String: String] = [
        "HugeBuilding03": "building-2", "HugeCall": "phone", "HugeCircle": "circle", "HugeFire": "flame",
        "HugeLocation01": "map-pin", "HugeLogout01": "log-out", "HugeStarFilled": "star-filled",
        "HugeUserAccount": "user-round", "HugeUserQuestion01": "user-round-search",
        "HugeAdd01": "plus", "HugeAiBrain01": "brain", "HugeAlert02": "alert-triangle", "HugeArrowDown01": "chevron-down",
        "HugeArrowLeft02": "arrow-left", "HugeArrowRight02": "arrow-right", "HugeArrowUpRight01": "arrow-up-right",
        "HugeAttachment01": "paperclip", "HugeAudioWave01": "waveform", "HugeBriefcase01": "briefcase", "HugeBulb": "bulb",
        "HugeCalendar03": "calendar-event", "HugeChartHistogram": "chart-bar", "HugeCheckmarkSquare02": "square-check",
        "HugeClipboardPaste": "clipboard", "HugeClock01": "clock", "HugeCopy01": "copy", "HugeCreditCard": "credit-card",
        "HugeCrop": "crop", "HugeCursor01": "pointer", "HugeDashboardSquare01": "dashboard", "HugeDatabase01": "database",
        "HugeDelete02": "trash", "HugeFavourite": "heart", "HugeFilterHorizontal": "adjustments-horizontal", "HugeFolder01": "folder",
        "HugeGlobal": "world", "HugeHelpCircle": "help-circle", "HugeHome01": "home", "HugeImage01": "photo", "HugeInbox": "inbox",
        "HugeInformationCircle": "info-circle", "HugeLaptop": "device-laptop", "HugeLayers01": "layers", "HugeLayout2Column": "columns",
        "HugeLayoutGrid": "layout-grid", "HugeLink01": "link", "HugeMail01": "mail", "HugeMenu01": "menu-2",
        "HugeMessage01": "message-circle", "HugeMic01": "microphone", "HugeMinusSign": "minus", "HugeMoon02": "moon",
        "HugeMoreVertical": "dots-vertical", "HugeMortarboard01": "school", "HugeMultiplicationSign": "x", "HugeNote01": "note",
        "HugeNotification01": "bell", "HugePaintBrush01": "brush", "HugePause": "player-pause", "HugePencilEdit02": "pencil",
        "HugePin": "pin", "HugePlay": "player-play", "HugeRedo02": "arrow-forward-up", "HugeRocket01": "rocket",
        "HugeSearch01": "search", "HugeSettings05": "settings", "HugeShare08": "share-2", "HugeShield01": "shield",
        "HugeSmartPhone01": "device-mobile", "HugeSmartWatch01": "device-watch", "HugeSquare": "square", "HugeStar": "star",
        "HugeStop": "player-stop", "HugeSun01": "sun", "HugeTarget01": "target", "HugeTask01": "list-check",
        "HugeTextAlignLeft": "align-left", "HugeTextFont": "typography", "HugeTick02": "check", "HugeTools": "tools",
        "HugeTransactionHistory": "history", "HugeUndo02": "arrow-back-up", "HugeUserCircle": "user-circle",
        "HugeUserGroup": "users", "HugeWifiOff01": "wifi-off", "HugeZoomIn": "zoom-in", "HugeZoomOut": "zoom-out",
    ]
}

extension Label where Title == Text, Icon == BandIcon {
    nonisolated init(_ title: String, bandIcon: String) {
        self.init { Text(title) } icon: { BandIcon(bandIcon) }
    }
}

extension Button where Label == SwiftUI.Label<Text, BandIcon> {
    init(_ title: String, bandIcon: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, bandIcon: bandIcon) }
    }
}
