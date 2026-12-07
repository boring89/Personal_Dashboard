import AppKit
import SwiftUI

/// The little animated scene beside each building in the empire list.
///
/// Each scene is drawn into one Canvas from the clock, 12 times a second.
/// A Canvas is a single leaf: repainting it doesn't re-run layout for the
/// rest of the window, which a tree of animated Text/Shape views did (that
/// cost ~30% CPU with eight scenes on screen). Stops when the window closes.
struct BuildingIcon: View {
    let index: Int
    let owned: Int

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var body: some View {
        Group {
            if owned == 0 || reduceMotion {
                Text(GameContent.buildings[index].emoji)
                    .font(.system(size: 28))
                    .opacity(owned == 0 ? 0.5 : 1)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 12)) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    Canvas { g, size in
                        g.translateBy(x: size.width / 2, y: size.height / 2)   // origin at the centre
                        Scenes.draw(index, t: t, in: &g)
                    }
                }
            }
        }
        .frame(width: 48, height: 44)
    }
}

// MARK: - Clock helpers

/// 0 → 1 → 0, smoothly, once per `period` seconds.
private func wave(_ t: Double, _ period: Double, delay: Double = 0) -> Double {
    0.5 - 0.5 * cos(2 * .pi * (t + delay) / period)
}

/// 0 → 1, then back to 0, once per `period` seconds.
private func cycle(_ t: Double, _ period: Double, delay: Double = 0) -> Double {
    let x = (t + delay) / period
    return x - floor(x)
}

private func lerp(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

// MARK: - Scenes

private enum Scenes {
    static func draw(_ i: Int, t: Double, in g: inout GraphicsContext) {
        switch i {
        case 0: monkey(t, &g)
        case 1: agent(t, &g)
        case 2: smoking("🖥️", from: CGPoint(x: 0, y: -12), t, &g)
        case 3: vault(t, &g)
        case 4: dataCenter(t, &g)
        case 5: fusion(t, &g)
        case 6: orbit(t, &g)
        default: dyson(t, &g)
        }
    }

    /// Draw an emoji centred at (x, y), optionally rotated/scaled/faded.
    /// `anchorY` moves the pivot down (e.g. to the bottom edge).
    static func emoji(_ s: String, size: CGFloat, x: Double = 0, y: Double = 0, rotate: Double = 0,
                      scale: Double = 1, opacity: Double = 1, anchorY: Double = 0, in g: inout GraphicsContext) {
        guard opacity > 0.01 else { return }
        g.drawLayer { l in
            l.opacity = opacity
            l.translateBy(x: x, y: y + anchorY)
            if rotate != 0 { l.rotate(by: .degrees(rotate)) }
            if scale != 1 { l.scaleBy(x: scale, y: scale) }
            l.draw(l.resolve(Text(s).font(.system(size: size))), at: CGPoint(x: 0, y: -anchorY), anchor: .center)
        }
    }

    static func circle(_ c: CGPoint, r: Double, _ color: Color, in g: inout GraphicsContext) {
        g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }

    static func glow(_ color: Color, opacity: Double, in g: inout GraphicsContext) {
        g.fill(Path(ellipseIn: CGRect(x: -22, y: -22, width: 44, height: 44)),
               with: .radialGradient(Gradient(colors: [color.opacity(opacity), color.opacity(0)]),
                                     center: .zero, startRadius: 2, endRadius: 22))
    }

    /// 🐒 chomping a banana.
    static func monkey(_ t: Double, _ g: inout GraphicsContext) {
        let b = wave(t, 0.9)
        emoji("🐒", size: 28, scale: lerp(1, 1.06, b), anchorY: 14, in: &g)
        emoji("🍌", size: 14, x: lerp(15, 7, b), y: lerp(8, 2, b), rotate: -15 + 40 * b, scale: lerp(1, 0.85, b), in: &g)
    }

    /// 🤖 bobbing while bits of code float up.
    static func agent(_ t: Double, _ g: inout GraphicsContext) {
        for (text, dx, delay) in [("</>", -8.0, 0.0), ("{ }", 9.0, 0.7)] {
            let p = cycle(t, 1.4, delay: delay)
            g.drawLayer { l in
                l.opacity = 1 - p
                l.draw(l.resolve(Text(text).font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.green.opacity(0.85))),
                       at: CGPoint(x: dx, y: lerp(-6, -22, p)), anchor: .center)
            }
        }
        emoji("🤖", size: 26, y: lerp(2, -2, wave(t, 1.2)), in: &g)
    }

    /// Any emoji with puffs of smoke drifting up from `from`.
    static func smoking(_ s: String, from: CGPoint, _ t: Double, _ g: inout GraphicsContext) {
        emoji(s, size: 26, in: &g)
        for i in 0..<3 {
            let p = cycle(t, 1.8, delay: Double(i) * 0.6)
            g.drawLayer { l in
                l.opacity = 0.85 * (1 - p)
                circle(CGPoint(x: from.x + lerp(0, 6, p), y: from.y + lerp(0, -16, p)),
                       r: 4.5 * lerp(0.4, 1.6, p), Color.gray.opacity(0.75), in: &l)
            }
        }
    }

    /// 🗄️ with coins dropping in.
    static func vault(_ t: Double, _ g: inout GraphicsContext) {
        emoji("🗄️", size: 26, in: &g)
        for (dx, delay) in [(-5.0, 0.0), (5.0, 0.6)] {
            let p = cycle(t, 1.2, delay: delay)
            let fall = p * p
            emoji("🪙", size: 10, x: dx, y: lerp(-22, -4, fall), opacity: 1 - fall, in: &g)
        }
    }

    /// 🏭 smoking from the chimney, with a blinking status light.
    static func dataCenter(_ t: Double, _ g: inout GraphicsContext) {
        smoking("🏭", from: CGPoint(x: -8, y: -12), t, &g)
        g.drawLayer { l in
            l.opacity = 0.25 + 0.75 * wave(t, 1.0)
            circle(CGPoint(x: 12, y: 8), r: 2, .green, in: &l)
        }
    }

    /// ⚛️ spinning with a pulsing glow.
    static func fusion(_ t: Double, _ g: inout GraphicsContext) {
        glow(.cyan, opacity: 0.15 + 0.65 * wave(t, 1.8), in: &g)
        emoji("⚛️", size: 26, rotate: 360 * cycle(t, 3), in: &g)
    }

    /// 🛰️ circling a little 🌍.
    static func orbit(_ t: Double, _ g: inout GraphicsContext) {
        g.stroke(Path(ellipseIn: CGRect(x: -20, y: -20, width: 40, height: 40)),
                 with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        emoji("🌍", size: 18, in: &g)
        let a = 2 * Double.pi * cycle(t, 4)
        emoji("🛰️", size: 12, x: 20 * cos(a), y: 20 * sin(a), in: &g)
    }

    /// ☀️ slowly turning inside a spinning golden ring.
    static func dyson(_ t: Double, _ g: inout GraphicsContext) {
        let turn = cycle(t, 8)
        g.drawLayer { l in
            l.rotate(by: .degrees(360 * turn))
            l.stroke(Path(ellipseIn: CGRect(x: -21, y: -7, width: 42, height: 14)),
                     with: .linearGradient(Gradient(colors: [Gold.light, Gold.mid, Gold.deep]),
                                           startPoint: CGPoint(x: -21, y: 0), endPoint: CGPoint(x: 21, y: 0)),
                     lineWidth: 2)
        }
        glow(Gold.mid, opacity: 0.3 + 0.6 * wave(t, 2.4), in: &g)
        emoji("☀️", size: 26, rotate: 90 * turn, in: &g)
    }
}
