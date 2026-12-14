import CoreGraphics
import Foundation

/// All studies are reversible functions of time, including the trails and droplets.
/// No frame history is needed to seek, replay, or draw the same pose in the dock.
nonisolated enum MiMarkMotion: String, CaseIterable {
    case idle = "Idle", welcome = "Welcome", focus = "Focus", voice = "Voice"
    case thinking = "Thinking", ready = "Ready"
    case people = "People", talks = "Talks", search = "Search"

    var inApp: Bool {
        true
    }

    var duration: Double {
        switch self {
        case .idle: 3.6
        case .welcome, .voice: 1.8
        case .focus: 3.2
        case .thinking: 2.4
        case .ready: 1
        case .people: 3
        case .talks: 3.2
        case .search: 3.4
        }
    }
}

nonisolated extension CGMutablePath {
    func start(_ x: Double, _ y: Double) { move(to: CGPoint(x: x, y: y)) }
    func cubic(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ x: Double, _ y: Double) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d))
    }
    func quad(_ a: Double, _ b: Double, _ x: Double, _ y: Double) {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
    }
}

nonisolated func miSmoothStep(_ a: Double, _ b: Double, _ t: Double) -> Double {
    let u = min(1, max(0, (t-a)/(b-a)))
    return u*u*(3-2*u)
}

