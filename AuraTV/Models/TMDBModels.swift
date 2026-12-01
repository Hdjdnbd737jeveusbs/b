import Foundation

// MARK: - Generic Response

struct TMDBResponse<T: Codable>: Codable {
    let page: Int
    let results: [T]
    let totalPages: Int
    let totalResults: Int
}

extension TMDBResponse: Sendable where T: Sendable {}

// MARK: - Collection

struct TMDBCollectionSummary: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let posterPath: String?
    let backdropPath: String?
}

struct TMDBCollectionDetail: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let parts: [TMDBMovie]?
}

// MARK: - Movie

struct TMDBMovie: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let voteAverage: Double?
    let genreIds: [Int]?
    let adult: Bool?
    let popularity: Double?
}

struct TMDBMovieDetail: Codable, Identifiable, Sendable {
    let id: Int
    let title: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let voteAverage: Double?
    let runtime: Int?
    let genres: [TMDBGenre]?
    let productionCountries: [TMDBCountry]?
    let spokenLanguages: [TMDBLanguage]?
    let status: String?
    let tagline: String?
    let budget: Int?
    let revenue: Int?
    let credits: TMDBCredits?
    let releaseDates: TMDBReleaseDatesResponse?
    let belongsToCollection: TMDBCollectionSummary?
}

// MARK: - Series

struct TMDBSeries: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let genreIds: [Int]?
    let popularity: Double?
    let originCountry: [String]?
}

struct TMDBSeriesDetail: Codable, Identifiable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let genres: [TMDBGenre]?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let seasons: [TMDBSeason]?
    let lastEpisodeToAir: TMDBEpisode?
    let nextEpisodeToAir: TMDBEpisode?
    let status: String?
    let tagline: String?
    let episodeRunTime: [Int]?
    let credits: TMDBCredits?
    let contentRatings: TMDBContentRatingsResponse?
}

// MARK: - Shared Types

struct TMDBGenre: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
}

struct TMDBCastMember: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?
    let order: Int?
}

struct TMDBCrewMember: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let job: String?
    let department: String?
    let profilePath: String?
}

struct TMDBCredits: Codable, Hashable, Sendable {
    let cast: [TMDBCastMember]?
    let crew: [TMDBCrewMember]?
}

struct TMDBImageAsset: Codable, Hashable {
    let filePath: String
    let iso6391: String?
    let aspectRatio: Double?
    let width: Int?
    let height: Int?
}

struct TMDBImagesResponse: Codable, Hashable {
    let id: Int?
    let logos: [TMDBImageAsset]?
    let backdrops: [TMDBImageAsset]?
    let posters: [TMDBImageAsset]?
}

struct TMDBSeason: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let seasonNumber: Int
    let episodeCount: Int?
    let posterPath: String?
    let overview: String?
    let airDate: String?
}

struct TMDBEpisode: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let episodeNumber: Int
    let seasonNumber: Int
    let stillPath: String?
    let airDate: String?
    let voteAverage: Double?
    let runtime: Int?
}

struct TMDBSeasonDetail: Codable {
    let episodes: [TMDBEpisode]?
}

// MARK: - Metadata Types

struct TMDBCountry: Codable, Hashable, Sendable {
    let iso31661: String?
    let name: String?
}

struct TMDBLanguage: Codable, Hashable, Sendable {
    let iso6391: String?
    let englishName: String?
    let name: String?
}

// MARK: - Release Dates / Content Ratings

struct TMDBReleaseDatesResponse: Codable, Sendable {
    let results: [TMDBReleaseDateCountry]?
}

struct TMDBReleaseDateCountry: Codable, Sendable {
    let iso31661: String?
    let releaseDates: [TMDBReleaseDate]?
}

struct TMDBReleaseDate: Codable, Sendable {
    let certification: String?
    let type: Int?
}

struct TMDBContentRatingsResponse: Codable, Sendable {
    let results: [TMDBContentRating]?
}

struct TMDBContentRating: Codable, Sendable {
    let iso31661: String?
    let rating: String?
}

// MARK: - Multi-Search

struct TMDBSearchResponse: Codable, Sendable {
    let page: Int
    let results: [TMDBSearchResult]
    let totalPages: Int
    let totalResults: Int
}

struct TMDBFindResponse: Codable, Sendable {
    let movieResults: [TMDBMovie]?
    let tvResults: [TMDBSeries]?
}

struct TMDBSearchResult: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let mediaType: String?
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let genreIds: [Int]?

    var displayTitle: String { title ?? name ?? "Unknown" }
    var displayDate: String { releaseDate ?? firstAirDate ?? "" }
    var isMovie: Bool { mediaType == "movie" }
}

// MARK: - External IDs

struct TMDBExternalIds: Codable {
    let imdbId: String?
    let freebaseMid: String?
    let freebaseId: String?
    let tvdbId: Int?
    let tvrageId: Int?
    let facebookId: String?
    let instagramId: String?
    let twitterId: String?
}

// MARK: - Videos / Trailers

struct TMDBVideosResponse: Codable {
    let results: [TMDBVideo]?
}

struct TMDBVideo: Codable, Identifiable, Hashable {
    let id: String
    let key: String
    let name: String?
    let site: String?
    let type: String?
    let official: Bool?
}

// MARK: - Person / Actor Details & Combined Credits

