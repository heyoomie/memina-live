import SwiftUI

/// Original native geometry inspired by Hairline's isometric line drawings.
/// These anonymous objects are decorative empty-state art, never participant data.
enum MeminaTimeTogetherStyle: Int, CaseIterable, Identifiable {
    case dialogue = 1, band, connections, archive, sharedTime
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .dialogue: "Dialogue"
        case .band: "Memina band"
        case .connections: "Connected voices"
        case .archive: "Conversation archive"
        case .sharedTime: "Shared time"
        }
    }
    var detail: String {
        switch self {
        case .dialogue: "Two voices finding common ground"
        case .band: "Small moments worth remembering"
        case .connections: "Conversations bring people closer"
        case .archive: "A place for your conversations"
        case .sharedTime: "Time becomes a shared memory"
        }
    }
    static var current: Self {
        #if DEBUG
        if let value = MeminaLaunchOptions.current.integer(after: .emptyVariant), let style = Self(rawValue: value) { return style }
        #endif
        return .dialogue
    }
}

private struct MeminaTimeTogetherStyleKey: EnvironmentKey {
    static let defaultValue: MeminaTimeTogetherStyle? = nil
}
extension EnvironmentValues {
    var meminaTimeTogetherStyle: MeminaTimeTogetherStyle? {
        get { self[MeminaTimeTogetherStyleKey.self] }
        set { self[MeminaTimeTogetherStyleKey.self] = newValue }
    }
}

enum MeminaEmptyIllustrationSubject: Equatable { case hourly, voice, review, agenda }

struct MeminaTimeTogetherIllustration: View {
    var subject: MeminaEmptyIllustrationSubject?
    var style: MeminaTimeTogetherStyle?
    var phaseOverride: Double?
    var verticalLift: CGFloat = 0
    @Environment(\.meminaTimeTogetherStyle) private var selectedStyle
    @Environment(\.meminaLaunchOptions) private var launchOptions
    @Environment(\.meminaPieceReduceMotion) private var still
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = true
    private var capturePhase: Double? {
        if let phaseOverride { return phaseOverride }
        #if DEBUG
        if let phase = launchOptions.number(after: .emptyPhase), phase.isFinite { return phase }
        #endif
        return nil
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30,
                                paused: still || scenePhase != .active || !visible || capturePhase != nil)) { tick in
            let phase = still ? 0 : capturePhase ?? tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) / 8
            Canvas(rendersAsynchronously: true) { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let voice = subject == .voice
                let compact = subject == .review || subject == .agenda
                let scale = min(size.width / 310, size.height / (voice ? 160 : compact ? 140 : 218))
                context.translateBy(x: size.width / 2, y: size.height * (voice ? 0.66 : compact ? 0.50 : 0.70) - verticalLift)
                context.scaleBy(x: scale, y: scale)
                var drawing = MeminaIsometricDrawing(context: context, lineWidth: 1.05 / scale)
                if let subject { drawing.draw(subject, phase: phase) }
                else { drawing.draw(style ?? selectedStyle ?? .current, phase: phase) }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
        .accessibilityIdentifier("time-together-illustration-\((style ?? selectedStyle ?? .current).rawValue)")
    }
}

private struct IsoPoint {
    var x: Double
    var y: Double
    var z: Double
    init(_ x: Double, _ y: Double, _ z: Double = 0) { self.x = x; self.y = y; self.z = z }
    var screen: CGPoint { .init(x: (x - y) * 0.8660254, y: (x + y) * 0.5 - z) }
}

private struct MeminaIsometricDrawing {
    var context: GraphicsContext
    let lineWidth: Double
    // Theme roles keep the drawing legible on both the dark and the light page
    private static let edgeColor = MeminaDesignAppearance.color(\.muted)
    private static let quietColor = MeminaDesignAppearance.color(\.muted).opacity(0.6)
    private static let plateColor = MeminaDesignAppearance.color(\.raised)
    private static let sideColor = MeminaDesignAppearance.color(\.surface)
    private static let frontColor = MeminaDesignAppearance.color(\.surface2)
    private static let tintedColor = MeminaDesignAppearance.color(\.raised).mix(with: MDSTheme.chartBlue, by: 0.12)
    private let edge = Self.edgeColor
    private let quiet = Self.quietColor
    private let accent = MDSTheme.chartBlue
    private let plate = Self.plateColor

