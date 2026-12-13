import SwiftUI

struct HourglassView: View {
    /// The elapsed fraction of the scheduled daytime or nighttime period.
    let progress: Double
    let isDay: Bool
    let animated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let elapsed = CGFloat(progress.isFinite ? min(max(progress, 0), 1) : 0)
        let palette = GlassPalette(isDay: isDay)
        let bottomLevel = GlassGeometry.level(for: elapsed, upper: false)
        ZStack {
            Canvas { context, size in
                let c = GlassGeometry.fitted(context, size)
                GlassArt.drawFrame(c, palette)
                GlassArt.drawVessel(c)
                if elapsed < 1 {
                    GlassArt.drawSand(c, palette, upper: true,
                                      level: GlassGeometry.level(for: 1 - elapsed, upper: true))
                }
                if elapsed > 0 {
                    GlassArt.drawSand(c, palette, upper: false, level: bottomLevel)
                }
            }

            if elapsed > 0 && elapsed < 1 {
                if animated && !reduceMotion && scenePhase == .active {
                    TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { tick in
                        stream(palette, end: bottomLevel, time: tick.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    stream(palette, end: bottomLevel, time: nil)
                }
            }

            // Keep the falling sand inside the glass and behind the front lip of its base.
            Canvas { context, size in
                let c = GlassGeometry.fitted(context, size)
                GlassArt.drawReflections(c)
                GlassArt.drawCap(c, palette, top: true)
                GlassArt.drawCap(c, palette, top: false)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func stream(_ palette: GlassPalette, end: CGFloat, time: TimeInterval?) -> some View {
        Canvas { context, size in
            let c = GlassGeometry.fitted(context, size)
            GlassArt.drawStream(c, palette, end: end, time: time)
        }
    }
}

private struct GlassPalette {
    let sand: [Color]
    let metal: [Color]
    let grain: Color
    let grainEdge: Color

    init(isDay: Bool) {
        if isDay {
            sand = [0xA75E29, 0xF4C680, 0xEAB168, 0xD39349, 0x9E602F].map(glassColor)
            metal = [0x5B463A, 0xD0AE89, 0xF8E5C2, 0xB5916F, 0x8E715F, 0xD2B18F, 0x695245].map(glassColor)
            grain = glassColor(0xFFD480)
            grainEdge = glassColor(0x804619)
        } else {
            sand = [0x416888, 0xB7DDEF, 0x9FC5E2, 0x7D9CBF, 0x516B91].map(glassColor)
            metal = [0x39485C, 0x93A6BA, 0xD6E5ED, 0x8191A5, 0x5D6D80, 0xA7BAC9, 0x424C60].map(glassColor)
            grain = glassColor(0xD8F2FF)
            grainEdge = glassColor(0x456884)
        }
    }
}

private func glassColor(_ rgb: Int) -> Color {
    Color(red: Double((rgb >> 16) & 255) / 255,
          green: Double((rgb >> 8) & 255) / 255,
          blue: Double(rgb & 255) / 255)
}

private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private enum GlassGeometry {
    static let midX: CGFloat = 125
    static let neck: CGFloat = 178
    static let top: CGFloat = 35
    static let bottom: CGFloat = 321
    static let topSlope: CGFloat = -0.075
    static let bottomSlope: CGFloat = 0.34

    static func fitted(_ context: GraphicsContext, _ size: CGSize) -> GraphicsContext {
        var c = context
        let scale = min(size.width / 250, size.height / 356)
        c.translateBy(x: (size.width - 250 * scale) / 2, y: (size.height - 356 * scale) / 2)
        c.scaleBy(x: scale, y: scale)
        return c
    }

    // Coordinates are (radius, height). Mirror this profile at the throat for the lower bulb.
    private static let spans: [(CGPoint, CGPoint, CGPoint, CGPoint)] = [
        (point(60, 35), point(70, 37), point(77, 47), point(77, 69)),
        (point(77, 69), point(77, 99), point(62, 117), point(37, 137)),
        (point(37, 137), point(18, 152), point(4, 161), point(4, 175)),
        (point(4, 175), point(4, 176), point(4, 177), point(4, 178))
    ]

    static let bulb: Path = {
        func vertex(_ v: CGPoint, _ right: Bool, _ upper: Bool) -> CGPoint {
            point(midX + (right ? v.x : -v.x), upper ? v.y : 2 * neck - v.y)
        }
        var path = Path()
        path.move(to: vertex(spans[0].0, true, true))
        for (_, b, c, d) in spans {
            path.addCurve(to: vertex(d, true, true), control1: vertex(b, true, true), control2: vertex(c, true, true))
        }
        for (a, b, c, _) in spans.reversed() {
            path.addCurve(to: vertex(a, true, false), control1: vertex(c, true, false), control2: vertex(b, true, false))
        }
        path.addLine(to: vertex(spans[0].0, false, false))
        for (_, b, c, d) in spans {
            path.addCurve(to: vertex(d, false, false), control1: vertex(b, false, false), control2: vertex(c, false, false))
        }
        for (a, b, c, _) in spans.reversed() {
            path.addCurve(to: vertex(a, false, true), control1: vertex(c, false, true), control2: vertex(b, false, true))
        }
        path.closeSubpath()
        return path
    }()

    private static let radii: [CGFloat] = {
        var samples: [CGPoint] = []
        for (a, b, c, d) in spans {
            for step in 0..<48 {
                let t = CGFloat(step) / 48
                let s = 1 - t
                let w = (s*s*s, 3*s*s*t, 3*s*t*t, t*t*t)
                samples.append(point(w.0*a.x + w.1*b.x + w.2*c.x + w.3*d.x,
                                     w.0*a.y + w.1*b.y + w.2*c.y + w.3*d.y))
            }
        }
        samples.append(point(4, neck))
        var i = 0
        return (0..<Int(neck - top)).map { row in
            let y = top + CGFloat(row) + 0.5
            while i + 1 < samples.count - 1 && samples[i + 1].y < y { i += 1 }
            let a = samples[i], b = samples[i + 1]
            return a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
        }
    }()

    private struct FillTable {
        let start: CGFloat
        let volume: [CGFloat]
    }

    // Integrate circular cross sections for a fraction of chamber volume. A height-based
    // percentage would move far too much sand near the widest part of the glass.
    private static func makeTable(upper: Bool) -> FillTable {
        let start = upper ? top : neck - 30
        let stop = upper ? neck + 7 : bottom
        let slope = upper ? topSlope : bottomSlope
        let volume = (0...Int(stop - start)).map { step -> CGFloat in
            let apex = start + CGFloat(step)
            var sum: CGFloat = 0
            for (row, radius) in radii.enumerated() {
                let y = upper ? top + CGFloat(row) + 0.5 : bottom - CGFloat(row) - 0.5
                if upper {
                    let inner = min(radius, max(0, (apex - y) / -slope))
                    sum += radius * radius - inner * inner
                } else {
                    let outer = min(radius, max(0, (y - apex) / slope))
                    sum += outer * outer
                }
            }
            return sum
        }
        return FillTable(start: start, volume: volume)
    }

    private static let upperFill = makeTable(upper: true)
    private static let lowerFill = makeTable(upper: false)
    private static let charge = radii.reduce(CGFloat(0)) { $0 + $1 * $1 } * 0.82

    static func level(for fraction: CGFloat, upper: Bool) -> CGFloat {
        let table = upper ? upperFill : lowerFill
        let target = fraction * charge
        var lo = 0
        var hi = table.volume.count - 1
        while hi - lo > 1 {
            let middle = (lo + hi) / 2
            if table.volume[middle] > target { lo = middle } else { hi = middle }
        }
        let delta = table.volume[lo] - table.volume[hi]
        let offset = delta > 0 ? (table.volume[lo] - target) / delta : 0
        return table.start + CGFloat(lo) + min(max(offset, 0), 1)
    }
}

private enum GlassArt {
    private static let white = Color.white
    private static let black = Color.black

    private static func linear(_ colors: [Color], _ a: CGPoint, _ b: CGPoint) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: colors), startPoint: a, endPoint: b)
    }

    private static func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
    }

