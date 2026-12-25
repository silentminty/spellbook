import Testing
import Foundation
import CoreGraphics
@testable import immich_native

/// Sample payloads shaped like Immich 3.4.2 responses.
struct DTODecodingTests {
    let decoder = ImmichCoding.decoder()

    @Test func serverVersion() throws {
        let json = #"{"major":3,"minor":4,"patch":2,"prerelease":null,"featureLevel":12}"#
        let v = try decoder.decode(ServerVersionDTO.self, from: Data(json.utf8))
        #expect(v.display == "v3.4.2")
    }

    @Test func user() throws {
        let json =
            #"{"id":"6f0b1c2a-1111-4222-8333-444455556666","name":"Sam","email":"s@example.com","isAdmin":true,"avatarColor":"blue","createdAt":"2024-01-02T03:04:05.000Z"}"#
        let u = try decoder.decode(UserDTO.self, from: Data(json.utf8))
        #expect(u.name == "Sam")
    }

    @Test func columnarBucket() throws {
        let json = """
            {"id":["a","b"],"fileCreatedAt":["2025-12-10T18:42:00.000Z","2025-12-09T08:00:00Z"],
             "createdAt":["2025-12-10T18:50:00.000Z","2025-12-09T08:10:00.000Z"],
             "localOffsetHours":[0,-5.5],"isImage":[true,false],"isFavorite":[false,true],"isTrashed":[false,false],
             "ratio":[1.333,0.5625],"duration":[null,42000],"livePhotoVideoId":["lp1",null],
             "thumbhash":["1QcSHQRnh493V4dIh4eXh1h4kJUI",null],"ownerId":["o","o"],"projectionType":[null,null],
             "visibility":["timeline","timeline"],"city":["Lisbon",null],"country":["Portugal",null],
             "latitude":[38.72,null],"longitude":[-9.14,null],"stack":[["s1","3"],null]}
            """
        let dto = try decoder.decode(TimeBucketAssetsDTO.self, from: Data(json.utf8))
        let assets = TimelineAdapter.assets(from: dto)
        #expect(assets.count == 2)
        #expect(assets[0].isLivePhoto)
        #expect(assets[0].city == "Lisbon")
        #expect(assets[0].stackCount == 3)
        #expect(assets[1].isVideo)
        #expect(assets[1].durationMs == 42000)
        #expect(LocalClock.clock(assets[1].localDate) == "02:30")
    }

    @Test func assetDetailIntegerAndStringDuration() throws {
        let base = """
            {"id":"x","type":"VIDEO","fileCreatedAt":"2024-03-14T10:00:00.000Z","localDateTime":"2024-03-14T11:00:00.000Z",
             "originalFileName":"IMG_1.MOV","isFavorite":false,"isTrashed":false,"thumbhash":null,"width":1920,"height":1080,
             "exifInfo":{"city":"Sintra","make":"Apple","model":"iPhone 17 Pro","fNumber":1.8,"exposureTime":"1/250","iso":64,"focalLength":6.8,"fileSizeInByte":12345},
             "people":[{"id":"p1","name":"Maya","birthDate":"2021-05-02","thumbnailPath":"/x","isHidden":false}],
             "duration":DURATION}
            """
        let a = try decoder.decode(
            AssetDTO.self, from: Data(base.replacingOccurrences(of: "DURATION", with: "42000").utf8))
        #expect(a.durationMs == 42000)
        let b = try decoder.decode(
            AssetDTO.self, from: Data(base.replacingOccurrences(of: "DURATION", with: "\"0:00:42.000000\"").utf8))
        #expect(b.durationMs == 42000)
        let asset = Asset(dto: a)
        #expect(asset.localOffsetHours == 1)
        #expect(a.people?.first?.name == "Maya")
        #expect(a.people?.first?.faces == nil)
    }

    @Test func embeddedFacesAndNamedCoOccurrences() throws {
        let json = """
            {"id":"a","type":"IMAGE","fileCreatedAt":"2024-01-01T12:00:00Z","people":[
                {"id":"subject","name":"Maya","faces":[
                    {"id":"small","boundingBoxX1":0,"boundingBoxX2":125,"boundingBoxY1":0,"boundingBoxY2":125,
                     "imageWidth":1000,"imageHeight":500},
                    {"id":"large","boundingBoxX1":125,"boundingBoxX2":375,"boundingBoxY1":125,"boundingBoxY2":375,
                     "imageWidth":1000,"imageHeight":500}
                ]},
                {"id":"partner","name":"Leo","faces":[]},
                {"id":"partner","name":"Leo"},
                {"id":"unnamed","name":""},
                {"id":"hidden","name":"Sam","isHidden":true}
            ]}
            """
        let dto = try decoder.decode(AssetDTO.self, from: Data(json.utf8))
        #expect(dto.people?.first?.faces?.map(\.id) == ["small", "large"])
        let entry = PersonAsset(dto: dto, personID: "subject")
        #expect(entry.otherNamedPersonIDs == ["partner"])
        #expect(entry.faceBox == CGRect(x: 0.125, y: 0.25, width: 0.25, height: 0.5))
        #expect(PersonAsset(dto: dto, personID: "partner").faceBox == nil)

        let data = try JSONEncoder().encode(entry)
        let restored = try JSONDecoder().decode(PersonAsset.self, from: data)
        #expect(restored.otherNamedPersonIDs == entry.otherNamedPersonIDs)
        #expect(restored.faceBox == entry.faceBox)
    }

