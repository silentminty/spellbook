import Foundation

nonisolated enum DaydreamTile {
    struct Light {
        let sun: Bool
        /// Coordinates in the upper half of the ellipse, from its top left.
        let x: Double
        let y: Double
    }

    static func light(at minute: Int) -> Light {
        let sunrise = 390, sunset = 1140
        let sun = (sunrise..<sunset).contains(minute)
        let daylight = sunset - sunrise
        let elapsed = (minute - sunset + 1440) % 1440
        let angle =
            Double.pi
            * (sun
                ? Double(minute - sunrise) / Double(daylight)
                : Double(elapsed) / Double(1440 - daylight))
        return Light(sun: sun, x: (1 - cos(angle)) / 2, y: 1 - sin(angle))
    }

    struct Title {
        let minute: Int
        let kicker: String
        let spoken: String

        init(_ photo: Asset) {
            minute = LocalClock.minuteOfDay(photo.localDate)
            let time = DaydreamTrack.time(minute) + (minute < 720 ? " AM" : " PM")
            let year = String(LocalClock.year(photo.localDate))
            let place = [photo.city, photo.country].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            kicker = "\(time), \(year)"
            spoken = [time, place, year].compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// Even an empty tile must wake up for the next draw.
    static func nextUpdate(in photos: [Asset], after now: Date, calendar: Calendar = .current) -> Date? {
        DaydreamRules.nextChange(in: photos, after: now, calendar: calendar)
            ?? calendar.date(byAdding: .day, value: 1, to: DaydreamRules.dayStart(now, calendar: calendar))
    }
}