    static func drawFrame(_ c: GraphicsContext, _ p: GlassPalette) {
        // A transparent contact shadow works over both the dusk and daylight backgrounds.
        var floor = c
        floor.translateBy(x: 125, y: 336)
        floor.scaleBy(x: 1, y: 0.105)
        floor.fill(ellipse(-116, -116, 232, 232),
                   with: .radialGradient(Gradient(colors: [black.opacity(0.40), black.opacity(0.19), .clear]),
                                         center: .zero, startRadius: 1, endRadius: 116))

        for x in [CGFloat(39), 211] {
            let rail = Path(roundedRect: CGRect(x: x - 1.8, y: 36, width: 3.6, height: 284), cornerRadius: 1.8)
            c.fill(rail, with: linear([p.metal[0], p.metal[2], p.metal[3], p.metal[6]],
                                      point(x - 1.8, 0), point(x + 1.8, 0)))
            for y in [CGFloat(38), 309] {
                c.fill(Path(roundedRect: CGRect(x: x - 2.8, y: y, width: 5.6, height: 9), cornerRadius: 1.5),
                       with: linear(p.metal, point(x - 2.8, 0), point(x + 2.8, 0)))
            }
        }
    }

    static func drawVessel(_ c: GraphicsContext) {
        let shape = GlassGeometry.bulb
        c.fill(shape, with: linear([glassColor(0xA8CDDA).opacity(0.23), white.opacity(0.11),
                                    glassColor(0xB8D3E4).opacity(0.045), white.opacity(0.02),
                                    glassColor(0xA0C3D5).opacity(0.13), white.opacity(0.25)],
                                   point(47, 0), point(203, 0)))
        c.stroke(shape, with: .color(glassColor(0x293948).opacity(0.50)), lineWidth: 2.4)
    }

