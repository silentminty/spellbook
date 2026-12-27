import SwiftUI

/// The header samples the paint at the same horizontal position and scale as the wall.
struct PaletteWallHeaderPaint: View {
    let layout: PaletteWallLayout
    let state: GalleryWallState
    let initialX: CGFloat
    let zoom: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let projection = state.projection ?? GalleryWallProjection(centerX: initialX, scale: zoom)
            PalettePaintGradient(
                stops: layout.paintStops, band: 0,
                leading: geometry.size.width / 2 - projection.centerX * projection.scale,
                width: layout.wall.width * projection.scale, viewportWidth: geometry.size.width
            )
            .overlay {
                LinearGradient(
                    colors: [.black.opacity(0.52), .black.opacity(0.40)],
                    startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PaletteWallBackdrop: View {
    let layout: PaletteWallLayout
    let geometry: GalleryWallBackdropGeometry
    let canOpen: Bool
    let openMonth: (Date) -> Void

    var body: some View {
        let unit = layout.unit * geometry.wall.scale
        let offsetY = geometry.wall.offsetY
        let floorY = offsetY + (PaletteWallLayout.referenceHeight - 16) * unit
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                paint(0).frame(height: floorY)
                paint(1).frame(height: 5 * unit)
                paint(2)
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.40), location: 0),
                        .init(color: .clear, location: min(1, (offsetY + 85 * unit) / max(1, geometry.size.height))),
                        .init(color: .black.opacity(0.30), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            ForEach(layout.sections.filter(isNearScreen)) { section in
                PaletteWallMonth(
                    section: section, unit: unit, zoom: geometry.wall.scale, year: layout.year,
                    canOpen: canOpen, open: openMonth
                )
                .offset(x: geometry.leadingInset + section.bay.minX * geometry.wall.scale, y: offsetY)
                .accessibilitySortPriority(-Double(section.bay.minX))
            }
        }
    }

    private func isNearScreen(_ section: PaletteWallLayout.Section) -> Bool {
        geometry.renderRange.overlaps(
            (section.bay.minX * geometry.wall.scale)...(section.bay.maxX * geometry.wall.scale))
    }

    private func paint(_ band: Int) -> some View {
        PalettePaintGradient(
            stops: layout.paintStops, band: band, leading: geometry.leadingInset,
            width: geometry.wall.width, viewportWidth: geometry.size.width)
    }
}

private struct PalettePaintGradient: View {
    let stops: [PaletteWallLayout.PaintStop]
    let band: Int
    let leading: CGFloat
    let width: CGFloat
    let viewportWidth: CGFloat

    var body: some View {
        let span = max(1, viewportWidth)
        LinearGradient(
            stops: stops.map { .init(color: Color(hex: $0.colors[band]), location: $0.location) },
            startPoint: UnitPoint(x: leading / span, y: 0),
            endPoint: UnitPoint(x: (leading + width) / span, y: 0))
    }
}

private struct PaletteWallMonth: View {
    let section: PaletteWallLayout.Section
    let unit: CGFloat
    let zoom: CGFloat
    let year: Int
    let canOpen: Bool
    let open: (Date) -> Void

    private var date: Date { LocalClock.date(year: year, month: section.id + 1) }
    private var month: String { LocalClock.string(date, .monthLong) }
    private var width: CGFloat { section.width * zoom }

    var body: some View {
        if let painted = section.painted {
            paintedLabel(painted)
        } else {
            VStack(spacing: 4 * unit) {
                Text(month.lowercased())
                    .font(.display(56 * unit))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text("Unpainted · no photos")
                    .font(.system(size: 13 * unit, weight: .semibold))
            }
            .foregroundStyle(Color(hex: 0x2E2923))
            .frame(width: width, height: PaletteWallLayout.referenceHeight * unit)
            .accessibilityElement(children: .combine)
            .allowsHitTesting(false)
        }
    }

    private func paintedLabel(_ painted: SpellPalette.PaintedMonth) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: 12 * unit) {
                Text(month.lowercased())
                    .font(.display(72 * unit))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(height: 76 * unit)
                    .padding(.top, 16 * unit)
                    .accessibilityAddTraits(.isHeader)
                    .allowsHitTesting(false)
                chip
            }
            .frame(width: min(width - 60 * unit, 460 * unit), alignment: .leading)
            .offset(x: 38 * unit, y: 372 * unit)

            Text(
                "\(palettePhotoCount(painted.count)) · \(painted.favoriteCount.formatted()) \(painted.favoriteCount == 1 ? "favorite" : "favorites")"
            )
            .font(.system(size: 13 * unit, weight: .semibold))
            .foregroundStyle(.white.opacity(0.88))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .offset(x: 44 * unit, y: 462 * unit)
            .allowsHitTesting(false)

