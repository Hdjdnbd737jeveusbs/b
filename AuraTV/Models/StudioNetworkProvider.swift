import Foundation

// MARK: - Featured Networks & Studios Catalog Metadata + TMDB Discover Queries

struct StudioNetworkProvider: Identifiable, Hashable, Sendable {
    enum FilterKind: String, Sendable {
        case tvNetwork = "with_networks"
        case movieCompany = "with_companies"
    }

    let id: String
    let displayName: String
    let badgeWordmark: String
    let tmdbId: Int
    let filterKind: FilterKind
    let subtitle: String

    var mediaType: String {
        filterKind == .tvNetwork ? "series" : "movie"
    }

    var discoverEndpoint: String {
        filterKind == .tvNetwork ? "discover/tv" : "discover/movie"
    }

    func discoverQueryItems(page: Int = 1) -> [URLQueryItem] {
        [
            URLQueryItem(name: filterKind.rawValue, value: "\(tmdbId)"),
            URLQueryItem(name: "sort_by", value: "popularity.desc"),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: "\(max(1, page))")
        ]
    }

    static let appleTVPlus = StudioNetworkProvider(
        id: "apple_tv_plus",
        displayName: "Apple TV+",
        badgeWordmark: "tv+",
        tmdbId: 2552,
        filterKind: .tvNetwork,
        subtitle: "Apple Originals"
    )

    static let hbo = StudioNetworkProvider(
        id: "hbo",
        displayName: "HBO",
        badgeWordmark: "HBO",
        tmdbId: 49,
        filterKind: .tvNetwork,
        subtitle: "Prestige Drama & Comedy"
    )

    static let netflix = StudioNetworkProvider(
        id: "netflix",
        displayName: "Netflix",
        badgeWordmark: "NETFLIX",
        tmdbId: 213,
        filterKind: .tvNetwork,
        subtitle: "Original Series"
    )

    static let a24 = StudioNetworkProvider(
        id: "a24",
        displayName: "A24",
        badgeWordmark: "A24",
        tmdbId: 41077,
        filterKind: .movieCompany,
        subtitle: "Independent Cinema"
    )

    static let fx = StudioNetworkProvider(
        id: "fx",
        displayName: "FX",
        badgeWordmark: "FX",
        tmdbId: 88,
        filterKind: .tvNetwork,
        subtitle: "Fearless Television"
    )

    static let disneyPlus = StudioNetworkProvider(
        id: "disney_plus",
        displayName: "Disney+",
        badgeWordmark: "Disney+",
        tmdbId: 2739,
        filterKind: .tvNetwork,
        subtitle: "Originals & Franchises"
    )

    static let primeVideo = StudioNetworkProvider(
        id: "prime_video",
        displayName: "Prime Video",
        badgeWordmark: "prime video",
        tmdbId: 1024,
        filterKind: .tvNetwork,
        subtitle: "Amazon Originals"
    )

    static let featured: [StudioNetworkProvider] = [
        .appleTVPlus,
        .hbo,
        .netflix,
        .a24,
        .fx,
        .disneyPlus,
        .primeVideo
    ]
}