struct TMDBPersonDetail: Codable, Identifiable, Sendable {
    let id: Int
    let name: String
    let biography: String?
    let birthday: String?
    let deathday: String?
    let placeOfBirth: String?
    let profilePath: String?
    let knownForDepartment: String?
    let combinedCredits: TMDBPersonCombinedCreditsResponse?
}

struct TMDBPersonCombinedCreditsResponse: Codable, Sendable {
    let cast: [TMDBPersonCredit]?
    let crew: [TMDBPersonCredit]?
}

struct TMDBPersonCredit: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let mediaType: String?
    let title: String?
    let name: String?
    let character: String?
    let job: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let genreIds: [Int]?
    let originCountry: [String]?

    var displayTitle: String {
        let candidate = (title?.isEmpty == false ? title : name) ?? "Untitled"
        return candidate
    }

    var displayDate: String {
        releaseDate ?? firstAirDate ?? ""
    }

    var releaseYear: String? {
        guard displayDate.count >= 4 else { return nil }
        return String(displayDate.prefix(4))
    }

    var isTVSeries: Bool {
        if let mediaType {
            return mediaType == "tv"
        }
        return title == nil && name != nil
    }

    var uniqueCreditKey: String {
        "\(isTVSeries ? "tv" : "movie")-\(id)"
    }

    func toTMDBMovie() -> TMDBMovie {
        TMDBMovie(
            id: id,
            title: displayTitle,
            overview: overview,
            posterPath: posterPath,
            backdropPath: backdropPath,
            releaseDate: releaseDate ?? firstAirDate,
            voteAverage: voteAverage,
            genreIds: genreIds,
            adult: nil,
            popularity: popularity
        )
    }

    func toTMDBSeries() -> TMDBSeries {
        TMDBSeries(
            id: id,
            name: displayTitle,
            overview: overview,
            posterPath: posterPath,
            backdropPath: backdropPath,
            firstAirDate: firstAirDate ?? releaseDate,
            voteAverage: voteAverage,
            genreIds: genreIds,
            popularity: popularity,
            originCountry: originCountry
        )
    }
}

enum TMDBPersonCreditMapper {
    private static let excludedGenreIds: Set<Int> = [10767, 10763] // Talk Show, News

    static func sortedUniqueWorks(
        from response: TMDBPersonCombinedCreditsResponse?,
        limit: Int = 36
    ) -> [TMDBPersonCredit] {
        guard let response else { return [] }
        let combined = (response.cast ?? []) + (response.crew ?? [])
        return sortedUniqueWorks(from: combined, limit: limit)
    }

    static func sortedUniqueWorks(
        from credits: [TMDBPersonCredit],
        limit: Int = 36
    ) -> [TMDBPersonCredit] {
        var bestByKey: [String: TMDBPersonCredit] = [:]

        for credit in credits {
            guard credit.id > 0 else { continue }
            if let mediaType = credit.mediaType,
               mediaType != "movie" && mediaType != "tv" {
                continue
            }
            if let genreIds = credit.genreIds,
               genreIds.contains(where: { excludedGenreIds.contains($0) }) {
                continue
            }
            let hasArtwork = (credit.posterPath != nil || credit.backdropPath != nil)
            guard hasArtwork else { continue }

            let key = credit.uniqueCreditKey
            if let existing = bestByKey[key] {
                let existingPop = existing.popularity ?? 0
                let nextPop = credit.popularity ?? 0
                if nextPop > existingPop {
                    bestByKey[key] = credit
                }
            } else {
                bestByKey[key] = credit
            }
        }

        let sorted = bestByKey.values.sorted { lhs, rhs in
            let lhsPop = lhs.popularity ?? 0
            let rhsPop = rhs.popularity ?? 0
            if abs(lhsPop - rhsPop) > 0.5 {
                return lhsPop > rhsPop
            }
            return (lhs.voteCount ?? 0) > (rhs.voteCount ?? 0)
        }
        return Array(sorted.prefix(max(1, limit)))
    }
}

// MARK: - Genre ID Dictionaries

struct TMDBGenres {
    static let movie: [Int: String] = [
        28: "Action",
        12: "Adventure",
        16: "Animation",
        35: "Comedy",
        80: "Crime",
        99: "Documentary",
        18: "Drama",
        10751: "Family",
        14: "Fantasy",
        36: "History",
        27: "Horror",
        10402: "Music",
        9648: "Mystery",
        10749: "Romance",
        878: "Sci-Fi",
        10770: "TV Movie",
        53: "Thriller",
        10752: "War",
        37: "Western"
    ]

    static let tv: [Int: String] = [
        10759: "Action & Adventure",
        16: "Animation",
        35: "Comedy",
        80: "Crime",
        99: "Documentary",
        18: "Drama",
        10751: "Family",
        10762: "Kids",
        9648: "Mystery",
        10763: "News",
        10764: "Reality",
        10765: "Sci-Fi & Fantasy",
        10766: "Soap",
        10767: "Talk",
        10768: "War & Politics",
        37: "Western"
    ]

    /// Resolve genre IDs to names for a movie.
    static func movieGenreNames(for ids: [Int]?) -> [String] {
        guard let ids else { return [] }
        return ids.compactMap { movie[$0] }
    }

    /// Resolve genre IDs to names for a TV series.
    static func tvGenreNames(for ids: [Int]?) -> [String] {
        guard let ids else { return [] }
        return ids.compactMap { tv[$0] }
    }
}