    mutating func draw(_ style: MeminaTimeTogetherStyle, phase: Double) {
        let theta = phase * .pi * 2
        switch style {
        case .dialogue: dialogue(theta)
        case .band: band(theta)
        case .connections: connections(theta)
        case .archive: archive(theta)
        case .sharedTime: sharedTime(theta)
        }
    }
    private func path(_ points: [IsoPoint], closed: Bool = false) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        p.move(to: first.screen)
        for point in points.dropFirst() { p.addLine(to: point.screen) }
        if closed { p.closeSubpath() }
        return p
    }
    mutating func line(_ points: [IsoPoint], color: Color? = nil, dash: [CGFloat] = []) {
        context.stroke(path(points), with: .color(color ?? edge),
                       style: .init(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dash))
    }
    mutating func face(_ points: [IsoPoint], fill: Color? = nil, stroke: Color? = nil) {
        let shape = path(points, closed: true)
        context.fill(shape, with: .color(fill ?? plate))
        context.stroke(shape, with: .color(stroke ?? edge),
                       style: .init(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
    }
    mutating func box(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ d: Double, _ h: Double, highlighted: Bool = false) {
        face([.init(x,y,z), .init(x+w,y,z), .init(x+w,y,z+h), .init(x,y,z+h)], fill: Self.frontColor)
        face([.init(x+w,y,z), .init(x+w,y+d,z), .init(x+w,y+d,z+h), .init(x+w,y,z+h)], fill: Self.sideColor, stroke: quiet)
        face([.init(x,y,z+h), .init(x+w,y,z+h), .init(x+w,y+d,z+h), .init(x,y+d,z+h)],
             fill: highlighted ? Self.tintedColor : plate, stroke: highlighted ? accent : edge)
    }
    mutating func base(_ width: Double = 140, _ depth: Double = 92) {
        box(-width/2,-depth/2,-8,width,depth,8)
        line([.init(-width/2+6,-depth/2+5,1), .init(width/2-6,-depth/2+5,1)], color: quiet)
    }
    mutating func disc(_ x: Double, _ y: Double, _ z: Double, _ radius: Double, fill: Color? = nil, color: Color? = nil) {
        face((0..<64).map { n in
            let a = Double(n) / 64 * .pi * 2
            return IsoPoint(x + cos(a)*radius, y + sin(a)*radius, z)
        }, fill: fill, stroke: color)
    }
    mutating func verticalCircle(_ x: Double, _ y: Double, _ z: Double, _ radius: Double, color: Color? = nil) {
        line((0...40).map { n in
            let a = Double(n) / 40 * .pi * 2
            return .init(x + cos(a)*radius,y,z + sin(a)*radius)
        }, color: color)
    }
    mutating func cable(_ a: IsoPoint, _ b: IsoPoint, lift: Double = 0, color: Color? = nil) {
        var p = Path(); p.move(to: a.screen)
        p.addCurve(to: b.screen, control1: IsoPoint(a.x+20,a.y+8,a.z+lift).screen,
                   control2: IsoPoint(b.x-15,b.y-12,b.z+lift).screen)
        context.stroke(p, with: .color(color ?? quiet), style: .init(lineWidth: lineWidth, lineCap: .round))
    }
    mutating func dot(_ p: IsoPoint, radius: Double = 2, color: Color? = nil) {
        let point = p.screen
        context.fill(Path(ellipseIn: .init(x: point.x-radius,y: point.y-radius,width: radius*2,height: radius*2)), with: .color(color ?? accent))
    }
    mutating func card(_ x: Double, _ y: Double, _ z: Double, width: Double = 34, height: Double = 48, highlighted: Bool = false) {
        box(x,y,z,width,3,height,highlighted: highlighted)
        let cx = x+width/2
        verticalCircle(cx,y-0.5,z+height-13,5.5,color: highlighted ? accent : edge)
        line([.init(cx-8,y-0.5,z+height-29), .init(cx-7,y-0.5,z+height-24), .init(cx-3,y-0.5,z+height-21),
              .init(cx+3,y-0.5,z+height-21), .init(cx+7,y-0.5,z+height-24), .init(cx+8,y-0.5,z+height-29)], color: highlighted ? accent : edge)
        line([.init(x+7,y-0.5,z+8),.init(x+width-7,y-0.5,z+8)],color:quiet)
    }
    mutating func bubble(_ x: Double, _ y: Double, _ z: Double, _ w: Double, phase: Double) {
        face([.init(x,y,z),.init(x+w,y,z),.init(x+w,y,z+19),.init(x,y,z+19)],fill:Self.tintedColor,stroke:accent.opacity(0.7))
        line([.init(x+5,y,z),.init(x+5,y,z-5),.init(x+11,y,z)],color:accent.opacity(0.7))
        for n in 0..<3 { dot(.init(x+8+Double(n)*7,y,z+9+sin(phase+Double(n)*0.65)*1.6),radius:1.3) }
    }
    mutating func draw(_ subject: MeminaEmptyIllustrationSubject, phase: Double) {
        switch subject {
        case .hourly: hourlyDay(phase * .pi * 2)
        case .voice: voiceSample(phase * .pi * 2)
        case .review: reviewDesk(phase * .pi * 2)
        case .agenda: agendaDesk(phase * .pi * 2)
        }
    }
    mutating func reviewDesk(_ t: Double) {
        base(116,76)
        for n in 0..<2 {
            let x = -36.0 + Double(n)*21, y = -22.0 + Double(n)*11
            let z = 13.0 + Double(n)*17 + sin(t+Double(n))*1.5
            box(x,y,z,58,38,2,highlighted:n==1)
            for row in 0..<3 {
                line([.init(x+10,y+9+Double(row)*7,z+2.5),.init(x+40,y+9+Double(row)*7,z+2.5)],color:quiet)
            }
        }
        let z = 48+sin(t)*1.5
        disc(25,7,z,15,fill:plate,color:accent.opacity(0.8))
        line([.init(18,8,z+0.5),.init(24,13,z+0.5),.init(34,0,z+0.5)],color:accent)
    }
    mutating func agendaDesk(_ t: Double) {
        base(112,76)
        let z = 16+sin(t)*1.5
        box(-37,-21,z,74,47,3)
        for n in 0..<3 {
            let y = -11+Double(n)*12
            face([.init(-27,y,z+3.5),.init(-20,y,z+3.5),.init(-20,y+7,z+3.5),.init(-27,y+7,z+3.5)],stroke:n==0 ? accent : quiet)
            line([.init(-12,y+3,z+3.5),.init(n==2 ? 10 : 26,y+3,z+3.5)],color:quiet)
        }
        line([.init(-27,-6,z+4),.init(-24,-3,z+4),.init(-18,-10,z+4)],color:accent)
        box(-39,-29,z+10,78,6,3,highlighted:true)
        for x in [-22.0,22] { line([.init(x,-28,z+11),.init(x,-28,z+20),.init(x,-24,z+20),.init(x,-24,z+11)],color:edge) }
    }
    mutating func dialogue(_ t: Double) {
        base()
        // Two anonymous portrait panels and complementary speech, without a connecting line.
        card(-48,-16,5+sin(t)*2,highlighted:true)
        card(20,10,5+sin(t + .pi)*2)
        box(-53,-22,0,44,20,4); box(15,4,0,44,20,4)
        bubble(-58,-25,70+sin(t)*3,31,phase:t)
        bubble(21,7,67+sin(t + .pi)*3,31,phase:t + .pi)
        line([.init(-12,-33,10),.init(8,-33,10)],color:quiet,dash:[2,4])
    }
    mutating func hourlyDay(_ t: Double) {
        base(146,96)
        // A clock above a day rail, with anonymous conversation tiles rather than invented data.
        let z = 30 + sin(t) * 2
        disc(-28,-8,z,29,color:quiet)
        disc(-28,-8,z+5,29,fill:Self.frontColor,color:edge)
        disc(-28,-8,z+5.5,24,color:quiet)
        for n in 0..<12 {
            let a = Double(n) / 12 * .pi * 2
            line([.init(-28+cos(a)*20,-8+sin(a)*20,z+6),
                  .init(-28+cos(a)*22,-8+sin(a)*22,z+6)],color:n%3==0 ? edge : quiet)
        }
        let a = -1.0 + sin(t)*0.22
        line([.init(-28,-8,z+7),.init(-28+cos(a)*16,-8+sin(a)*16,z+7)],color:accent)
        line([.init(-28,-8,z+7),.init(-35,0,z+7)],color:edge)
        dot(.init(-28,-8,z+7),radius:1.6)
        box(-57,24,2,114,9,4)
        for n in 0..<3 {
            let x = -46 + Double(n)*34
            let lift = 12 + sin(t+Double(n)*1.1)*2
            box(x,19,lift,25,17,3,highlighted:n==1)
            line([.init(x+5,25,lift+3.5),.init(x+19,25,lift+3.5)],color:quiet)
            line([.init(x+5,30,lift+3.5),.init(x+14,30,lift+3.5)],color:quiet)
        }
        card(24,-24,12+sin(t+2)*2,width:28,height:40)
    }
    mutating func voiceSample(_ t: Double) {
        base(124,74)
        // A microphone and a personal voice card, with a decorative acoustic trace.
        let x = -24.0, y = -9.0, lift = 4+sin(t)*1.4
        box(x-24,y-9,0,48,22,4)
        line([.init(x,y,4),.init(x,y,28+lift)],color:edge)
        line([.init(x-19,y,49+lift),.init(x-19,y,34+lift),.init(x-12,y,26+lift),
              .init(x+12,y,26+lift),.init(x+19,y,34+lift),.init(x+19,y,49+lift)],color:quiet)
        var capsule = (0...24).map { n in
            let a = .pi-Double(n)/24 * .pi
            return IsoPoint(x+cos(a)*12,y-0.5,60+lift+sin(a)*12)
        }
        capsule += (0...24).map { n in
            let a = -Double(n)/24 * .pi
            return IsoPoint(x+cos(a)*12,y-0.5,41+lift+sin(a)*12)
        }
        face(capsule,fill:Self.tintedColor,stroke:accent.opacity(0.8))
        for n in -2...2 {
            line([.init(x+Double(n)*3.5,y-1,43+lift),.init(x+Double(n)*3.5,y-1,61+lift)],color:edge.opacity(0.65))
        }
        card(23,-22,9+sin(t+2)*2,width:27,height:40)
        line((0...36).map { n in
            let xx = Double(n)/36*86-43
            let envelope = pow(max(0,1-abs(xx)/43),1.4)
            return .init(xx,24,17+sin(xx*0.22+t)*6*envelope)
        },color:quiet)
    }
    mutating func band(_ t: Double) {
        base(144,88)
        let lift = 7+sin(t)*2.5
        // Strap sections, a dimensional case, acoustic ports and a bare wave guide.
        box(-54,-12,3,34,24,4)
        box(23,-12,3,34,24,4)
        for n in 0..<4 {
            line([.init(-48+Double(n)*6,-5,7),.init(-48+Double(n)*6,5,7)],color:quiet)
            line([.init(30+Double(n)*6,-5,7),.init(30+Double(n)*6,5,7)],color:quiet)
        }
        box(-22,-22,lift,45,44,13,highlighted:true)
        face([.init(-16,-16,lift+13.4),.init(17,-16,lift+13.4),.init(17,16,lift+13.4),.init(-16,16,lift+13.4)],stroke:quiet)
        for row in 0..<3 { for col in 0..<5 { dot(.init(-9+Double(col)*5,-7+Double(row)*6,lift+14),radius:0.9,color:edge.opacity(0.75)) } }
        for n in 0..<3 { line([.init(-14,-10,3+Double(n)*3),.init(13,-10,3+Double(n)*3)],color:quiet.opacity(0.5)) }
        line((0...40).map { i in
            let x = Double(i)/40*90-45
            let envelope = pow(max(0,1-abs(x)/45),1.8)
            return .init(x,-38,64+sin(x*0.15+t)*9*envelope)
        },color:accent.opacity(0.8))
        line([.init(-49,-38,64),.init(-57,-38,64)],color:quiet)
        line([.init(49,-38,64),.init(57,-38,64)],color:quiet)
    }
    mutating func connections(_ t: Double) {
        base(148,100)
        cable(.init(-41,-15,4),.init(40,-15,4),lift:8+sin(t)*3,color:accent.opacity(0.6))
        cable(.init(-41,-15,4),.init(10,35,4),lift:8,color:quiet)
        cable(.init(10,35,4),.init(40,-15,4),lift:8,color:quiet)
        card(-59,-20,9+sin(t)*2,width:32,height:46,highlighted:true)
        card(25,-20,9+sin(t+2)*2,width:32,height:46)
        card(-8,32,9+sin(t+4)*2,width:32,height:46)
        for (x,y) in [(-44.0,-18.0),(40.0,-18.0),(8.0,34.0)] {
            disc(x,y,3,7,color:quiet)
        }
        let x = -25+(1+sin(t))*25
        dot(.init(x,-15,10),radius:1.7)
        line([.init(-25,-44,42),.init(20,-44,42)],color:quiet,dash:[2,5])
    }
    mutating func archive(_ t: Double) {
        base(134,102)
        box(-43,-29,2,86,57,6)
        box(-43,24,8,86,5,10);box(-43,-29,8,5,53,10);box(38,-29,8,5,53,10)
        for n in 0..<3 {
            let z = 27+Double(n)*17+sin(t+Double(n)*0.55)*3
            let x = -31+Double(n)*3, y = -24+Double(n)*4
            box(x,y,z,60,42,2,highlighted:n==2)
            for row in 0..<4 {
                let length = row==3 ? 21.0 : 41.0
                line([.init(x+8,y+8+Double(row)*7,z+2.4),.init(x+8+length,y+8+Double(row)*7,z+2.4)],
                     color:n==2 && row==0 ? accent.opacity(0.8) : quiet)
            }
        }
        line([.init(-40,-25,23),.init(-40,-25,71)],color:quiet.opacity(0.5),dash:[2,5])
        line([.init(40,28,23),.init(40,28,71)],color:quiet.opacity(0.5),dash:[2,5])
    }
    mutating func sharedTime(_ t: Double) {
        base(130,102)
        let lift = 11+sin(t)*2
        disc(0,0,4,41,color:quiet)
        disc(0,0,lift,41,color:edge)
        disc(0,0,lift+5,34,fill:Self.sideColor,color:accent.opacity(0.8))
        for n in 0..<12 {
            let a=Double(n)/12 * .pi*2
            line([.init(cos(a)*27,sin(a)*27,lift+5.5),.init(cos(a)*30,sin(a)*30,lift+5.5)],color:n%3==0 ? edge : quiet)
        }
        let a = -0.7+sin(t)*0.12
        line([.init(-cos(a)*4,-sin(a)*4,lift+7),.init(cos(a)*23,sin(a)*23,lift+7)],color:accent)
        line([.init(0,0,lift+7),.init(-8,11,lift+7)],color:edge)
        dot(.init(0,0,lift+7),radius:2)
        box(-48,-33,45+sin(t+1)*2,20,4,25)
        box(31,11,45+sin(t+3)*2,20,4,25)
        for (x,y,z) in [(-48.0,-33.0,45+sin(t+1)*2),(31.0,11.0,45+sin(t+3)*2)] {
            verticalCircle(x+10,y-0.5,z+15,4,color:edge)
            line([.init(x+4,y-0.5,z+6),.init(x+16,y-0.5,z+6)],color:quiet)
        }
        cable(.init(-37,-31,45),.init(0,0,18),lift:12,color:quiet)
        cable(.init(0,0,18),.init(41,13,45),lift:12,color:quiet)
    }
}

#if DEBUG
/// A review surface only. Variant controls never appear in the ordinary Home dashboard.
struct MeminaTimeTogetherGallery: View {
    @State private var selected: MeminaTimeTogetherStyle = .dialogue
    @State private var previewHome = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Time together").font(MeminaPieceFont.largeTitle)
                Text("Five isometric studies").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                ForEach(MeminaTimeTogetherStyle.allCases) { style in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(style.title).font(MeminaPieceFont.headline)
                            Spacer()
                            Button { selected = style; previewHome = true } label: {
                                MeminaPieceIcon("arrow-up-right",size:18)
                                    .frame(width:44,height:44)
                                    .foregroundStyle(MeminaPieceTheme.ink)
                                    .background(MeminaPieceTheme.ice,in:RoundedRectangle(cornerRadius:14))
                            }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Preview \(style.title) on Home")
                                .accessibilityIdentifier("empty-study-\(style.rawValue)")
                        }
                        MeminaTimeTogetherIllustration(style:style).frame(height:190)
                        Text(style.detail).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    }.padding(20).background(MeminaPieceTheme.surface,in:RoundedRectangle(cornerRadius:22))
                }
            }.padding(24)
        }.background(MeminaPieceTheme.background.ignoresSafeArea()).foregroundStyle(MeminaPieceTheme.text)
            .accessibilityIdentifier("empty-studies-gallery")
            .bandSheet(isPresented: $previewHome) {
                MeminaNavigationCanvas(emptyTalks: true).environment(\.meminaTimeTogetherStyle, selected)
            }
    }
}
#Preview("Five Time together studies") { MeminaTimeTogetherGallery().preferredColorScheme(.dark) }
#endif