            if let more = section.more {
                plaque(more).position(x: more.x * zoom, y: 408 * unit)
            }
        }
        .frame(width: width, height: PaletteWallLayout.referenceHeight * unit, alignment: .topLeading)
        .photoTextShadow()
    }

    /// "+673 more" on brass, under the month's last column.
    private func plaque(_ more: PaletteWallLayout.Section.More) -> some View {
        Button {
            open(date)
        } label: {
            Text("+\(more.count.formatted()) more")
                .font(.system(size: 13 * unit, weight: .semibold, design: .serif))
                .monospacedDigit()
                .foregroundStyle(Color(hex: 0x301D13))
                .lineLimit(1)
                .padding(.horizontal, 12 * unit)
                .frame(height: 30 * unit)
                .background(LivePortraitGalleryStyle.gilt, in: RoundedRectangle(cornerRadius: 2 * unit))
                .overlay {
                    RoundedRectangle(cornerRadius: unit)
                        .strokeBorder(Color(hex: 0x50301A).opacity(0.65), lineWidth: 0.75)
                        .padding(3 * unit)
                }
                .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .allowsHitTesting(canOpen)
        .accessibilityLabel("\(more.count.formatted()) more from \(month)")
        .accessibilityHint("Opens \(month) in All photos")
    }

    private var chip: some View {
        Button {
            open(date)
        } label: {
            VStack(spacing: 0) {
                Color(hex: section.colors[0])
                Color(hex: section.colors[1]).frame(height: 16 * unit)
                Color(hex: section.colors[2]).frame(height: 16 * unit)
                Text(LocalClock.string(date, .monthShort).uppercased())
                    .font(.system(size: 9 * unit, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x2A241B))
                    .frame(maxWidth: .infinity)
                    .frame(height: 20 * unit)
                    .background(Color(hex: 0xEFE1C9))
            }
            .frame(width: 46 * unit, height: 108 * unit)
            .clipShape(.rect(cornerRadius: 2 * unit))
            .overlay(alignment: .top) {
                Circle()
                    .fill(LivePortraitGalleryStyle.gilt)
                    .frame(width: 5 * unit, height: 5 * unit)
                    .padding(.top, 5 * unit)
                    .accessibilityHidden(true)
            }
            .rotationEffect(.degrees(4))
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .allowsHitTesting(canOpen)
        .accessibilityLabel("Open \(month) in All photos")
    }
}

struct PaletteWallDabs: View {
    let layout: PaletteWallLayout
    let state: GalleryWallState

    @State private var draggedMonth: Int?

    var body: some View {
        let current = layout.month(at: state.centerX)
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(0..<PalettePageLayout.labelIndex, id: \.self) { month in
                    dab(month, current: month == current)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        let month = index(at: value.location.x, width: geometry.size.width)
                        guard month != draggedMonth, layout.sections.indices.contains(month) else { return }
                        draggedMonth = month
                        step(to: month, animated: false)
                    }
                    .onEnded { _ in draggedMonth = nil }
                    .exclusively(
                        before: SpatialTapGesture().onEnded { value in
                            step(to: index(at: value.location.x, width: geometry.size.width), animated: true)
                        })
            )
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .glassCapsule(fill: 0.12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Month")
        .accessibilityValue(
            current.map { LocalClock.string(LocalClock.date(year: layout.year, month: $0 + 1), .monthLong) } ?? ""
        )
        .accessibilityAdjustableAction { direction in
            guard let current else { return }
            switch direction {
            case .increment: step(to: current + 1, animated: true)
            case .decrement: step(to: current - 1, animated: true)
            @unknown default: break
            }
        }
    }

    private func dab(_ month: Int, current: Bool) -> some View {
        let section = layout.sections.indices.contains(month) ? layout.sections[month] : nil
        let shape = RoundedRectangle(cornerRadius: 3)
        let color = section?.painted.map { Color(hex: $0.standout.colors[0]) } ?? .clear
        return shape.fill(color)
            .overlay {
                if section?.painted == nil {
                    let opacity = current ? 1.0 : section == nil ? 0.22 : 0.60
                    shape.strokeBorder(
                        .white.opacity(opacity), style: StrokeStyle(lineWidth: current ? 2 : 1, dash: [2, 2]))
                } else {
                    shape.strokeBorder(.white.opacity(current ? 1 : 0.35), lineWidth: current ? 2 : 1)
                }
            }
            .frame(width: current ? 16 : 12, height: current ? 34 : 18)
    }

    private func index(at x: CGFloat, width: CGFloat) -> Int {
        let count = PalettePageLayout.labelIndex
        return min(max(Int(x / max(1, width) * CGFloat(count)), 0), count - 1)
    }

    private func step(to month: Int, animated: Bool) {
        guard let x = layout.target(for: month) else { return }
        Haptics.tick()
        state.scrubTarget = GalleryWallScrubTarget(wallX: x, animated: animated)
    }
}