    @Test func searchResponse() throws {
        let json = """
            {"albums":{"total":0,"count":0,"items":[],"facets":[]},
             "assets":{"total":1,"count":1,"facets":[],"nextCursor":"eyJvZmZzZXQiOjEwMH0","items":[
               {"id":"x","type":"IMAGE","fileCreatedAt":"2024-03-14T10:00:00Z","localDateTime":"2024-03-14T10:00:00Z","originalFileName":"a.jpg","isFavorite":true,"isTrashed":false,"thumbhash":null,"duration":null}]}}
            """
        let r = try decoder.decode(SearchResponseDTO.self, from: Data(json.utf8))
        #expect(r.assets.items.count == 1)
        #expect(r.assets.nextCursor != nil)
    }

    @Test func peopleAndFaces() throws {
        let people =
            #"{"total":1,"hidden":0,"hasNextPage":false,"people":[{"id":"p","name":"Maya","birthDate":null,"thumbnailPath":"/t","isHidden":false,"otherPeople":[],"sharedBy":[],"sharedWith":[]}]}"#
        let p = try decoder.decode(PeopleResponseDTO.self, from: Data(people.utf8))
        #expect(p.people.first?.name == "Maya")
        let faces =
            #"[{"id":"f","boundingBoxX1":100,"boundingBoxX2":300,"boundingBoxY1":50,"boundingBoxY2":250,"imageWidth":1000,"imageHeight":500,"person":null,"sourceType":"machine-learning"}]"#
        let f = try decoder.decode([FaceDTO].self, from: Data(faces.utf8))
        #expect(abs(f[0].unitRect.minX - 0.1) < 0.0001)
        #expect(abs(f[0].unitRect.height - 0.4) < 0.0001)
    }

    @Test func searchBodyEncodesFilterShape() throws {
        var filter = SearchFilterDTO()
        filter.personIds = .init(all: ["p1"])
        filter.ocr = .init(matches: "exit")
        let body = MetadataSearchBody(filter: filter, size: 100)
        let data = try ImmichCoding.encoder().encode(body)
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let f = obj["filter"] as! [String: Any]
        #expect((f["personIds"] as! [String: Any])["all"] as! [String] == ["p1"])
        #expect((f["ocr"] as! [String: Any])["matches"] as! String == "exit")
    }

    @Test func hasValueFilterEncodesNotNull() throws {
        var filter = SearchFilterDTO()
        filter.make = .init()
        let data = try ImmichCoding.encoder().encode(filter)
        #expect(String(decoding: data, as: UTF8.self) == #"{"make":{"ne":null}}"#)
        #expect(!filter.isEmpty)
    }

    @Test func thumbhashDecodes() throws {
        let rgba = try #require(Thumbhash.decode(base64: "1QcSHQRnh493V4dIh4eXh1h4kJUI"))
        #expect(rgba.width > 0 && rgba.height > 0)
        #expect(rgba.pixels.count == rgba.width * rgba.height * 4)
    }

    @Test func thumbhashAverageColor() throws {
        // Header-only hashes: full lightness with neutral color is white, zero lightness is black.
        let white = try #require(Thumbhash.averageRGBA(base64: "PwgCAAA="))
        #expect(white.r > 0.95 && white.g > 0.95 && white.b > 0.95 && white.a == 1)
        let black = try #require(Thumbhash.averageRGBA(base64: "AAgCAAA="))
        #expect(black.r < 0.05 && black.g < 0.05 && black.b < 0.05)
        // A real hash: the header's color matches the mean of the decoded image.
        let hash = "1QcSHQRnh493V4dIh4eXh1h4kJUI"
        let avg = try #require(Thumbhash.averageRGBA(base64: hash))
        let rgba = try #require(Thumbhash.decode(base64: hash))
        let n = Double(rgba.width * rgba.height)
        func mean(_ c: Int) -> Double {
            stride(from: c, to: rgba.pixels.count, by: 4).reduce(0) { $0 + Double(rgba.pixels[$1]) } / n / 255
        }
        #expect(abs(avg.r - mean(0)) < 0.08 && abs(avg.g - mean(1)) < 0.08 && abs(avg.b - mean(2)) < 0.08)
        #expect(Thumbhash.averageRGBA(base64: "not a hash") == nil)
    }

    @Test func urlNormalization() {
        #expect(ImmichClient.normalize("photos.lan:2283/api/")?.absoluteString == "https://photos.lan:2283")
        #expect(ImmichClient.normalize("http://10.0.0.2:2283")?.absoluteString == "http://10.0.0.2:2283")
        #expect(ImmichClient.normalize("") == nil)
    }
}
