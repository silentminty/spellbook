import Foundation

/// What a Wide world photo's place is called: a town or landmark, and the state or country it is in.
nonisolated struct WideWorldName: Equatable, Sendable {
    var title: String
    var region: String?

    /// "Memphis, Florida"
    var spoken: String { [title, region].compactMap { $0 }.joined(separator: ", ") }

    /// What a map lookup adds for a photo the server knows no town for.
    struct Landmark: Codable, Equatable, Sendable {
        /// "Kenai Fjords National Park"
        var name: String?
        /// "Alaska"
        var state: String?
    }

    /// The town first, then a landmark, then the state, then the country. Nil without any.
    /// `state` is the server's state for the town.
    init?(_ asset: Asset, state: String? = nil, landmark: Landmark? = nil) {
        func known(_ text: String?) -> String? { text?.isEmpty == false ? text : nil }
        let country = known(asset.country).map { $0 == "United States of America" ? "United States" : $0 },
            state = known(state) ?? known(landmark?.state)
        guard let title = known(asset.city) ?? known(landmark?.name) ?? state ?? country else { return nil }
        self.title = title
        let around = Self.namesStates(country) ? state ?? country : country
        // A state or country on its own needs nothing under it.
        region = title == state || title == country ? nil : around
    }

    /// Countries where people name the state, not the country, after a town.
    static func namesStates(_ country: String?) -> Bool {
        guard let country else { return false }
        return ["United States", "United States of America", "Canada", "Australia"].contains(country)
    }

    /// Photos this close to each other, about a mile, share one lookup.
    static func cell(_ point: GeoPoint) -> String {
        "\(Int((point.lat * 50).rounded())),\(Int((point.lon * 50).rounded()))"
    }

    /// Maps abbreviate states ("AK"); the server spells them out, and so does the app.
    static func fullState(_ name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        return states[name] ?? name
    }

    private static let states: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado",
        "CT": "Connecticut", "DE": "Delaware", "DC": "District of Columbia", "FL": "Florida", "GA": "Georgia",
        "HI": "Hawaii",
        "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky",
        "LA": "Louisiana",
        "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota",
        "MS": "Mississippi",
        "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey",
        "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio",
        "OK": "Oklahoma",
        "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota",
        "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington",
        "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming", "PR": "Puerto Rico",
        "AB": "Alberta", "BC": "British Columbia", "MB": "Manitoba", "NB": "New Brunswick",
        "NL": "Newfoundland and Labrador",
        "NS": "Nova Scotia", "NT": "Northwest Territories", "NU": "Nunavut", "ON": "Ontario",
        "PE": "Prince Edward Island",
        "QC": "Quebec", "SK": "Saskatchewan", "YT": "Yukon",
        "NSW": "New South Wales", "QLD": "Queensland", "SA": "South Australia", "TAS": "Tasmania", "VIC": "Victoria",
        "ACT": "Australian Capital Territory",
    ]
}
