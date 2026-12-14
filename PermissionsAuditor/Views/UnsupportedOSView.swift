import SwiftUI

/// The first macOS release where this app can't do its job. macOS 27 moved the per-user
/// TCC.db into a container only the system can read, so most grants are invisible (LOGIC §2).
enum SupportedOS {
    static let firstUnsupportedMajor = 27

    static var isSupported: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion < firstUnsupportedMajor
    }

    static var currentVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion == 0 ? "\(v.majorVersion).\(v.minorVersion)"
                                   : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}

/// Shown instead of the app on macOS 27 and later.
struct UnsupportedOSView: View {
    private static let releaseNotes =
        URL(string: "https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes")!

    var body: some View {
        VStack(spacing: 18) {
            RainyFrogView()
                .frame(width: 280, height: 220)
                .accessibilityLabel("A sad frog standing under an umbrella in the rain")

            Text("macOS \(SupportedOS.currentVersion) isn't supported")
                .font(.title.bold())

            VStack(spacing: 10) {
                Text("""
                In macOS 27 Apple moved the per-user privacy database into a container that only \
                the system can read. Full Disk Access no longer opens it — not even for Apple's own \
                tools — and there is no public API to list these permissions instead.
                """)
                Text("""
                So folder access, Automation, Camera, Microphone, Contacts and the rest are now \
                invisible to apps like this one. Thank you so much, Apple.
                """)
                Text("On macOS 26 \(Bundle.main.displayName) should keep working as before.")
                    .fontWeight(.medium)
                Text("If a way to read these permissions again turns up, we'll be back \(Text(Image(systemName: "heart.fill")).foregroundStyle(.red))")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 480)

            Text("“Apps can no longer access the local TCC database directly.”\n— macOS 27 release notes")
                .font(.callout.italic())
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)

            HStack(spacing: 12) {
                Button {
                    SettingsLink.open(anchor: "")
                } label: {
                    Label("Open Privacy & Security", systemImage: "gearshape")
                }
                .buttonStyle(.glassProminent)

                Link(destination: Self.releaseNotes) {
                    Label("Release Notes", systemImage: "doc.text")
                }
                .buttonStyle(.glass)

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("Quit", systemImage: "xmark")
                }
                .buttonStyle(.glass)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// An original, rather sad cartoon frog waiting out the rain under an umbrella. Drawn with Canvas so the
/// rain can stop at the umbrella and the frog can sway a little.
struct RainyFrogView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Drop { let x: Double; let speed: Double; let phase: Double; let length: Double }

    private static let drops: [Drop] = {
        var gen = SeededGenerator(seed: 27)
        return (0..<90).map { _ in
            Drop(x: .random(in: 0...1, using: &gen),
                 speed: .random(in: 170...260, using: &gen),
                 phase: .random(in: 0...1, using: &gen),
                 length: .random(in: 8...15, using: &gen))
        }
    }()

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = reduceMotion ? 0.6 : timeline.date.timeIntervalSinceReferenceDate
                draw(in: &ctx, size: size, t: t)
            }
        }
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width, h = size.height
        let ground = h - 14
        let sway = sin(t * 1.3) * 2.5 // degrees
        // The frog stands a little left of centre so the umbrella, held out to the side, fits.
        let cx = w / 2 - 24
        let handX = cx + 50

        // Umbrella geometry (before rotation; sway is small, so the shelter test ignores it).
        let canopyTop = h * 0.16
        let canopyHalf = w * 0.32
        let canopyBottom = canopyTop + h * 0.22

        // Rain — hidden in the umbrella's shelter column below the canopy.
        let rain = Color.blue.opacity(0.45)
        for d in Self.drops {
            let x = d.x * w
            let travel = ground + 20
            let y = (t * d.speed + d.phase * travel).truncatingRemainder(dividingBy: travel) - 20
            let sheltered = abs(x - handX) < canopyHalf - 4 && y > canopyBottom - 6
            if sheltered { continue }
            var p = Path()
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x - d.length * 0.18, y: y + d.length))
            ctx.stroke(p, with: .color(rain), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            // A small splash where a drop reaches the ground.
            if y + d.length > ground - 3 {
                let splash = Path(ellipseIn: CGRect(x: x - 5, y: ground - 2, width: 10, height: 3))
                ctx.stroke(splash, with: .color(rain.opacity(0.7)), lineWidth: 1)
            }
        }

        // Puddle.
        ctx.fill(Path(ellipseIn: CGRect(x: w / 2 - w * 0.36, y: ground - 4, width: w * 0.72, height: 12)),
                 with: .color(.blue.opacity(0.12)))

        // Everything under the umbrella sways together around the frog's feet.
        var scene = ctx
        scene.translateBy(x: cx, y: ground)
        scene.rotate(by: .degrees(sway))
        scene.translateBy(x: -cx, y: -ground)

        let skin = Color(red: 0.42, green: 0.70, blue: 0.36)
        let belly = Color(red: 0.80, green: 0.90, blue: 0.62)
        let outline = Color.black.opacity(0.55)

        // Body.
        let bodyRect = CGRect(x: cx - 34, y: ground - 62, width: 68, height: 62)
        scene.fill(Path(ellipseIn: bodyRect), with: .color(skin))
        scene.fill(Path(ellipseIn: bodyRect.insetBy(dx: 16, dy: 14).offsetBy(dx: 0, dy: 8)), with: .color(belly))
        scene.stroke(Path(ellipseIn: bodyRect), with: .color(outline), lineWidth: 1.5)

        // Feet.
        for side in [-1.0, 1.0] {
            let foot = CGRect(x: cx + side * 22 - 13, y: ground - 8, width: 26, height: 10)
            scene.fill(Path(ellipseIn: foot), with: .color(skin))
            scene.stroke(Path(ellipseIn: foot), with: .color(outline), lineWidth: 1.2)
        }

        // Head: wide and round, with eyes sitting on top.
        let headRect = CGRect(x: cx - 42, y: ground - 104, width: 84, height: 54)
        scene.fill(Path(ellipseIn: headRect), with: .color(skin))
        scene.stroke(Path(ellipseIn: headRect), with: .color(outline), lineWidth: 1.5)

        let blink = (t.truncatingRemainder(dividingBy: 4.2)) < 0.15
        for side in [-1.0, 1.0] {
            let eye = CGRect(x: cx + side * 20 - 14, y: ground - 120, width: 28, height: 28)
            scene.fill(Path(ellipseIn: eye), with: .color(skin))
            scene.stroke(Path(ellipseIn: eye), with: .color(outline), lineWidth: 1.5)
            let white = eye.insetBy(dx: 5, dy: 5)
            if blink {
                var lid = Path()
                lid.move(to: CGPoint(x: white.minX, y: white.midY))
                lid.addLine(to: CGPoint(x: white.maxX, y: white.midY))
                scene.stroke(lid, with: .color(outline), lineWidth: 1.5)
            } else {
                scene.fill(Path(ellipseIn: white), with: .color(.white))
                // Looking down at the puddle.
                let pupil = CGRect(x: white.midX - 4 - side, y: white.maxY - 9, width: 8, height: 8)
                scene.fill(Path(ellipseIn: pupil), with: .color(.black))
                // Heavy upper lid: the top of the eye is skin-coloured, cut by a straight line.
                var lid = Path()
                lid.move(to: CGPoint(x: white.minX - 1, y: white.minY + 6))
                lid.addLine(to: CGPoint(x: white.maxX + 1, y: white.minY + 6))
                lid.addLine(to: CGPoint(x: white.maxX + 1, y: white.minY - 1))
                lid.addLine(to: CGPoint(x: white.minX - 1, y: white.minY - 1))
                lid.closeSubpath()
                scene.fill(lid, with: .color(skin))
                var lidLine = Path()
                lidLine.move(to: CGPoint(x: white.minX + 1, y: white.minY + 6))
                lidLine.addLine(to: CGPoint(x: white.maxX - 1, y: white.minY + 6))
                scene.stroke(lidLine, with: .color(outline), lineWidth: 1.3)
            }
            // Worried brows: high in the middle, low at the sides.
            var brow = Path()
            brow.move(to: CGPoint(x: cx + side * 30, y: ground - 120))
            brow.addLine(to: CGPoint(x: cx + side * 10, y: ground - 128))
            scene.stroke(brow, with: .color(outline), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }

        // A sad, downturned mouth.
        var mouth = Path()
        mouth.move(to: CGPoint(x: cx - 14, y: ground - 68))
        mouth.addQuadCurve(to: CGPoint(x: cx + 14, y: ground - 68), control: CGPoint(x: cx, y: ground - 78))
        scene.stroke(mouth, with: .color(outline), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

        // A tear that slowly rolls down the left cheek and starts again.
        let tearPhase = (t / 3.0).truncatingRemainder(dividingBy: 1)
        let tearY = ground - 98 + tearPhase * 26
        var tear = Path()
        tear.move(to: CGPoint(x: cx - 22, y: tearY - 5))
        tear.addQuadCurve(to: CGPoint(x: cx - 22, y: tearY + 4), control: CGPoint(x: cx - 27, y: tearY + 3))
        tear.addQuadCurve(to: CGPoint(x: cx - 22, y: tearY - 5), control: CGPoint(x: cx - 17, y: tearY + 3))
        scene.fill(tear, with: .color(Color(red: 0.55, green: 0.78, blue: 1.0).opacity(1 - tearPhase * 0.6)))

        // Umbrella shaft with a hooked handle below the hand.
        let handY = ground - 78
        var shaft = Path()
        shaft.move(to: CGPoint(x: handX, y: canopyTop + 6))
        shaft.addLine(to: CGPoint(x: handX, y: handY + 14))
        shaft.addArc(center: CGPoint(x: handX - 6, y: handY + 14), radius: 6,
                     startAngle: .degrees(0), endAngle: .degrees(160), clockwise: false)
        scene.stroke(shaft, with: .color(Color(white: 0.3)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

        // Arm from the side of the body out and up to the shaft: outline first, then skin.
        var arm = Path()
        arm.move(to: CGPoint(x: cx + 26, y: ground - 40))
        arm.addQuadCurve(to: CGPoint(x: handX - 2, y: handY),
                         control: CGPoint(x: handX + 6, y: ground - 44))
        scene.stroke(arm, with: .color(outline), style: StrokeStyle(lineWidth: 11, lineCap: .round))
        scene.stroke(arm, with: .color(skin), style: StrokeStyle(lineWidth: 8, lineCap: .round))

        // Hand gripping the shaft.
        let hand = CGRect(x: handX - 7, y: handY - 7, width: 14, height: 14)
        scene.fill(Path(ellipseIn: hand), with: .color(skin))
        scene.stroke(Path(ellipseIn: hand), with: .color(outline), lineWidth: 1.3)

        // Canopy: a dome with a scalloped edge.
        let left = CGPoint(x: handX - canopyHalf, y: canopyBottom)
        let right = CGPoint(x: handX + canopyHalf, y: canopyBottom)
        var canopy = Path()
        canopy.move(to: left)
        canopy.addCurve(to: right,
                        control1: CGPoint(x: left.x + 6, y: canopyTop - 18),
                        control2: CGPoint(x: right.x - 6, y: canopyTop - 18))
        let scallops = 5
        let step = (right.x - left.x) / Double(scallops)
        for i in stride(from: scallops, to: 0, by: -1) {
            let x0 = left.x + step * Double(i)
            canopy.addQuadCurve(to: CGPoint(x: x0 - step, y: canopyBottom),
                                control: CGPoint(x: x0 - step / 2, y: canopyBottom - 12))
        }
        canopy.closeSubpath()
        scene.fill(canopy, with: .linearGradient(
            Gradient(colors: [Color(red: 0.93, green: 0.36, blue: 0.33), Color(red: 0.76, green: 0.20, blue: 0.24)]),
            startPoint: CGPoint(x: handX, y: canopyTop), endPoint: CGPoint(x: handX, y: canopyBottom)))
        scene.stroke(canopy, with: .color(outline), lineWidth: 1.5)

        // Ribs and tip.
        for i in 1..<scallops {
            var rib = Path()
            rib.move(to: CGPoint(x: handX, y: canopyTop - 6))
            rib.addQuadCurve(to: CGPoint(x: left.x + step * Double(i), y: canopyBottom - 12),
                             control: CGPoint(x: left.x + step * Double(i), y: canopyTop + 6))
            scene.stroke(rib, with: .color(outline.opacity(0.5)), lineWidth: 1)
        }
        scene.fill(Path(ellipseIn: CGRect(x: handX - 3, y: canopyTop - 14, width: 6, height: 8)),
                   with: .color(Color(white: 0.3)))
    }
}

/// Deterministic random numbers so the rain pattern is the same on every launch.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

#Preview {
    UnsupportedOSView().frame(width: 760, height: 640)
}
