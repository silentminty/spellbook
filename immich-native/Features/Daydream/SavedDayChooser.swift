import SwiftUI

/// Choose photos: the whole library by month, the saved day's photos checked, and the day filling up below.
struct SavedDayChooser: View {
    let day: SavedDay
    /// Gets the photo ids in clock order.
    let save: ([String]) throws -> Void

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34.0
    @State private var choice: SavedDayChoice
    @State private var library: Library?
    @State private var width: CGFloat = 0
    @State private var error: String?

    private static let gap: CGFloat = 6
    private static let margin: CGFloat = 16

    init(day: SavedDay, save: @escaping ([String]) throws -> Void) {
        self.day = day
        self.save = save
        _choice = State(initialValue: SavedDayChoice(day.photoIDs))
    }

    /// A month's title or one row of photos. Each has a known height, so a long list doesn't jump while it scrolls.
    nonisolated struct Row: Identifiable, Sendable {
        let id: String
        var month: Date?
        var assets: ArraySlice<Asset> = []
    }

    nonisolated struct Library: Sendable {
        var rows: [Row] = []
        /// The newest month's row for each year, newest year first.
        var years: [(year: Int, row: String)] = []
        var chosen: [Asset] = []

        @concurrent static func make(_ assets: [Asset], removed: Set<String>, chosen: Set<String>, columns: Int) async
            -> Library
        {
            var library = Library()
            var months: [(key: Int, assets: [Asset])] = []
            for asset in assets where asset.isImage && !asset.isTrashed && !removed.contains(asset.id) {
                if chosen.contains(asset.id) { library.chosen.append(asset) }
                let key = LocalClock.monthKey(asset.localDate)
                if months.last?.key == key {
                    months[months.count - 1].assets.append(asset)
                } else {
                    months.append((key, [asset]))
                }
            }
            for (index, month) in months.enumerated() {
                let date = month.assets[0].localDate, id = "month\(index)"
                let year = LocalClock.year(date)
                if library.years.last?.year != year { library.years.append((year, id)) }
                library.rows.append(Row(id: id, month: date))
                for start in stride(from: 0, to: month.assets.count, by: columns) {
                    let slice = month.assets[start..<min(start + columns, month.assets.count)]
                    library.rows.append(Row(id: slice.first!.id, assets: slice))
                }
            }
            return library
        }
    }

    private struct Request: Equatable {
        let revision: Int
        let removed: Set<String>
        let columns: Int
    }

    var body: some View {
        let columns = max(3, Int((width - 2 * Self.margin + Self.gap) / (150 + Self.gap)))
        let side = max(1, (width - 2 * Self.margin - Self.gap * CGFloat(columns - 1)) / CGFloat(columns))
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let library {
                        ForEach(library.rows) { row in
                            SavedDayRow(row: row, side: side, gap: Self.gap, choice: choice)
                        }
                    }
                }
                .padding(.horizontal, Self.margin).padding(.bottom, 16)
            }
            .overlay {
                if library == nil {
                    ProgressView().tint(.white).accessibilityLabel("Finding photos")
                } else if library?.rows.isEmpty == true {
                    Text("No photos yet").font(.subheadline)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { header(proxy) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if height != .compact {
                    SavedDayPanel(choice: choice).padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .foregroundStyle(.white)
        .background {
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x141A3C), location: 0), .init(color: Color(hex: 0x3A2458), location: 0.6),
                    .init(color: Color(hex: 0x1A1026), location: 1),
                ], startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
        }
        .task(
            id: Request(
                revision: session.library.revision, removed: session.actions.removedIDs,
                columns: width > 0 ? columns : 0)
        ) {
            guard width > 0 else { return }
            let made = await Library.make(
                session.library.assets, removed: session.actions.removedIDs,
                chosen: choice.missing, columns: columns)
            guard !Task.isCancelled else { return }
            choice.found(made.chosen)
            library = made
        }
        .presentationSizing(.page)
        .preferredColorScheme(.dark)
    }

    private func header(_ proxy: ScrollViewProxy) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("choose photos").font(.system(size: titleSize, weight: .ultraLight))
                    .lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Text(error ?? SpellSubtitle.photoCount(choice.count))
                    .font(.footnote.weight(.semibold)).foregroundStyle(
                        error == nil ? .white.opacity(0.8) : Color(hex: 0xFF8A80)
                    )
                    .tabular()
            }
            Spacer(minLength: 0)
            if let years = library?.years, years.count > 1 {
                Menu {
                    ForEach(years, id: \.year) { item in
                        Button(String(item.year)) {
                            withAnimation(reduced ? nil : Motion.snappy) { proxy.scrollTo(item.row, anchor: .top) }
                        }
                    }
                } label: {
                    Image(systemName: "calendar").font(.system(size: 17, weight: .semibold))
                        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Circle())
                }
                .buttonStyle(.plain).glassCircle(fill: 0.12)
                .accessibilityLabel("Go to a year")
            }
            Button {
                do {
                    try save(choice.ordered)
                    Haptics.tap()
                    dismiss()
                } catch {
                    self.error = "Couldn’t save the photos. Try again."
                }
            } label: {
                Text("Done").font(.subheadline.weight(.bold)).foregroundStyle(Color(hex: 0x14101C))
                    .padding(.horizontal, 20).frame(minHeight: 44)
                    .background(.white, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            // A day keeps at least one photo.
            .disabled(choice.count == 0 || library == nil)
            .opacity(choice.count == 0 || library == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)
        .background {
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x141A3C), location: 0.7),
                    .init(color: Color(hex: 0x141A3C).opacity(0), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            ).ignoresSafeArea()
        }
    }
}

