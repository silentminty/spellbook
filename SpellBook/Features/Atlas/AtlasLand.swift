import CoreGraphics
import Foundation
import simd

/// Natural Earth coastlines bundled with the app. See Tools/AtlasLand/README.md.
nonisolated struct AtlasLand: Sendable {
    struct Vertex: Sendable {
        let point: GeoPoint
        let vector: SIMD3<Double>
    }

    // The CGPath is an immutable copy of the path built on the decode thread.
    struct Line: @unchecked Sendable {
        let vertices: [Vertex]
        let coarse: [Vertex]
        let flat: CGPath
        let flatBounds: CGRect
    }

    let coast: [Line]
    let borders: [Line]

    private struct Encoded: Decodable {
        let land: String
        let bor: String
    }

    static let bundled = Task.detached(priority: .utility) { () -> AtlasLand? in
        guard let url = Bundle.main.url(forResource: "land", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? AtlasLand(data: data)
    }

    init(data: Data) throws {
        let encoded = try JSONDecoder().decode(Encoded.self, from: data)
        coast = Self.decode(encoded.land, closed: true)
        borders = Self.decode(encoded.bor, closed: false)
    }

    private static func decode(_ source: String, closed: Bool) -> [Line] {
        source.split(separator: ";").compactMap { line in
            let deltas = line.replacingOccurrences(of: "-", with: ",-").split(separator: ",").compactMap { Int($0) }
            guard deltas.count.isMultiple(of: 2), deltas.count >= (closed ? 6 : 4) else { return nil }
            var longitude = 0, latitude = 0
            var vertices: [Vertex] = []
            for i in stride(from: 0, to: deltas.count, by: 2) {
                longitude += deltas[i]
                latitude += deltas[i + 1]
                let point = GeoPoint(lat: Double(latitude) / 20, lon: Double(longitude) / 20)
                vertices.append(Vertex(point: point, vector: AtlasProjection.vector(at: point)))
            }

            let flat = CGMutablePath()
            flat.move(to: AtlasProjection.mercatorPoint(vertices[0].point))
            for vertex in vertices.dropFirst() { flat.addLine(to: AtlasProjection.mercatorPoint(vertex.point)) }
            if closed { flat.closeSubpath() }

            var coarse = [vertices[0]]
            for vertex in vertices.dropFirst().dropLast() {
                if simd_distance_squared(vertex.vector, coarse[coarse.count - 1].vector) > 0.0001 {
                    coarse.append(vertex)
                }
            }
            coarse.append(vertices[vertices.count - 1])
            guard let path = flat.copy() else { return nil }
            return Line(
                vertices: vertices, coarse: coarse.count >= 4 ? coarse : vertices,
                flat: path, flatBounds: path.boundingBox)
        }
    }
}