nonisolated struct MiMarkFrame {
    let motion: MiMarkMotion
    let t: Double
    let context: CGContext
    var pairedWings = true
    var voiceLevel: Double?
    var typing: MiTypingMotion.Sample?
    private var hasFins: Bool {
        true
    }
    var turn: Double { Double.pi * 2 }
    func smooth(_ a: Double, _ b: Double, _ t: Double) -> Double { miSmoothStep(a, b, t) }

    func pulse(_ t: Double, _ start: Double, _ apex: Double, _ end: Double) -> Double {
        smooth(start, apex, t) * (1-smooth(apex, end, t))
    }

    func ink(_ rgb: Int, _ alpha: Double = 1) -> CGColor {
        CGColor(red: Double(rgb >> 16)/255, green: Double((rgb >> 8) & 255)/255,
                blue: Double(rgb & 255)/255, alpha: alpha)
    }

    func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x-rx, y: y-ry, width: 2*rx, height: 2*ry), transform: nil)
    }

    func draw(size: CGSize) {
        let scale = min(size.width, size.height) / 100
        guard scale > 0 else { return }
        layer {
            context.translateBy(x: size.width/2, y: size.height/2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -50, y: -50)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            appScene()
        }
    }

    func layer(_ draw: () -> Void) {
        context.saveGState()
        draw()
        context.restoreGState()
    }

    func pose(x: Double = 0, y: Double = 0, tilt: Double = 0, width: Double = 1, height: Double = 1) {
        context.translateBy(x: 50+x, y: 50+y)
        context.rotate(by: tilt * .pi / 180)
        context.scaleBy(x: width, y: height)
        context.translateBy(x: -50, y: -50)
    }

    func fill(_ shape: CGPath, _ color: CGColor) {
        context.setFillColor(color)
        context.addPath(shape)
        context.fillPath()
    }

    func line(_ shape: CGPath, _ color: CGColor, _ width: Double) {
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.addPath(shape)
        context.strokePath()
    }

    func gradient(_ shape: CGPath, _ stops: [CGColor], _ x: Double, _ y: Double,
                          _ ex: Double, _ ey: Double, locations: [CGFloat]? = nil, radius: Double? = nil) {
        guard let ramp = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                    colors: stops as CFArray, locations: locations) else { return }
        layer {
            context.addPath(shape)
            context.clip()
            let origin = CGPoint(x: x, y: y)
            if let radius {
                context.drawRadialGradient(ramp, startCenter: origin, startRadius: 0, endCenter: origin,
                                           endRadius: radius, options: [.drawsAfterEndLocation])
            } else {
                context.drawLinearGradient(ramp, start: origin, end: CGPoint(x: ex, y: ey),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
    }

    func glow(_ x: Double, _ y: Double, _ r: Double, _ rgb: Int, _ alpha: Double) {
        guard alpha > 0.001 && r > 0.01 else { return }
        gradient(oval(x,y,r,r), [ink(rgb,alpha), ink(rgb,alpha*0.34), ink(rgb,0)], x,y,0,0,radius:r)
    }

    func sparkle(_ x: Double, _ y: Double, _ r: Double, _ angle: Double = 0) {
        guard r > 0.05 else { return }
        layer {
            context.translateBy(x: x, y: y)
            context.rotate(by: angle)
            glow(0,0,min(13,r*2.4),0x68E9FF,0.64)
            let star = CGMutablePath()
            let q = r*0.14
            star.start(0,-r)
            star.quad(q,-q,r,0)
            star.quad(q,q,0,r)
            star.quad(-q,q,-r,0)
            star.quad(-q,-q,0,-r)
            fill(star,ink(0xFFF9E5))
        }
    }

    func heart(_ x: Double, _ y: Double, _ scale: Double) {
        guard scale > 0.01 else { return }
        layer {
            context.translateBy(x: x, y: y)
            context.scaleBy(x: scale, y: scale)
            let h = CGMutablePath()
            h.start(0,8.2)
            h.cubic(-1.6,7.6,-10,1.3,-10,-3)
            h.cubic(-10,-8.7,-3.3,-10,0,-5.9)
            h.cubic(3.3,-10,10,-8.7,10,-3)
            h.cubic(10,1.3,1.6,7.6,0,8.2)
            gradient(h,[ink(0xFFE0EE),ink(0xFF779D),ink(0xFF4574)],-2,-9,2,9)
            line(h,ink(0xFFF1EF,0.78),0.9)
            fill(oval(-5.4,-5.2,1.8,1.15),ink(0xFFFFFF,0.65))
        }
    }

    func eye(x: Double, y: Double, side: Double, open: Double, joy: Double = 0, sleep: Double = 0,
                     hearts: Double = 0, width: Double = 1) {
        layer {
            context.translateBy(x: x, y: y)
            context.rotate(by: -side * (hasFins ? 0.157 : 0.07))
            let rx = (hasFins ? 5.55 : 6) * width
            let expression = max(joy, sleep)
            let bend = smooth(0.52,1,expression) * (sleep > joy ? -0.75 : 1)
            let ry = (hasFins ? 10.45 : 11.7) * max(0.1,open-0.62*expression)
            let k = (1-smooth(0.5,0.65,expression))*(1-hearts)
            if k > 0.005 {
                context.setAlpha(k)
                fill(oval(0,1.4,rx+0.18,ry+0.4),ink(0x061957,0.28))
                gradient(oval(0,0,rx,ry),[ink(0xFFFDF6),ink(0xFFF7EA),ink(0xFFE5C9)],-3,-ry,3,ry)
                if !hasFins || motion.inApp { fill(oval(-0.7,-ry*0.52,rx*0.57,ry*0.31),ink(0xFFFFFF,0.64)) }
            }
            if expression > 0.5 {
                context.setAlpha(smooth(0.5,0.65,expression))
                let arc = CGMutablePath()
                arc.start(-7,1.8*bend)
                arc.quad(0,-9.6*bend,7,1.8*bend)
                let stroke = arc.copy(strokingWithWidth:2.6+2*abs(bend),lineCap:.round,lineJoin:.round,miterLimit:2)
                fill(stroke,ink(0xFFF7E6))
            }
            if hearts > 0 {
                context.setAlpha(hearts)
                heart(0,0,hearts)
            }
        }
    }
}

// MARK: - 02 Wings

nonisolated extension MiMarkFrame {
    struct Swim {
        var x = 0.0, y = 0.0, roll = 0.0, yaw = 0.0
        var size = 1.0, stretch = 1.0
        var left = 0.0, right = 0.0, tail = 0.0
        var gazeX = 0.0, gazeY = 0.0, blink = 0.0, joy = 0.0, wink = 0.0
        var charge = 0.0, sleep = 0.0
    }

    // Each side is part of the same surface. The two handles at each bend
    // share one tangent, even at the crest of a wing beat.
    struct Fin {
        let shoulder: CGPoint
        let tangent: CGPoint
        let leading: CGPoint
        let front: CGPoint
        let trailing: CGPoint
        let back: CGPoint
        let lift: Double

        init(_ beat: Double) {
            let up = miSmoothStep(0, 1.94, beat)
            let down = miSmoothStep(0, 1.15, -beat)
            lift = up - down
            shoulder = CGPoint(x: 20.8 + 7.3*up - 2*down, y: 31.6 + 2.8*up - down)
            tangent = CGPoint(x: -5.5 + 0.3*up, y: 8.4 - 1.8*up + 1.2*down)
            leading = CGPoint(x: 4.8 + 5.4*up + 4.4*down, y: 51.8 - 15.1*beat)
            front = CGPoint(x: -0.56 - 1.64*up + 0.96*down, y: 2.08 - 3.26*up + 0.32*down)
            trailing = CGPoint(x: 7.3 - 0.5*up + 5.5*down, y: leading.y + 3.88 - 1.6*up - 1.2*down)
            back = CGPoint(x: 2.32 - 2.1*up - 0.25*down, y: 0.53 + 2.49*up - 0.91*down)
        }
    }

    func drawRay(_ s: Swim) {
        let body = CGMutablePath()
        let l = Fin(s.left), r = Fin(s.right)
        let edgeOn = 1-smooth(0,0.72,abs(cos(s.yaw)))
        let tail = s.tail
        let tip = tail+29*edgeOn
        body.start(50,28.5)
        body.cubic(41,28.5,36.4,24.8,39.8,17.4)
        body.cubic(41.1,14.57,40.2,13.3,36.9,14.4)
        body.cubic(28.8,17.1,l.shoulder.x-l.tangent.x*0.82,l.shoulder.y-l.tangent.y*0.82,
                   l.shoulder.x,l.shoulder.y)
        body.cubic(l.shoulder.x+l.tangent.x,l.shoulder.y+l.tangent.y,
                   l.leading.x-l.front.x*3.6,l.leading.y-l.front.y*3.6,l.leading.x,l.leading.y)
        body.cubic(l.leading.x+l.front.x,l.leading.y+l.front.y,
                   l.trailing.x-l.back.x,l.trailing.y-l.back.y,l.trailing.x,l.trailing.y)
        body.cubic(l.trailing.x+l.back.x*(3.25+l.lift),l.trailing.y+l.back.y*(3.25+l.lift),
                   19.2-3*l.lift,63.4-3*l.lift,25.4,68.2)
        body.cubic(30.98+5*edgeOn+2.7*l.lift,72.52+5*edgeOn+2.7*l.lift,
                   25.8+tail+20*edgeOn,78.5,21.6+tip,83.1)
        body.cubic(19.5+tip,85.4,20.6+tip,86.94,23.3+tip,86.4)
        body.cubic(35.8+tail+21*edgeOn,83.9,40.5+14*edgeOn,77.9,51.3+6*edgeOn,77.2)
        body.cubic(60.56,76.6,68.4-3*r.lift,73+3*r.lift,74.6,68.2)
        body.cubic(80.8+3*r.lift,63.4-3*r.lift,100-r.trailing.x-r.back.x*(3.25+r.lift),
                   r.trailing.y+r.back.y*(3.25+r.lift),100-r.trailing.x,r.trailing.y)
        body.cubic(100-r.trailing.x+r.back.x,r.trailing.y-r.back.y,
                   100-r.leading.x-r.front.x,r.leading.y+r.front.y,100-r.leading.x,r.leading.y)
        body.cubic(100-r.leading.x+r.front.x*3.6,r.leading.y-r.front.y*3.6,
                   100-r.shoulder.x-r.tangent.x,r.shoulder.y+r.tangent.y,100-r.shoulder.x,r.shoulder.y)
        body.cubic(100-r.shoulder.x+r.tangent.x*0.82,r.shoulder.y-r.tangent.y*0.82,71.2,17.1,63.1,14.4)
        body.cubic(59.8,13.3,58.9,14.57,60.2,17.4)
        body.cubic(63.6,24.8,59,28.5,50,28.5)
        body.closeSubpath()
        let angle = sin(s.yaw)
        let shade = max(0,-cos(s.yaw))
        gradient(body,[ink(0x84DDFF),ink(0x499EFF),ink(0x2167F7),ink(0x203BCD)],
                 38-angle*21,14,54,84,locations:[0,0.35,0.69,1])
        layer {
            context.addPath(body)
            context.clip()
            glow(l.leading.x+2,l.leading.y,26,0x68ECFF,0.34*abs(l.lift))
            glow(98-r.leading.x,r.leading.y,26,0x68ECFF,0.34*abs(r.lift))
            if motion.inApp { glaze(body, pose: s) }
            fill(body,ink(0x191D8C,shade*0.43))
            glow(50,27,42,0xCCFDFF,s.charge)
            glow(50+32*angle,38,32,0x87EEFF,0.6*abs(angle))
        }
        let edge = body.copy(strokingWithWidth: 1.25, lineCap: .round, lineJoin: .round, miterLimit: 2)
        gradient(edge,[ink(0xDAF6FF),ink(0x78DBFF,0.55),ink(0x9898FF,0.6)],28,14,45,86)
        layer {
            context.addPath(body)
            context.clip()
            for side in [-1.0, 1.0] {
                if motion == .search && side > 0 { continue } // Enlarged eye is drawn inside the lens.
                let visibility = smooth(-0.15,0.47,cos(s.yaw+side*0.42))*smooth(0,0.22,cos(s.yaw))
                guard visibility > 0 else { continue }
                let x = 50 + 12.1*side*cos(s.yaw) + 28*angle + s.gazeX
                let joy = max(s.joy,side > 0 ? s.wink : 0)
                eye(x:x, y:46+s.gazeY, side:side, open:(1-s.blink)*(1-joy), joy:joy, sleep:s.sleep, width:visibility)
            }
        }
    }

}