private struct SavedDayRow: View {
    let row: SavedDayChooser.Row
    let side: CGFloat
    let gap: CGFloat
    let choice: SavedDayChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let month = row.month {
                Text(LocalClock.string(month, .monthLongYear)).font(.title2.weight(.ultraLight))
                    .lineLimit(1).padding(.top, 14).padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
            } else {
                HStack(spacing: gap) {
                    ForEach(row.assets) { SavedDayTile(asset: $0, side: side, choice: choice) }
                }
                .padding(.bottom, gap)
            }
        }
    }
}

private struct SavedDayTile: View {
    let asset: Asset
    let side: CGFloat
    let choice: SavedDayChoice

    var body: some View {
        let on = choice.contains(asset.id)
        let time = SavedDayChoice.time(asset)
        Button {
            Haptics.tick()
            choice.toggle(asset)
        } label: {
            AssetImage(id: asset.id, thumbhash: asset.thumbhash)
                .frame(width: side, height: side).clipped()
                .opacity(on ? 1 : 0.62)
                .background(Color(hex: 0x111111))
                .overlay(alignment: .bottomLeading) {
                    Text(time).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 8).padding(.bottom, 6).padding(.top, side * 0.3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                        }
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Color(hex: 0x14101C)).opacity(on ? 1 : 0)
                        .frame(width: 24, height: 24)
                        .background(on ? .white : .black.opacity(0.25), in: Circle())
                        .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                        .padding(7)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Motion.fade, value: on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(asset.accessibilityLabel), \(time)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The day filling up: each chosen photo above its dot on the sky line.
private struct SavedDayPanel: View {
    let choice: SavedDayChoice
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let photos = choice.photos
        let span =
            photos.first.map { "\(SavedDayChoice.time($0)) to \(SavedDayChoice.time(photos.last!))" }
            ?? "Nothing chosen yet"
        GeometryReader { geometry in
            let width = geometry.size.width
            let marks = SavedDayChoice.marks(photos.map { LocalClock.minuteOfDay($0.localDate) }, width: width)
            Path { path in
                path.move(to: CGPoint(x: 8, y: 156))
                path.addLine(to: CGPoint(x: width - 8, y: 156))
            }
            .stroke(.white.opacity(0.3))
            Path { path in
                for minute in stride(from: 300.0, through: 1440, by: 10) {
                    let point = CGPoint(
                        x: 8 + DaydreamTrack.fraction(minute) * (width - 16), y: 156 - DaydreamTrack.altitude(minute))
                    if minute == 300 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
            .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            ForEach(Array(zip(photos, marks)), id: \.0.id) { photo, mark in
                Circle().fill(.white).frame(width: 7, height: 7).position(mark.dot)
                AssetImage(id: photo.id, thumbhash: photo.thumbhash, maxPixel: 128)
                    .frame(width: 34, height: 34).clipShape(Circle())
                    .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                    .position(mark.photo)
                    .transition(reduced ? .opacity : .offset(y: 60).combined(with: .opacity))
            }
        }
        .animation(reduced ? nil : Motion.snappy, value: photos.map(\.id))
        .overlay(alignment: .top) {
            HStack {
                Text("Your day").font(.subheadline.weight(.bold))
                Spacer(minLength: 8)
                Text(span).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.76)).tabular()
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 18).padding(.top, 13)
        }
        .frame(maxWidth: 620)
        .frame(height: 200)
        .background(Color(hex: 0x141826).opacity(0.95), in: RoundedRectangle(cornerRadius: 28))
        .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.2)) }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your day")
        .accessibilityValue("\(SpellSubtitle.photoCount(choice.count)), \(span)")
    }
}
