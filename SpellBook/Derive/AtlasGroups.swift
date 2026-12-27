import CoreGraphics
import Foundation
import simd

extension Atlas {
    /// Groups are a forest. A node is stored only when spots form or when two or more groups merge.
    /// An unchanged group keeps its id across levels, so a zoom can animate only the actual splits.
    nonisolated struct Library: Sendable {
        struct Group: Sendable {
            let point: GeoPoint
            let vector: SIMD3<Double>
            let radius: Double
            let level: Int
            let children: [Int]
            let count: Int
            let newestIndex: Int
            let representativeIndex: Int
            let biggestSpotCount: Int
            let places: [Place: Int]
        }

        let assets: [Asset]
        let groups: [Group]
        let roots: [Int]
        let openingCenter: GeoPoint?
        let coverage: Coverage
        let tilePlaces: [TilePlace]
        private let parents: [Int?]
        private let assetIndexByID: [String: Int]
        private let spotByAssetIndex: [Int]
        private let spotAssets: [[Int]]

        var count: Int { assets.count }
        var isAvailable: Bool { count > 0 }
        func asset(_ id: String) -> Asset? { assetIndexByID[id].map { assets[$0] } }

        init(
            assets input: [Asset] = [], removed: Set<String> = [], favorites: [String: Bool] = [:],
            matching ids: Set<String>? = nil
        ) throws {
            var assets: [Asset] = []
            var points: [GeoPoint] = []
            var vectors: [SIMD3<Double>] = []
            var assetIndexByID: [String: Int] = [:]
            for (index, asset) in input.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                guard !removed.contains(asset.id), ids?.contains(asset.id) != false,
                    let point = Atlas.location(of: asset), assetIndexByID[asset.id] == nil
                else { continue }
                assetIndexByID[asset.id] = assets.count
                var asset = asset
                if let favorite = favorites[asset.id] { asset.isFavorite = favorite }
                assets.append(asset)
                points.append(point)
                vectors.append(AtlasProjection.vector(at: point))
            }

            let buckets = try Self.cluster(Array(assets.indices), vectors: vectors, chord: Atlas.spotChord)
            var groups: [Group] = []
            groups.reserveCapacity(buckets.count)
            var groupVectors: [SIMD3<Double>] = []
            groupVectors.reserveCapacity(buckets.count)
            var spotAssets: [[Int]] = []
            var spotByAssetIndex = [Int](repeating: 0, count: assets.count)
            var allPlaces: [Place: Int] = [:]

            for bucket in buckets {
                try Task.checkCancellation()
                let members = [bucket.leader] + bucket.members
                var newest = bucket.leader
                var favorite: Int?
                var places: [Place: Int] = [:]
                for (index, member) in members.enumerated() {
                    if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                    let asset = assets[member]
                    if ByHeart.newestFirst(asset, assets[newest]) { newest = member }
                    if asset.isFavorite, favorite.map({ ByHeart.newestFirst(asset, assets[$0]) }) ?? true {
                        favorite = member
                    }
                    let place = Place(asset)
                    places[place, default: 0] += 1
                    allPlaces[place, default: 0] += 1
                    spotByAssetIndex[member] = groups.count
                }
                let point = points[bucket.leader], vector = vectors[bucket.leader]
                groups.append(
                    Group(
                        point: point, vector: vector, radius: 0, level: 0, children: [],
                        count: members.count, newestIndex: newest, representativeIndex: favorite ?? newest,
                        biggestSpotCount: members.count, places: places))
                groupVectors.append(vector)
                spotAssets.append(members)
            }

            var parents = [Int?](repeating: nil, count: groups.count)
            // A spot alone in its cell and the 26 surrounding cells cannot merge in any finer band.
            // Hold those spots out of the early passes. This matters for widely scattered libraries.
            let earlyLevel = Atlas.level(at: lightSpacing * Atlas.earthRadius / 6_000)
            let earlyChord = Atlas.chord(forRadians: lightSpacing / Atlas.scale(at: earlyLevel))
            var (current, isolated) = try Self.partition(
                Array(groups.indices), vectors: groupVectors, chord: earlyChord)
            var openingGroups: [Int] = []
            var areas: [Int] = []
            for level in 1...Atlas.topLevel {
                try Task.checkCancellation()
                if level == earlyLevel + 1 {
                    current.append(contentsOf: isolated)
                    isolated = []
                }
                if current.count > 1 {
                    let chord = Atlas.chord(forRadians: lightSpacing / Atlas.scale(at: level))
                    let merged = try Self.cluster(current, vectors: groupVectors, chord: chord)
                    current.removeAll(keepingCapacity: true)
                    for bucket in merged {
                        if bucket.members.isEmpty {
                            current.append(bucket.leader)
                            continue
                        }
                        try Task.checkCancellation()
                        let id = groups.count
                        let leader = groups[bucket.leader]
                        let children = [bucket.leader] + bucket.members
                        var count = leader.count
                        var newest = leader.newestIndex
                        var representative = leader.representativeIndex
                        var biggest = leader.biggestSpotCount
                        var radius = leader.radius
                        var places = leader.places
                        parents[bucket.leader] = id
                        for childID in bucket.members {
                            let child = groups[childID]
                            parents[childID] = id
                            count += child.count
                            radius = max(radius, child.radius + simd_distance(child.vector, leader.vector))
                            if ByHeart.newestFirst(assets[child.newestIndex], assets[newest]) {
                                newest = child.newestIndex
                            }
                            if child.biggestSpotCount > biggest
                                || (child.biggestSpotCount == biggest
                                    && ByHeart.newestFirst(assets[child.representativeIndex], assets[representative]))
                            {
                                biggest = child.biggestSpotCount
                                representative = child.representativeIndex
                            }
                            for (place, total) in child.places { places[place, default: 0] += total }
                        }
                        groups.append(
                            Group(
                                point: leader.point, vector: leader.vector, radius: min(2, radius), level: level,
                                children: children, count: count, newestIndex: newest,
                                representativeIndex: representative, biggestSpotCount: biggest,
                                places: places))
                        groupVectors.append(leader.vector)
                        parents.append(nil)
                        current.append(id)
                    }
                }
                if level == Atlas.openingLevel { openingGroups = current }
                if level == Atlas.tileLevel { areas = current }
            }
            var tilePlaces: [TilePlace] = []
            tilePlaces.reserveCapacity(areas.count)
            for (index, area) in areas.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                let photo = groups[area].representativeIndex
                tilePlaces.append(TilePlace(point: points[photo], photo: assets[photo]))
            }

