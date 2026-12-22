import SwiftUI

struct PaletteView: View {
    let initialYear: Int

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var browsedYear: Int?
    @State private var model: SpellPalette?
    @State private var selected = PalettePageLayout.labelIndex
    @State private var sharedImage: UIImage?

    private var year: Int { browsedYear ?? initialYear }
    private var page: SpellPalette? { model?.year == year ? model : nil }

    private nonisolated struct BuildRequest: Equatable, Sendable {
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
        let year: Int
        let dayKey: Int
    }

    var body: some View {
        let request = BuildRequest(revision: session.library.revision, removed: session.actions.removedIDs,
                                   favorites: session.actions.favoriteOverrides, year: year,
                                   dayKey: LocalClock.dayKey(SpellDeckView.today()))
        ScrollView {
            VStack(spacing: 18) {
                heading
                    .frame(maxWidth: 600)
                if let page {
                    PaletteFan(page: page, selected: selected, select: select)
                        .frame(maxWidth: 600)
                    PaletteDetails(page: page, selected: selected)
                        .id(selected)
                        .transition(.opacity)
                        .frame(maxWidth: 600)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 220)
                        .accessibilityLabel("Loading palette")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .scrollIndicators(.hidden)
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .task(id: request) { await rebuild(request) }
        .sheet(isPresented: Binding(get: { sharedImage != nil }, set: { if !$0 { sharedImage = nil } })) {
            ShareSheet(items: sharedImage.map { [$0] } ?? []).presentationDetents([.medium, .large])
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(year) palette")
                .titleStyle(52)
                .accessibilityAddTraits(.isHeader)
            if let stats = page?.stats {
                Text(palettePhotoCount(stats.count))
                    .font(.subheadline.weight(.semibold))
                if let first = stats.first {
                    Text(firstLine(first))
                        .font(.subheadline)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget, alignment: .leading)
        .padding(.top, 44)
        .overlay(alignment: .topTrailing) { yearPill }
    }

    private var yearPill: some View {
        Menu {
            ForEach(model?.availableYears ?? [], id: \.self) { option in
                Button {
                    Haptics.tick()
                    browsedYear = option
                } label: {
                    if option == year {
                        Label(String(option), systemImage: "checkmark")
                    } else {
                        Text(verbatim: String(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: String(year)).monospacedDigit()
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: Tokens.tapTarget)
            .glassCapsule(fill: 0.12)
            .contentShape(Capsule())
        }
        .accessibilityLabel("Year")
        .accessibilityValue(String(year))
        .disabled(model?.availableYears.isEmpty != false)
    }

    private var bottomBar: some View {
        Color.clear.frame(height: 56)
            .overlay(alignment: .leading) { BackOrb() }
            .overlay(alignment: .trailing) { shareOrb }
            .overlay {
                if let page, page.months.indices.contains(selected), case .painted = page.months[selected] {
                    let date = LocalClock.date(year: year, month: selected + 1)
                    Button("Open \(LocalClock.string(date, .monthLong))") {
                        Haptics.tick()
                        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(inMonth: date) }
                    }
                    .buttonStyle(GlassPillStyle())
                    .accessibilityHint("Opens this month in All photos")
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
    }

    private var shareOrb: some View {
        Button {
            guard let page else { return }
            Haptics.tap()
            sharedImage = PaletteShareCard.image(for: page)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Color.black.opacity(0.55), in: Circle())
                .liquidGlass(in: Circle(), interactive: false)
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(page == nil)
        .opacity(page == nil ? 0.45 : 1)
        .accessibilityLabel("Share \(String(year)) palette")
    }

    private func select(_ chip: Int) {
        guard selected != chip else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { selected = chip }
    }

    private func rebuild(_ request: BuildRequest) async {
        let assets = session.library.assets
        let today = LocalClock.dateFromDayKey(request.dayKey)
        let worker = Task.detached(priority: .userInitiated) { () -> SpellPalette? in
            let visible = request.removed.isEmpty && request.favorites.isEmpty ? assets : assets.compactMap { asset in
                guard !request.removed.contains(asset.id) else { return nil }
                guard let favorite = request.favorites[asset.id], asset.isFavorite != favorite else { return asset }
                var updated = asset
                updated.isFavorite = favorite
                return updated
            }
            guard !Task.isCancelled else { return nil }
            return SpellPalette.build(visible, year: request.year, today: today)
        }
        let updated = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, let updated, updated.year == year else { return }
        if model?.year != updated.year {
            selected = PalettePageLayout.initialChip(year: updated.year, today: today)
        }
        model = updated
    }

    private func firstLine(_ first: SpellPalette.YearFirst) -> String {
        switch first {
        case .newCountry(let country): "First time in \(country)"
        case .change(let previousYear, let percent): "\(percent >= 0 ? "+" : "")\(percent.formatted())% vs \(previousYear)"
        }
    }
}

private struct PaletteDetails: View {
    let page: SpellPalette
    let selected: Int

    @Environment(Router.self) private var router
    @ScaledMetric(relativeTo: .body) private var tileSize: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if selected == PalettePageLayout.labelIndex {
                Text(verbatim: "\(page.year) in numbers").sectionTitleStyle()
                stats
            } else {
                let month = LocalClock.string(LocalClock.date(year: page.year, month: selected + 1), .monthLong)
                VStack(alignment: .leading, spacing: 4) {
                    Text(month).sectionTitleStyle()
                    switch page.months[selected] {
                    case .painted(let painted):
                        Text(([palettePhotoCount(painted.count), favorites(painted.favoriteCount)] + [painted.topCities.joined(separator: ", ")])
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline.weight(.semibold))
                        Text(source(painted.standout)).font(.subheadline).foregroundStyle(Tokens.textSecondary)
                    case .empty:
                        Text("Unpainted · No photos in \(month)").foregroundStyle(Tokens.textSecondary)
                    case .ahead:
                        Text("Not yet").foregroundStyle(Tokens.textSecondary)
                    }
                }
                if case .painted(let painted) = page.months[selected] {
                    swatches(painted.standout.colors)
                    photos(painted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func favorites(_ count: Int) -> String {
        "\(count.formatted()) \(count == 1 ? "favorite" : "favorites")"
    }

    private func source(_ standout: SpellPalette.Standout) -> String {
        let asset = standout.asset
        switch standout.reason {
        case .favorite:
            let date = LocalClock.string(asset.localDate, .dayMonth)
            let location = asset.city.flatMap { $0.isEmpty ? nil : ", \($0)" } ?? ""
            return "Colors from a favorite · \(date)\(location)"
        case .busiestDay(let date):
            return "Colors from \(LocalClock.string(date, .dayMonth)), the busiest day"
        case .newest:
            return "Newest photo · \(LocalClock.string(asset.localDate, .dayMonth))"
        }
    }

    private func swatches(_ colors: [UInt32]) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                let hex = String(format: "#%06X", color)
                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(hex: color))
                        .frame(height: 14)
                    Text(verbatim: hex)
                        .font(.caption.monospaced())
                        .foregroundStyle(Tokens.textSecondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Color \(hex)")
            }
        }
    }

    private func photos(_ month: SpellPalette.PaintedMonth) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(PalettePageLayout.photoStrip(for: month)) { asset in
                    Button { router.openViewer(asset, in: month.assets) } label: {
                        AssetTile(asset: asset, size: max(Tokens.tapTarget, tileSize), radius: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(asset.accessibilityLabel)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var stats: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 8)], spacing: 8) {
            ForEach(Array(page.stats.tiles.enumerated()), id: \.offset) { _, item in tile(item.title, item.value) }
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text(value).font(.headline).monospacedDigit()
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

func palettePhotoCount(_ count: Int) -> String {
    "\(count.formatted()) \(count == 1 ? "photo" : "photos")"
}
