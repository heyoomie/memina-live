import SwiftUI

// Current implementation: MobileDesign/MeminaMoreHub.swift
#if DEBUG
#Preview("Settings") { MoreView().environment(AppSession(kind: .canvas)).preferredColorScheme(.dark) }
#Preview("Settings large text") {
    MoreView().environment(AppSession(kind: .canvas)).preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
#endif
