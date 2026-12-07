import AppKit
import SwiftUI

/// The little animated scene beside each building in the empire list.
///
/// Every scene is a pure function of the clock, redrawn by one TimelineView
/// at 15 fps. Free-running SwiftUI `repeatForever` animations redraw at the
/// display's full refresh rate and cost 30–50% CPU with eight of them on
/// screen; this costs a fraction of that, and stops when the window closes.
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
                TimelineView(.animation(minimumInterval: 1.0 / 15)) { ctx in
                    scene(t: ctx.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .frame(width: 48, height: 44)
    }

    @ViewBuilder
    private func scene(t: Double) -> some View {
        switch index {
        case 0: MonkeyEating(t: t)
        case 1: AgentTyping(t: t)
        case 2: SmokingEmoji(t: t, emoji: "🖥️", puffFrom: CGPoint(x: 0, y: -12))
        case 3: VaultCoins(t: t)
        case 4: DataCenter(t: t)
        case 5: FusionCore(t: t)
        case 6: SatelliteOrbit(t: t)
        default: DysonSun(t: t)
        }
    }
}

// MARK: - Clock helpers

/// 0 → 1 → 0, smoothly, once per `period` seconds.
private func wave(_ t: Double, _ period: Double, delay: Double = 0) -> Double {
    0.5 - 0.5 * cos(2 * .pi * (t + delay) / period)
}

/// 0 → 1, then jumps back to 0, once per `period` seconds.
private func cycle(_ t: Double, _ period: Double, delay: Double = 0) -> Double {
    let x = (t + delay) / period
    return x - floor(x)
}

private func lerp(_ a: Double, _ b: Double, _ p: Double) -> CGFloat { CGFloat(a + (b - a) * p) }

// MARK: - Scenes

/// 🐒 chomping a banana.
private struct MonkeyEating: View {
    let t: Double
    var body: some View {
        let b = wave(t, 0.9)
        ZStack {
            Text("🐒").font(.system(size: 28))
                .scaleEffect(lerp(1, 1.06, b), anchor: .bottom)
            Text("🍌").font(.system(size: 14))
                .rotationEffect(.degrees(-15 + 40 * b))
                .offset(x: lerp(15, 7, b), y: lerp(8, 2, b))
                .scaleEffect(lerp(1, 0.85, b))
        }
    }
}

/// 🤖 bobbing while bits of code float up.
private struct AgentTyping: View {
    let t: Double
    var body: some View {
        ZStack {
            Rising(p: cycle(t, 1.4), text: "</>", dx: -8)
            Rising(p: cycle(t, 1.4, delay: 0.7), text: "{ }", dx: 9)
            Text("🤖").font(.system(size: 26))
                .offset(y: lerp(2, -2, wave(t, 1.2)))
        }
    }
}

private struct Rising: View {
    let p: Double
    let text: String
    let dx: CGFloat
    var body: some View {
        Text(text)
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.green.opacity(0.85))
            .offset(x: dx, y: lerp(-6, -22, p))
            .opacity(1 - p)
    }
}

/// Any emoji with puffs of smoke drifting up from `puffFrom`.
private struct SmokingEmoji: View {
    let t: Double
    let emoji: String
    let puffFrom: CGPoint
    var body: some View {
        ZStack {
            Text(emoji).font(.system(size: 26))
            ForEach(0..<3, id: \.self) { i in
                Puff(p: cycle(t, 1.8, delay: Double(i) * 0.6))
                    .offset(x: puffFrom.x, y: puffFrom.y)
            }
        }
    }
}

private struct Puff: View {
    let p: Double
    var body: some View {
        Circle()
            .fill(Color.gray.opacity(0.75))
            .frame(width: 9, height: 9)
            .scaleEffect(lerp(0.4, 1.6, p))
            .offset(x: lerp(0, 6, p), y: lerp(0, -16, p))
            .opacity(0.85 * (1 - p))
    }
}

/// 🗄️ with coins dropping in.
private struct VaultCoins: View {
    let t: Double
    var body: some View {
        ZStack {
            Text("🗄️").font(.system(size: 26))
            DroppingCoin(p: cycle(t, 1.2), dx: -5)
            DroppingCoin(p: cycle(t, 1.2, delay: 0.6), dx: 5)
        }
    }
}

private struct DroppingCoin: View {
    let p: Double
    let dx: CGFloat
    var body: some View {
        let fall = p * p   // ease in
        Text("🪙").font(.system(size: 10))
            .offset(x: dx, y: lerp(-22, -4, fall))
            .opacity(1 - fall)
    }
}

/// 🏭 smoking from the chimney, with a blinking status light.
private struct DataCenter: View {
    let t: Double
    var body: some View {
        ZStack {
            SmokingEmoji(t: t, emoji: "🏭", puffFrom: CGPoint(x: -8, y: -12))
            Circle()
                .fill(Color.green)
                .frame(width: 4, height: 4)
                .opacity(0.25 + 0.75 * wave(t, 1.0))
                .offset(x: 12, y: 8)
        }
    }
}

/// ⚛️ spinning with a pulsing glow.
private struct FusionCore: View {
    let t: Double
    var body: some View {
        ZStack {
            Glow(color: .cyan).opacity(0.15 + 0.65 * wave(t, 1.8))
            Text("⚛️").font(.system(size: 26))
                .rotationEffect(.degrees(360 * cycle(t, 3)))
        }
    }
}

/// 🛰️ circling a little 🌍.
private struct SatelliteOrbit: View {
    let t: Double
    var body: some View {
        let a = 2 * Double.pi * cycle(t, 4)
        ZStack {
            Ellipse()
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                .frame(width: 40, height: 40)
            Text("🌍").font(.system(size: 18))
            Text("🛰️").font(.system(size: 12))
                .offset(x: CGFloat(20 * cos(a)), y: CGFloat(20 * sin(a)))
        }
    }
}

/// ☀️ slowly turning inside a spinning golden ring.
private struct DysonSun: View {
    let t: Double
    var body: some View {
        let turn = cycle(t, 8)
        ZStack {
            Ellipse()
                .stroke(Gold.gradient, lineWidth: 2)
                .frame(width: 42, height: 14)
                .rotationEffect(.degrees(360 * turn))
            Glow(color: Gold.mid).opacity(0.3 + 0.6 * wave(t, 2.4))
            Text("☀️").font(.system(size: 26))
                .rotationEffect(.degrees(90 * turn))
        }
    }
}

/// A soft halo; only its opacity changes from frame to frame.
private struct Glow: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 2, endRadius: 22))
            .frame(width: 44, height: 44)
    }
}
