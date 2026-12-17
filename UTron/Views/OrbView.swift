import SwiftUI

/// Continuously animated central core.
///
/// TimelineView drives the drawing even when the user is not interacting.
/// Interactions only change speed/intensity through `state`; they never start
/// or stop the base animation. Reduced Motion intentionally freezes it.
struct OrbView: View {
    let state: OrbState
    let mode: AgentMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var primary: Color {
        switch mode {
        case .uTron: return Color(red: 1.0, green: 0.08, blue: 0.08)
        case .chatGPT: return Color(red: 0.05, green: 0.85, blue: 0.72)
        case .together: return Color(red: 0.78, green: 0.18, blue: 1.0)
        }
    }

    private var secondary: Color {
        switch mode {
        case .uTron: return Color(red: 1.0, green: 0.35, blue: 0.12)
        case .chatGPT: return Color(red: 0.25, green: 0.55, blue: 1.0)
        case .together: return Color(red: 1.0, green: 0.12, blue: 0.28)
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { context, size in
                let time = reduceMotion
                    ? 0
                    : timeline.date.timeIntervalSinceReferenceDate * state.speedMultiplier
                draw(in: &context, size: size, time: time)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nucleo \(mode.title), \(state.rawValue.lowercased())")
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) * 0.39
        let intensity = state.intensity
        let breathing = 1.0 + sin(time * 1.45) * 0.025 * intensity

        drawGlow(context: &context, center: center, radius: radius * breathing, time: time)
        drawTicks(context: &context, center: center, radius: radius * 1.16, time: time)
        drawRing(
            context: &context,
            center: center,
            radius: radius * 1.08,
            lineWidth: 1.2,
            dash: [2, 7],
            phase: time * 18,
            opacity: 0.55
        )
        drawRing(
            context: &context,
            center: center,
            radius: radius * 0.98,
            lineWidth: 1.6,
            dash: [42, 14, 8, 18],
            phase: -time * 26,
            opacity: 0.9
        )
        drawRing(
            context: &context,
            center: center,
            radius: radius * 0.84,
            lineWidth: 1,
            dash: [3, 5],
            phase: time * 34,
            opacity: 0.45
        )

        for layer in 0..<5 {
            drawWave(
                context: &context,
                center: center,
                baseRadius: radius * (0.48 + Double(layer) * 0.085) * breathing,
                layer: layer,
                time: time,
                intensity: intensity
            )
        }

        drawExpandingWaves(context: &context, center: center, radius: radius, time: time)
        drawParticles(context: &context, center: center, radius: radius, time: time)
        drawScan(context: &context, center: center, radius: radius * 1.12, time: time)
        drawCore(context: &context, center: center, radius: radius * 0.20 * breathing, time: time)
    }

    private func drawGlow(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        time: Double
    ) {
        for index in 0..<5 {
            let scale = 1.0 + Double(index) * 0.16 + sin(time * 1.2 + Double(index)) * 0.018
            let rect = CGRect(
                x: center.x - radius * scale,
                y: center.y - radius * scale,
                width: radius * scale * 2,
                height: radius * scale * 2
            )
            context.fill(
                Path(ellipseIn: rect),
                with: .color(primary.opacity(0.045 - Double(index) * 0.006))
            )
        }
    }

    private func drawTicks(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        time: Double
    ) {
        var path = Path()
        let count = 72
        for index in 0..<count {
            let angle = Double(index) / Double(count) * .pi * 2 + time * 0.08
            let length = index % 6 == 0 ? 13.0 : 6.0
            let inner = radius - length
            path.move(to: point(center: center, radius: inner, angle: angle))
            path.addLine(to: point(center: center, radius: radius, angle: angle))
        }
        context.stroke(path, with: .color(primary.opacity(0.65)), lineWidth: 1.1)
    }

    private func drawRing(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        lineWidth: Double,
        dash: [CGFloat],
        phase: Double,
        opacity: Double
    ) {
        let rect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        context.stroke(
            Path(ellipseIn: rect),
            with: .color(primary.opacity(opacity)),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: dash, dashPhase: phase)
        )
    }

    private func drawWave(
        context: inout GraphicsContext,
        center: CGPoint,
        baseRadius: Double,
        layer: Int,
        time: Double,
        intensity: Double
    ) {
        var path = Path()
        let direction = layer.isMultiple(of: 2) ? 1.0 : -1.0
        let frequency = Double(3 + layer)
        let amplitude = (7.0 + Double(layer) * 2.2) * intensity

        for step in 0...180 {
            let angle = Double(step) / 180.0 * .pi * 2
            let deformation =
                sin(angle * frequency + time * direction * (0.85 + Double(layer) * 0.13)) * amplitude +
                sin(angle * 2 - time * 0.55 + Double(layer)) * amplitude * 0.38
            let point = point(center: center, radius: baseRadius + deformation, angle: angle)
            if step == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()

        let color = layer.isMultiple(of: 2) ? primary : secondary
        context.stroke(
            path,
            with: .color(color.opacity(0.28 + Double(layer) * 0.11)),
            lineWidth: layer == 2 ? 1.8 : 1.15
        )
    }

    private func drawExpandingWaves(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        time: Double
    ) {
        for index in 0..<3 {
            let progress = (time * 0.16 + Double(index) / 3.0).truncatingRemainder(dividingBy: 1)
            let waveRadius = radius * (0.28 + progress * 0.82)
            let rect = CGRect(
                x: center.x - waveRadius,
                y: center.y - waveRadius,
                width: waveRadius * 2,
                height: waveRadius * 2
            )
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(primary.opacity((1 - progress) * 0.28)),
                lineWidth: 1
            )
        }
    }

    private func drawParticles(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        time: Double
    ) {
        for index in 0..<42 {
            let seed = Double(index) * 12.9898
            let orbit = radius * (0.45 + abs(sin(seed)) * 0.72)
            let direction = index.isMultiple(of: 3) ? -1.0 : 1.0
            let angle = seed + time * direction * (0.12 + abs(cos(seed)) * 0.24)
            let particleCenter = point(center: center, radius: orbit, angle: angle)
            let particleRadius = 0.8 + abs(sin(seed * 2.7 + time)) * 1.8
            let rect = CGRect(
                x: particleCenter.x - particleRadius,
                y: particleCenter.y - particleRadius,
                width: particleRadius * 2,
                height: particleRadius * 2
            )
            context.fill(Path(ellipseIn: rect), with: .color(primary.opacity(0.72)))
        }
    }

    private func drawScan(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        time: Double
    ) {
        let angle = time * 0.72
        var path = Path()
        path.move(to: center)
        path.addLine(to: point(center: center, radius: radius, angle: angle))
        context.stroke(path, with: .color(primary.opacity(0.22)), lineWidth: 1.4)

        let tip = point(center: center, radius: radius, angle: angle)
        let rect = CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6)
        context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.9)))
    }

    private func drawCore(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        time: Double
    ) {
        let pulse = radius * (1 + sin(time * 2.4) * 0.08)
        let rect = CGRect(
            x: center.x - pulse,
            y: center.y - pulse,
            width: pulse * 2,
            height: pulse * 2
        )
        let gradient = Gradient(colors: [
            .white,
            secondary,
            primary,
            primary.opacity(0.05)
        ])
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                gradient,
                center: center,
                startRadius: 0,
                endRadius: pulse
            )
        )
    }

    private func point(center: CGPoint, radius: Double, angle: Double) -> CGPoint {
        CGPoint(
            x: center.x + cos(angle) * radius,
            y: center.y + sin(angle) * radius
        )
    }
}