    static func drawCap(_ c: GraphicsContext, _ p: GlassPalette, top: Bool) {
        let y: CGFloat = top ? 26 : 320
        var band = Path()
        band.move(to: point(30, y))
        band.addQuadCurve(to: point(220, y), control: point(125, y + 9))
        band.addLine(to: point(220, y + 8))
        band.addQuadCurve(to: point(214, y + 12), control: point(220, y + 10.5))
        band.addQuadCurve(to: point(36, y + 12), control: point(125, y + 22))
        band.addQuadCurve(to: point(30, y + 8), control: point(30, y + 10.5))
        band.closeSubpath()
        let topFace = ellipse(30, y - 6, 190, 12)
        c.fill(topFace, with: linear([p.metal[4], p.metal[2], p.metal[5]], point(125, y - 6), point(125, y + 6)))
        c.fill(band, with: linear(p.metal, point(30, y), point(220, y)))
        c.fill(band, with: linear([white.opacity(0.14), .clear, black.opacity(0.33)], point(0, y), point(0, y + 17)))
        var lip = Path()
        lip.move(to: point(30.5, y))
        lip.addQuadCurve(to: point(219.5, y), control: point(125, y + 12))
        c.stroke(lip, with: .color(white.opacity(0.66)), lineWidth: 0.85)
        var groove = Path()
        groove.move(to: point(32, y + 8))
        groove.addQuadCurve(to: point(218, y + 8), control: point(125, y + 19))
        c.stroke(groove, with: .color(black.opacity(0.28)), lineWidth: 0.9)
    }

    private static let grainTextures: [Path] = {
        var state: UInt32 = 0x5A17C2
        func sample() -> CGFloat {
            state = state &* 1_664_525 &+ 1_013_904_223
            return CGFloat(state) / CGFloat(UInt32.max)
        }
        var paths = [Path(), Path(), Path()]
        for i in 0..<1750 {
            let x = 47 + 156 * sample()
            let y = 35 + 286 * sample()
            let r = 0.34 + 0.66 * sample()
            paths[i % paths.count].addEllipse(in: CGRect(x: x, y: y, width: r, height: r * 0.75))
        }
        return paths
    }()

    static func drawSand(_ context: GraphicsContext, _ p: GlassPalette, upper: Bool, level: CGFloat) {
        var c = context
        c.clip(to: GlassGeometry.bulb)
        let y = upper ? GlassGeometry.top : GlassGeometry.neck
        let stop = upper ? GlassGeometry.neck : GlassGeometry.bottom
        c.clip(to: Path(CGRect(x: 45, y: y, width: 160, height: stop - y)))
        let slope = upper ? GlassGeometry.topSlope : GlassGeometry.bottomSlope
        var surface = Path()
        surface.move(to: point(45, level + 80 * slope))
        surface.addLine(to: point(123, level + 2 * slope))
        surface.addQuadCurve(to: point(127, level + 2 * slope), control: point(125, level - 0.5 * slope))
        surface.addLine(to: point(205, level + 80 * slope))
        var heap = surface
        heap.addLine(to: point(205, stop + 10))
        heap.addLine(to: point(45, stop + 10))
        heap.closeSubpath()
        c.clip(to: heap)
        c.fill(heap, with: linear(p.sand, point(47, 0), point(203, 0)))
        c.fill(heap, with: linear([white.opacity(0.15), .clear, black.opacity(0.18)],
                                  point(125, level), point(125, stop)))
        let inks = [white.opacity(0.55), black.opacity(0.3), white.opacity(0.24)]
        for (i, texture) in grainTextures.enumerated() {
            c.fill(texture, with: .color(inks[i]))
        }
        c.stroke(surface, with: .color(white.opacity(0.55)), lineWidth: 1.6)
    }