            self.assets = assets
            self.groups = groups
            roots = current
            openingCenter = try Self.openingCenter(openingGroups, groups: groups)
            coverage = Coverage(count: assets.count, places: allPlaces, spotCount: buckets.count)
            self.tilePlaces = tilePlaces
            self.parents = parents
            self.assetIndexByID = assetIndexByID
            self.spotByAssetIndex = spotByAssetIndex
            self.spotAssets = spotAssets
        }

        func parent(of id: Int) -> Int? { groups.indices.contains(id) ? parents[id] : nil }

        func group(containing assetID: String, at scale: Double, spacing: Double = Atlas.lightSpacing) -> Int? {
            group(containing: assetID, atLevel: Atlas.level(at: scale, spacing: spacing))
        }

        private func group(containing assetID: String, atLevel level: Int) -> Int? {
            guard let index = assetIndexByID[assetID] else { return nil }
            return ancestor(of: spotByAssetIndex[index], at: level)
        }

        func ancestor(of group: Int, at level: Int) -> Int {
            var id = group
            while let parent = parents[id], groups[parent].level <= level { id = parent }
            return id
        }

        func tilePlace(containing assetID: String) -> TilePlace? {
            guard let id = group(containing: assetID, at: Atlas.scale(at: Atlas.tileLevel)),
                let point = Atlas.location(of: representative(in: id))
            else { return nil }
            return TilePlace(point: point, photo: representative(in: id))
        }

        func newest(in id: Int) -> Asset { assets[groups[id].newestIndex] }
        func representative(in id: Int) -> Asset { assets[groups[id].representativeIndex] }

        /// The spot a group's round photo comes from. The group's own point can belong to a smaller place in it.
        func photoSpot(in id: Int) -> Group { groups[spotByAssetIndex[groups[id].representativeIndex]] }

        /// Visits the visible cut of the tree without walking the assets below it.
        /// `atPhoto` places each group where its photo was taken.
        func visible(
            camera: AtlasCamera, in viewport: CGRect, spacing: Double = Atlas.lightSpacing, atPhoto: Bool = false
        ) -> [Light] {
            let projection = camera.projection
            let level = Atlas.level(at: camera.scale, spacing: spacing)
            var lights: [Light] = []

            func visit(_ id: Int) {
                let group = groups[id]
                if group.level <= level {
                    let place = atPhoto ? photoSpot(in: id) : group
                    let point = projection.project(place.point, vector: place.vector)
                    guard point.isVisible, viewport.contains(point.offset) else { return }
                    lights.append(Light(id: id, position: point.offset, opacity: point.opacity, count: group.count))
                } else if projection.mayIntersect(viewport, at: group.point, vector: group.vector, radius: group.radius)
                {
                    for child in group.children { visit(child) }
                }
            }
            for root in roots { visit(root) }
            return lights
        }

        /// The membership at the tapped scale and a photo that identifies the corresponding area after a rebuild.
        struct OpenArea: Sendable {
            let assetIDs: [String]
            let anchorID: String
            let level: Int
        }

        @concurrent func openArea(for id: Int, anchorID: String, level: Int) async throws -> OpenArea {
            var ids: [String] = []
            try visitPhotos(in: id) { ids.append($0.id) }
            return OpenArea(assetIDs: ids, anchorID: anchorID, level: level)
        }

        /// Keep the tapped members that still match. After a rebuild, also look for new matches
        /// in the corresponding area of the full library.
        @concurrent func photos(
            in selection: OpenArea, includingMatchesFrom fullLibrary: Library? = nil, omittingCountry: Bool = false
        ) async throws -> AreaPhotos? {
            var photos: [Asset] = []
            var places: [Place: Int] = [:]
            var included: Set<String> = []
            var area = fullLibrary?.group(containing: selection.anchorID, atLevel: selection.level)
            func include(_ id: String) {
                guard let index = assetIndexByID[id], included.insert(id).inserted else { return }
                let photo = assets[index]
                photos.append(photo)
                places[Place(photo), default: 0] += 1
            }
            for (offset, id) in selection.assetIDs.enumerated() {
                if offset.isMultiple(of: 1024) { try Task.checkCancellation() }
                include(id)
                if area == nil { area = fullLibrary?.group(containing: id, atLevel: selection.level) }
            }
            if let area, let fullLibrary {
                try fullLibrary.visitPhotos(in: area) { include($0.id) }
            }
            guard !photos.isEmpty else { return nil }
            photos.sort(by: ByHeart.newestFirst)
            try Task.checkCancellation()
            return AreaPhotos(assets: photos, places: places, omittingCountry: omittingCountry)
        }

        private func visitPhotos(in id: Int, _ visit: (Asset) -> Void) throws {
            var stack = [id]
            while let next = stack.popLast() {
                try Task.checkCancellation()
                let group = groups[next]
                if group.level == 0 {
                    for (index, assetIndex) in spotAssets[next].enumerated() {
                        if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                        visit(assets[assetIndex])
                    }
                } else {
                    stack.append(contentsOf: group.children)
                }
            }
        }

        /// The opening points toward the hemisphere with the most photos among evenly spaced directions.
        private static func openingCenter(_ ids: [Int], groups: [Group]) throws -> GeoPoint? {
            guard let biggest = ids.max(by: { groups[$0].count < groups[$1].count }) else { return nil }
            let weighted = ids.reduce(into: SIMD3<Double>.zero) { $0 += groups[$1].vector * Double(groups[$1].count) }
            let goldenAngle = Double.pi * (3 - sqrt(5.0))
            var directions = [groups[biggest].vector]
            if simd_length_squared(weighted) > 1e-12 { directions.append(simd_normalize(weighted)) }
            for i in 0..<162 {
                let z = 1 - 2 * (Double(i) + 0.5) / 162
                let r = sqrt(1 - z * z), angle = goldenAngle * Double(i)
                directions.append(SIMD3(r * cos(angle), r * sin(angle), z))
            }
            var best = directions[0], bestCount = -1, bestWeight = -Double.infinity
            for direction in directions {
                try Task.checkCancellation()
                let direction = AtlasCamera(center: AtlasProjection.coordinate(of: direction)).center
                let vector = AtlasProjection.vector(at: direction)
                var count = 0
                for id in ids where simd_dot(vector, groups[id].vector) >= 0 { count += groups[id].count }
                let weight = simd_dot(vector, weighted)
                if count > bestCount || (count == bestCount && weight > bestWeight) {
                    best = vector
                    bestCount = count
                    bestWeight = weight
                }
            }
            return AtlasProjection.coordinate(of: best)
        }

        private struct Bucket {
            let leader: Int
            let nextInCell: Int
            var members: [Int] = []
        }

        private static let yStride: Int64 = 1 << 21
        private static let xStride: Int64 = 1 << 42
        private static let neighbors: [Int64] = {
            var offsets: [Int64] = []
            for x in -1...1 {
                for y in -1...1 {
                    let column = Int64(x) * xStride + Int64(y) * yStride
                    for z in -1...1 where x != 0 || y != 0 || z != 0 {
                        offsets.append(column + Int64(z))
                    }
                }
            }
            return offsets
        }()

        // Each signed coordinate needs fewer than 21 bits at the smallest (25 m) radius.
        private static func cell(_ point: SIMD3<Double>, inverse: Double) -> Int64 {
            let x = Int64(floor(point.x * inverse)), y = Int64(floor(point.y * inverse)),
                z = Int64(floor(point.z * inverse))
            return x * xStride + y * yStride + z
        }

        private static func partition(
            _ ids: [Int], vectors: [SIMD3<Double>], chord: Double
        ) throws -> (nearby: [Int], isolated: [Int]) {
            let inverse = 1 / chord
            var cells: [Int64: Int] = [:]
            cells.reserveCapacity(ids.count)
            var keys: [Int64] = []
            keys.reserveCapacity(ids.count)
            for (index, id) in ids.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                let key = cell(vectors[id], inverse: inverse)
                keys.append(key)
                cells[key, default: 0] += 1
            }
            var nearby: [Int] = [], isolated: [Int] = []
            for (index, key) in keys.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                if (cells[key] ?? 0) > 1 || neighbors.contains(where: { cells[key + $0] != nil }) {
                    nearby.append(ids[index])
                } else {
                    isolated.append(ids[index])
                }
            }
            return (nearby, isolated)
        }

        /// Fixed leaders keep searching local even for many photos at identical coordinates.
        private static func cluster(_ ids: [Int], vectors: [SIMD3<Double>], chord: Double) throws -> [Bucket] {
            let inverse = 0.5 / chord, squared = chord * chord
            var cells: [Int64: Int] = [:]
            cells.reserveCapacity(ids.count)
            var buckets: [Bucket] = []
            for (index, id) in ids.enumerated() {
                if index.isMultiple(of: 1024) { try Task.checkCancellation() }
                let point = vectors[id]
                let scaled = point * inverse
                let x = floor(scaled.x), y = floor(scaled.y), z = floor(scaled.z)
                let key = Int64(x) * xStride + Int64(y) * yStride + Int64(z)
                let head = cells[key] ?? -1

                func nearby(_ start: Int) -> Int? {
                    var candidate = start
                    while candidate >= 0 {
                        let bucket = buckets[candidate]
                        if simd_distance_squared(point, vectors[bucket.leader]) <= squared { return candidate }
                        candidate = bucket.nextInCell
                    }
                    return nil
                }

                if let sameCell = nearby(head) {
                    buckets[sameCell].members.append(id)
                    continue
                }
                // These cells are two radii wide. Per axis only the nearer neighboring cell
                // can contain a leader within a radius, so at most seven neighbors need a lookup.
                let dx = scaled.x - x >= 0.5 ? xStride : -xStride
                let dy = scaled.y - y >= 0.5 ? yStride : -yStride
                let dz: Int64 = scaled.z - z >= 0.5 ? 1 : -1
                func match(_ offset: Int64) -> Int? {
                    cells[key + offset].flatMap(nearby)
                }
                let found =
                    match(dx) ?? match(dy) ?? match(dz) ?? match(dx + dy)
                    ?? match(dx + dz) ?? match(dy + dz) ?? match(dx + dy + dz)
                if let found {
                    buckets[found].members.append(id)
                } else {
                    cells[key] = buckets.count
                    buckets.append(Bucket(leader: id, nextInCell: head))
                }
            }
            return buckets
        }
    }
}
