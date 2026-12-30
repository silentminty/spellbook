import SwiftUI

/// The slide tray in a 390 × 300 coordinate space, scaled to fit its caller's frame.
struct SpinTray: View, Animatable {
    struct DayColor {
        let year: Int
        let color: Color
    }

    let slides: [DayColor]
    var turn: Double = 0
    var lift: Double = 1
    let year: Int?
    let photo: UIImage?
    /// Fills the raised slide when it has no photo.
    var slideColor: Color = .black
    var yearLine = SpinProjector.phoneYear

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(turn, lift) }
        set { (turn, lift) = (newValue.first, newValue.second) }
    }

    static func colors(from days: [SpinRules.Day]) -> [DayColor] {
        SpinProjector.dayIndices(count: days.count).map { index in
            let day = days[index]
            return DayColor(year: day.dayKey / 10000, color: color(of: day.thumbhash) ?? Color(hex: 0x595462))
        }
    }

    static func color(of hash: String?) -> Color? {
        guard let hash, let color = Thumbhash.averageRGBA(base64: hash) else { return nil }
        return Color(red: color.r, green: color.g, blue: color.b)
    }

    var body: some View {
        Canvas { context, size in
            let model = SpinProjector.traySize
            let scale = min(size.width / model.width, size.height / model.height)
            var context = context
            context.translateBy(x: (size.width - model.width * scale) / 2, y: (size.height - model.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)

            context.fill(ellipse(y: 172, rx: 186, ry: 82), with: .color(Color(hex: 0x0C0B11)))
            let surface = ellipse(y: 160, rx: 186, ry: 82)
            context.fill(surface, with: .color(Color(hex: 0x25232D)))
            context.stroke(surface, with: .color(Color(hex: 0x4A4757)), lineWidth: 1.6)
            let well = ellipse(y: 160, rx: 104, ry: 44)
            context.fill(well, with: .color(Color(hex: 0x15131B)))
            context.stroke(well, with: .color(Color(hex: 0x3A3746)), lineWidth: 1.4)

            if let year {
                drawRaisedSlide(in: context)
                context.draw(
                    Text(String(year)).font(.system(size: 22, weight: .light))
                        .foregroundStyle(.white.opacity(0.76)), at: CGPoint(x: 195, y: yearLine))
            }
            for slide in SpinProjector.slides(at: turn) {
                let shape = Path { path in
                    path.addLines(slide.corners)
                    path.closeSubpath()
                }
                let color = slides.indices.contains(slide.index) ? slides[slide.index].color : Color(hex: 0x595462)
                context.fill(shape, with: .color(color))
                context.stroke(shape, with: .color(Color(hex: 0xF4EEE0)), lineWidth: 1.6)
            }
        }
        .accessibilityHidden(true)
    }

    private func ellipse(y: CGFloat, rx: CGFloat, ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: 195 - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
    }

    private func drawRaisedSlide(in context: GraphicsContext) {
        let frame = SpinProjector.slideFrame(lift: lift)
        let shape = Path(roundedRect: frame, cornerRadius: 4)
        if lift > 0 {
            context.drawLayer { glow in
                glow.addFilter(.shadow(color: Color(hex: 0xFFE3A0).opacity(0.75 * lift), radius: 15))
                glow.fill(shape, with: .color(Color(hex: 0xF4EEE0)))
            }
        }
        context.fill(shape, with: .color(Color(hex: 0xF4EEE0)))
        let aperture = frame.insetBy(dx: 8, dy: 8)
        var imageContext = context
        imageContext.clip(to: Path(roundedRect: aperture, cornerRadius: 1.5))
        imageContext.fill(Path(aperture), with: .color(slideColor))
        if let photo {
            imageContext.draw(Image(uiImage: photo), in: SpinProjector.fillRect(image: photo.size, in: aperture))
        }
    }
}

extension SpinTray {
    /// For a photo without a thumbhash.
    static let plainColor = Color(hex: 0xC9AC88)
}

extension SpinStore.Landing {
    /// The photo's average color, from its thumbhash.
    var color: Color {
        SpinTray.color(of: photo.thumbhash ?? day.thumbhash) ?? SpinTray.plainColor
    }
}