    static func drawReflections(_ context: GraphicsContext) {
        var c = context
        c.clip(to: GlassGeometry.bulb)
        // Bent softbox reflections follow the curved surface of each glass chamber.
        for upper in [true, false] {
            var g = c
            if !upper {
                g.translateBy(x: 0, y: 356)
                g.scaleBy(x: 1, y: -1)
            }
            var strip = Path()
            strip.move(to: point(69, 42))
            strip.addCurve(to: point(73, 114), control1: point(48, 55), control2: point(51, 89))
            strip.addCurve(to: point(65, 65), control1: point(65, 101), control2: point(60, 79))
            strip.addQuadCurve(to: point(78, 43), control: point(68, 50))
            strip.closeSubpath()
            g.fill(strip, with: linear([white.opacity(0.56), white.opacity(0.26), white.opacity(0.05)],
                                       point(62, 45), point(68, 114)))
            var rim = Path()
            rim.move(to: point(191, 52))
            rim.addCurve(to: point(157, 136), control1: point(208, 91), control2: point(178, 119))
            g.stroke(rim, with: .color(white.opacity(0.44)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        c.stroke(GlassGeometry.bulb, with: linear([white.opacity(0.85), white.opacity(0.26), white.opacity(0.82)],
                                                  point(47, 0), point(202, 0)), lineWidth: 2.15)
    }

    // Gaps between small groups of grains make the fall readable at 24 frames per second.
    private static let releasePhases: [CGFloat] = [0, 0.045, 0.15, 0.26, 0.29, 0.43, 0.54, 0.60, 0.72, 0.84, 0.89]

    static func drawStream(_ context: GraphicsContext, _ p: GlassPalette, end: CGFloat, time: TimeInterval?) {
        let start = GlassGeometry.neck - 1
        let apex = min(GlassGeometry.bottom, end)
        let length = apex - start
        guard length > 1 else { return }

        var c = context
        c.clip(to: GlassGeometry.bulb)
        let centre = GlassGeometry.midX
        var thread = Path()
        thread.move(to: point(centre, start))
        thread.addLine(to: point(centre, apex))
        // A copper or blue edge keeps the fine central stream visible against either sky.
        c.stroke(thread, with: .color(p.grainEdge.opacity(0.76)), lineWidth: 2.8)
        c.stroke(thread, with: .color(p.grain.opacity(0.85)), lineWidth: 1.25)

        let cycle: CGFloat = 1.25
        let clock = CGFloat((time ?? 0.53).truncatingRemainder(dividingBy: Double(cycle)))
        let fallTime = 0.86 * sqrt(length / (GlassGeometry.bottom - start))
        let rollTime: CGFloat = 0.32
        for (index, release) in releasePhases.enumerated() {
            let age = (clock + cycle - cycle * release).truncatingRemainder(dividingBy: cycle)
            let lane = CGFloat((index * 7) % 11 - 5) / 5
            let landingX = 1.8 * lane
            let landingY = apex + abs(landingX) * GlassGeometry.bottomSlope
            let width: CGFloat = 2.0 + 0.38 * CGFloat(index % 3)
            let position: CGPoint
            let height: CGFloat
            let opacity: Double

            if age < fallTime {
                let t = age / fallTime
                let drop = t * (0.25 + 0.75 * t)
                position = point(centre + lane * (0.55 * (1 - drop) + 1.8 * drop),
                                 start + (landingY - start) * drop)
                height = width * (0.90 + 0.62 * t)
                opacity = 1
            } else {
                guard time != nil, age < fallTime + rollTime else { continue }
                let t = (age - fallTime) / rollTime
                let side: CGFloat = lane < 0 ? -1 : 1
                let travel = (7 + CGFloat(index % 4) * 1.8) * t * (2 - t)
                let offset = landingX + side * travel
                let surface = apex + abs(offset) * GlassGeometry.bottomSlope
                position = point(centre + offset, surface - 4 * t * (1 - t))
                height = width * 0.85
                opacity = Double(1 - t)
            }
            let grain = ellipse(position.x - width / 2, position.y - height / 2, width, height)
            c.fill(grain, with: .color(p.grain.opacity(opacity)))
            c.stroke(grain, with: .color(p.grainEdge.opacity(0.88 * opacity)), lineWidth: 0.7)
        }
    }
}
