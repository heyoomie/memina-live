import CoreGraphics
import Foundation

/// One envelope per burst of edits. Only the time and a bounded column reach the artwork.
nonisolated struct MiTypingMotion {
    struct Sample {
        var energy = 0.0
        var travel = 0.0
        var angle = 0.0
        var blink = 0.0
    }

    static let settlingTime = 1.24
    let time: TimeInterval
    private let origin: Sample
    private let strength: Double
    private let target: Double

    init(previous: Self?, column: Int, now: TimeInterval) {
        time = now
        origin = previous?.sample(at: now) ?? Sample()
        let interval = previous.map { now - $0.time } ?? 1
        strength = 0.58 + 0.42 * (1 - miSmoothStep(0.09, 0.44, interval))
        target = miSmoothStep(0, 32, Double(column))
    }

    func sample(at now: TimeInterval) -> Sample {
        let age = max(0, now - time)
        guard age < Self.settlingTime else { return Sample() }
        let rise = miSmoothStep(0, 0.14, age)
        let follow = miSmoothStep(0, 0.22, age)
        let release = 1 - miSmoothStep(0.38, Self.settlingTime, age)
        // Carry the current beat through quick edits. Interrupting a blink reopens the eyes gently.
        return Sample(
            energy: (origin.energy + (strength - origin.energy) * rise) * release,
            travel: (origin.travel + (target - origin.travel) * follow) * release,
            angle: origin.angle + 6.4 * age,
            blink: origin.blink * (1 - rise) + miSmoothStep(0.65, 0.73, age) * (1 - miSmoothStep(0.73, 0.86, age))
        )
    }

}

// Mi uses the Wings silhouette. Light follows the same outline
// at every pose so it can't form a second fin as the tips move.
nonisolated extension MiMarkFrame {
    func glaze(_ body: CGPath, pose s: Swim) {
        let light = 0.6*s.gazeX - 0.38*s.roll + 3*(s.right-s.left)
        gradient(body, [ink(0x99E8FF,0.12), ink(0x2562FE,0.09), ink(0x312AB4,0.46), ink(0x305BFE,0.2)],
                 46+light,38,0,0,locations:[0,0.45,0.83,1],radius:48)
        let band = body.copy(strokingWithWidth:9,lineCap:.round,lineJoin:.round,miterLimit:2)
        gradient(band, [ink(0x2447CC,0.28), ink(0x1745DA,0.04), ink(0x5ADCFF,0.42)],
                 34+light,13,51,81,locations:[0,0.48,1])
        glow(26+light,27,24,0xA6FBFF,0.32)
        glow(73+light,78,26,0x45CEFF,0.58)
        glow(19,87,20,0x8977FF,0.69)
        let lip = body.copy(strokingWithWidth:3.3,lineCap:.round,lineJoin:.round,miterLimit:2)
        gradient(lip,[ink(0xF5FFFF,0.82),ink(0x85DDFF,0.05),ink(0x69EFFF,0.48)],25,14,52,79)
        // The softbox and the low blue reflection have different curvatures.
        let glint = CGMutablePath()
        glint.start(20+3*s.left,40)
        glint.cubic(25+3*s.left,32,28,23,36,19)
        let glintStroke = glint.copy(strokingWithWidth:2.35,lineCap:.round,lineJoin:.round,miterLimit:2)
        gradient(glintStroke,[ink(0xBAF4FF,0),ink(0xF2FFFF,0.77),ink(0xEAFFFF,0)],22,39+light,35,18+light)
        let base = CGMutablePath()
        base.start(39,77)
        base.cubic(49,71,61,77,76,62-2*s.right)
        gradient(base.copy(strokingWithWidth:1.75,lineCap:.round,lineJoin:.round,miterLimit:2),
                 [ink(0x8DEBFF,0),ink(0xABF9FF,0.58),ink(0x8CEBFF,0)],40-light,77,76-light,65)
        layer {
            context.translateBy(x:68+light*0.22,y:25.6)
            context.rotate(by:-0.56)
            fill(oval(0,0,1.14,2.7),ink(0xDEFCFF,0.63))
        }
    }

    func appScene() {
        let s = appPose()
        layer {
            pose(x:s.x, y:s.y, tilt:s.roll, width:s.size, height:s.size*s.stretch)
            drawRay(s)
        }
        switch motion {
        case .voice: listening()
        case .thinking: thinking()
        case .ready: sparkle(78,23,7.3*pulse(t,0.12,0.41,0.77),t*1.7)
        case .people: contactCard()
        case .talks: recording()
        case .search: magnifier(s)
        default: break
        }
    }
}

