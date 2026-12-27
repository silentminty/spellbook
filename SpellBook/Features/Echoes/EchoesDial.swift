import SwiftUI

/// A radio band. The light can flicker independently of the scale, which only redraws when tuning.
struct EchoesDial: View {
    let position: Double
    let strength: Double
    var stations: [EchoesTuning.Station] = []
    var currentID: String?
    var height: CGFloat = 152
    var scale: CGFloat = 1
    var level = 0.0

    var body: some View {
        ZStack {
            Color(hex: 0x140D0A)
            RadialGradient(
                stops: [
                    .init(color: Color(hex: 0xFFB04A), location: 0),
                    .init(color: Color(hex: 0xA8551C), location: 0.46),
                    .init(color: .clear, location: 1),
                ], center: UnitPoint(x: 0.5, y: 0.52), startRadius: 0, endRadius: 220 * scale
            )
            .opacity(0.12 + 0.65 * strength + 0.2 * level)
            EchoesDialScale(
                position: position, strength: strength, stations: stations, currentID: currentID, scale: scale
            )
            .equatable()
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x0C0807), location: 0),
                    .init(color: .clear, location: 0.22),
                    .init(color: .clear, location: 0.78),
                    .init(color: Color(hex: 0x0C0807), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            Rectangle()
                .fill(Color(hex: 0xFF4B32))
                .frame(width: max(1, 2.5 * scale), height: height * 0.88)
                .shadow(color: Color(hex: 0xFF4B32).opacity(0.65), radius: 5 * scale)
        }
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.13)).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.7)).frame(height: 1) }
        .frame(height: height)
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct EchoesDialScale: View, Equatable {
    let position: Double
    let strength: Double
    let stations: [EchoesTuning.Station]
    let currentID: String?
    let scale: CGFloat

    var body: some View {
        Canvas { context, size in
            let yearWidth = EchoesTuning.yearWidth * scale
            let halfWidth = size.width / 2
            let halfYears = Double(halfWidth / yearWidth)
            let yScale = size.height / 152
            let firstMonth = Int(floor((position - halfYears) * 12))
            let lastMonth = Int(ceil((position + halfYears) * 12))
            let dotRadius: CGFloat = 3.5 * min(scale, yScale)

            for month in firstMonth...lastMonth {
                let x = halfWidth + (Double(month) / 12 - position) * yearWidth
                let fade = min(1, max(0, Double(1 - abs(x - halfWidth) / max(1, halfWidth)) * 2.6))
                let yearTick = month.isMultiple(of: 12)
                let quarterTick = month.isMultiple(of: 3)
                let top: CGFloat = yearTick ? 60 : quarterTick ? 74 : 82
                let lineWidth: CGFloat = (yearTick ? 1.5 : 1) * scale
                let tick = CGRect(x: x - lineWidth / 2, y: top * yScale, width: lineWidth, height: (102 - top) * yScale)
                context.fill(Path(tick), with: .color(Color(hex: 0xFFE7C2).opacity(fade * (yearTick ? 0.9 : 0.6))))
                if yearTick {
                    let fontSize = min(25 * scale, size.height * 0.2)
                    let text = Text(verbatim: String(month / 12))
                        .font(.system(size: fontSize, weight: .light).monospacedDigit())
                        .foregroundStyle(Color(hex: 0xFFF1DA).opacity(fade))
                    context.draw(text, at: CGPoint(x: x, y: 48 * yScale + fontSize * 0.15), anchor: .bottom)
                }
            }

            for station in stations {
                let x = halfWidth + (station.position - position) * yearWidth
                guard x >= -dotRadius, x <= size.width + dotRadius else { continue }
                let active = station.id == currentID ? strength : 0
                let radius = dotRadius * (1 + active * 3 / 3.5)
                let circle = CGRect(x: x - radius, y: 122 * yScale - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: circle), with: .color(Color(hex: 0xFFC56E)))
                if active > 0 { context.fill(Path(ellipseIn: circle), with: .color(.white.opacity(active))) }
            }
        }
    }
}