nonisolated private extension MiMarkFrame {
    var energy: Double {
        if let voiceLevel { return min(1,max(0,voiceLevel)) }
        return 0.47 + 0.29*sin(3*turn*t) + 0.21*sin(5*turn*t)
    }

    func appPose() -> Swim {
        let a = turn*t
        let lift = 0.5-0.5*cos(a)
        let wave = sin(a)
        var s = Swim()
        switch motion {
        case .idle:
            s.left = 0.39*wave
            s.right = 0.36*wave-0.08*lift
            s.y = -3.4*lift
            s.tail = -3.6*lift
            s.roll = 3.2*wave
            s.gazeX = -2.6*pulse(t,0.25,0.46,0.74)
            s.blink = pulse(t,0.628,0.658,0.7)
        case .welcome:
            let coil = pulse(t,0,0.105,0.22)
            let lean = smooth(0.06,0.32,t)*(1-smooth(0.55,0.94,t))
            let nod = pulse(t,0.57,0.74,0.97)
            s.gazeX = 2.8*pulse(t,0,0.19,0.45)
            s.gazeY = 2.6*nod
            s.x = -3*lean
            s.y = 4*coil - 4.1*lean + 2.6*nod
            s.size = 1 - 0.052*lean
            s.roll = -10*lean + 3*nod
            s.stretch = 1-0.1*coil-0.05*nod
            s.left = -0.5*lean
            s.right = lean*(1.16+0.58*cos(turn*4.4*(t-0.294)))
            s.tail = -5*lean
            s.wink = smooth(0.22,0.32,t)*(1-smooth(0.53,0.645,t))
        case .focus:
            let seconds = t * motion.duration
            let edit = typing ?? MiTypingMotion.Sample()
            let look = smooth(0,0.19,seconds) * (1-smooth(2.94,3.2,seconds))
            let lean = smooth(0.03,0.36,seconds) * (1-smooth(2.83,3.2,seconds))
            let turn = edit.travel * lean
            let beat = edit.energy * lean
            let flap = sin(edit.angle)
            let lift = sin(edit.angle - 0.84)
            // The gaze leads. The far wing, body and tail follow in sequence.
            s.gazeX = (-4.4 + 9.2*edit.travel) * look
            s.gazeY = 6.1*look + 1.6*beat*lift
            s.x = -2.1*lean + 4.3*turn
            s.y = 4.8*lean - beat*(1.9 + 2.95*lift)
            s.roll = 9*lean - 15*turn + 3.3*beat*flap
            s.left = 0.55*lean - 0.61*turn + 0.51*beat*flap
            s.right = -0.28*lean + 0.72*turn + 0.49*beat*sin(edit.angle - 0.43)
            s.tail = 3.5*lean - 5.7*turn + 3.1*beat*sin(edit.angle - 1.6)
            s.stretch = 1 - 0.045*beat*lift
            s.blink = edit.blink
        case .voice:
            s.size = 0.85
            s.x = -5
            s.y = 4 - 3*energy
            s.roll = -11+4*energy
            s.gazeX = 4
            s.gazeY = -2
            s.left = -0.45*energy
            s.right = 0.19+0.9*energy
            s.charge = 0.39*energy
            s.tail = -4*energy
            s.blink = pulse(t,0.82,0.868,0.93)
        case .thinking:
            s.x = -3
            s.y = 6 - 2*lift
            s.size = 0.86
            s.roll = -8+6*lift
            s.gazeX = 2.2+3.3*wave
            s.gazeY = -4
            s.left = 0.28*wave
            s.right = 0.3*wave
            s.tail = -3*lift
            s.blink = pulse(t,0.73,0.761,0.816)
        case .ready:
            let nod = pulse(t,0.06,0.28,0.493)
            let up = pulse(t,0.31,0.54,0.93)
            s.y = 6.7*nod-4.1*up
            s.stretch = 1-0.124*nod
            s.size = 1-0.035*up
            s.roll = -6.4*up
            s.left = -0.34*nod+0.95*up
            s.right = s.left
            s.tail = 3.5*up
            s.joy = smooth(0.045,0.23,t)*(1-smooth(0.49,0.765,t))
            s.charge = up*0.6
        default:
            s.size = 0.843
            s.x = -7
            s.y = -5 - 2.8*lift
            s.roll = -7+3*wave
            s.left = 0.21+0.42*wave
            s.right = -0.12-0.25*wave
            s.tail = 2.5*wave
            s.gazeX = 2.8+1.6*lift
            s.gazeY = 1.2+2.6*lift
            s.blink = pulse(t,0.735,0.768,0.81)
            switch motion {
            case .people:
                s.wink = smooth(0.34,0.411,t)*(1-smooth(0.52,0.629,t))
            case .talks:
                s.roll = -8 - 7*lift
                s.gazeY = 2.6+3*lift
                s.right = -0.15 - 0.54*lift
            case .search:
                s.x = -5.4+3.5*wave
                s.y = 1-2*lift
                s.roll = -7+9*wave
                s.gazeX = 3.4+3*wave
                s.gazeY = 1.65-3.3*lift
            default: break
            }
        }
        return s
    }

    func listening() {
        for j in 0..<2 {
            let f = Double(j)
            let arc = CGMutablePath()
            let x = 81 + 7*f
            let y = 21 - 5*f
            arc.start(x,y)
            arc.quad(x+5.9+3.2*f, y+5, x+5+3.4*f, y+11+5*f)
            let amount = smooth(0.04+0.24*f,0.46+0.32*f,energy)
            line(arc,ink(0x9DE7FF,0.17+0.83*amount),2.25+1.45*amount)
        }
    }

    func thinking() {
        for i in 0..<3 {
            let f = Double(i)
            let cycle = 0.5+0.5*cos(turn*(t-f*0.21))
            let x = 61+12*f
            let y = 17-3.7*cycle - 1.2*f
            let r = 3.35+0.95*cycle
            fill(oval(x,y,r,r),ink(0xC5F5FF,0.28+0.72*cycle))
        }
    }

    // Small scene elements stay attached to the gesture, with a little follow-through.
    func prop(_ x: Double, _ y: Double, tilt: Double, _ draw: () -> Void) {
        layer {
            context.translateBy(x:x,y:y)
            context.rotate(by:tilt * .pi / 180)
            draw()
        }
    }

    func tile(_ width: Double, _ height: Double, _ radius: Double) -> CGPath {
        CGPath(roundedRect: CGRect(x:-width/2,y:-height/2,width:width,height:height),
               cornerWidth:radius,cornerHeight:radius,transform:nil)
    }

    func glassTile(_ w: Double, _ h: Double, radius: Double) {
        let path = tile(w,h,radius)
        gradient(path,[ink(0x6199F3),ink(0x183D9A),ink(0x102164)],-w/2,-h/2,w/3,h/2)
        gradient(path.copy(strokingWithWidth:1.15,lineCap:.round,lineJoin:.round,miterLimit:2),
                 [ink(0xCEF8FF),ink(0x749AFF),ink(0x716FEB)],0,-h/2,4,h/2)
    }

    func contactCard() {
        let f = pulse(t,0.154,0.44,0.86)
        prop(70,71-1.6*f,tilt:-12-7*f) { glassTile(31,35,radius:5) }
        prop(74+1.5*f,72-3.1*f,tilt:9+5.4*f) {
            let paper = tile(32,36,4.7)
            gradient(paper,[ink(0xFFFEF6),ink(0xDCEBFF),ink(0xB4C7F6)],-11,-16,11,18)
            line(paper,ink(0xFFFFFF,0.85),0.82)
            prop(0,-2,tilt:0) {
                let frame = tile(26,25,2.9)
                gradient(frame,[ink(0x6ADBFF),ink(0x4079EC),ink(0x3648BD)],-11,-12,8,11)
                layer {
                    context.addPath(frame)
                    context.clip()
                    fill(oval(0,14.4,11.2,10.5),ink(0xD3EDFF))
                    gradient(oval(0,-3.3,5.75,5.75),[ink(0xFFFFFF),ink(0xD5F9FF)],0,-8,0,3)
                }
            }
        }
        prop(86,81-1.2*f,tilt:-6+11*f) { heart(0,0,0.82+0.12*f) }
        sparkle(85,51-6*f,4.2*pulse(t,0.315,0.41,0.602),0.3)
    }

    func recording() {
        let f = sin(turn*t)
        prop(68,69.5+1.65*f,tilt:6-2*f) {
            glassTile(52,29,radius:14.5)
            let live = smooth(0,0.24,t)*(1-smooth(0.74,1,t))
            for n in -3...3 {
                let i = Double(n)
                let x = i*5.45
                let beat = 0.5+0.5*sin(3*turn*t - i*1.04)
                let rest = [1.2,4.1,7.7,3.3,6.35,3.9,1.3][n+3]
                let h = rest*(1-live) + live*(1.1 + (7.5-abs(i)*1.68)*beat)
                let bar = CGMutablePath()
                bar.start(x,-h)
                bar.addLine(to:CGPoint(x:x,y:h))
                line(bar,ink(n < 0 ? 0xA3EFFF : 0xF9FEFF),2.85)
            }
        }
    }

    func magnifier(_ s: Swim) {
        let angle = s.roll * .pi / 180
        let dx = (12.1+s.gazeX)*s.size
        let dy = (-4+s.gazeY)*s.size
        let x = 50+s.x+dx*cos(angle)-dy*sin(angle)
        let y = 50+s.y+dx*sin(angle)+dy*cos(angle)
        prop(x,y,tilt:s.roll*0.68) {
            let handle = CGMutablePath()
            handle.start(12,13)
            handle.addLine(to:CGPoint(x:30,y:31))
            line(handle,ink(0xA9CBFF),6.2)
            line(handle,ink(0x275BBF),4.4)
            let grip = CGMutablePath()
            grip.start(18,19)
            grip.addLine(to:CGPoint(x:30,y:31))
            line(grip,ink(0x5173DC),7.3)
            line(grip,ink(0x87B3FF),2.7)
            let lens = oval(0,0,16.3,16.3)
            gradient(lens,[ink(0x99EDFF,0.37),ink(0x2974F5,0.26),ink(0x9FE5FF,0.41)],-7,-14,8,15)
            layer {
                context.scaleBy(x:1.24,y:1.24)
                eye(x:0,y:0,side:1,open:(1-s.blink)*s.size,width:s.size)
            }
            line(lens,ink(0x0C2A78),4.45)
            gradient(lens.copy(strokingWithWidth:3.3,lineCap:.round,lineJoin:.round,miterLimit:2),
                     [ink(0xFFFFFF),ink(0x8ADFFF),ink(0x4C8EFE),ink(0xAFFAFF)],-8,-15,8,15)
            let spec = CGMutablePath()
            spec.start(-11,-3.2)
            spec.quad(-10,-8,-5.5,-10.2)
            line(spec,ink(0xE2FFFF),1.86)
        }
    }

}
