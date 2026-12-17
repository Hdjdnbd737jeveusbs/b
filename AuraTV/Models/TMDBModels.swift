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

struct TMDBCompany: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let logoPath: String?
    let originCountry: String?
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

struct TMDBImageAsset: Codable, Hashable, Sendable {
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
    var uniqueKey: String { "\(mediaType ?? (isMovie ? "movie" : "tv"))_\(id)" }

    init(
        id: Int,
        mediaType: String?,
        title: String?,
        name: String?,
        overview: String?,
        posterPath: String?,
        backdropPath: String?,
        releaseDate: String?,
        firstAirDate: String?,
        voteAverage: Double?,
        genreIds: [Int]?
    ) {
        self.id = id
        self.mediaType = mediaType
        self.title = title
        self.name = name
        self.overview = overview
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.releaseDate = releaseDate
        self.firstAirDate = firstAirDate
        self.voteAverage = voteAverage
        self.genreIds = genreIds
    }

    init(movie: TMDBMovie) {
        self.init(
            id: movie.id,
            mediaType: "movie",
            title: movie.title,
            name: nil,
            overview: movie.overview,
            posterPath: movie.posterPath,
            backdropPath: movie.backdropPath,
            releaseDate: movie.releaseDate,
            firstAirDate: nil,
            voteAverage: movie.voteAverage,
            genreIds: movie.genreIds
        )
    }

    init(series: TMDBSeries) {
        self.init(
            id: series.id,
            mediaType: "tv",
            title: nil,
            name: series.name,
            overview: series.overview,
            posterPath: series.posterPath,
            backdropPath: series.backdropPath,
            releaseDate: nil,
            firstAirDate: series.firstAirDate,
            voteAverage: series.voteAverage,
            genreIds: series.genreIds
        )
    }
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

struct TMDBPersonImagesResponse: Codable, Sendable {
    let profiles: [TMDBImageAsset]?
}

struct TMDBPersonTaggedImagesResponse: Codable, Sendable {
    let results: [TMDBImageAsset]?
}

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
    let images: TMDBPersonImagesResponse?
    let taggedImages: TMDBPersonTaggedImagesResponse?

    init(
        id: Int,
        name: String,
        biography: String? = nil,
        birthday: String? = nil,
        deathday: String? = nil,
        placeOfBirth: String? = nil,
        profilePath: String? = nil,
        knownForDepartment: String? = nil,
        combinedCredits: TMDBPersonCombinedCreditsResponse? = nil,
        images: TMDBPersonImagesResponse? = nil,
        taggedImages: TMDBPersonTaggedImagesResponse? = nil
    ) {
        self.id = id
        self.name = name
        self.biography = biography
        self.birthday = birthday
        self.deathday = deathday
        self.placeOfBirth = placeOfBirth
        self.profilePath = profilePath
        self.knownForDepartment = knownForDepartment
        self.combinedCredits = combinedCredits
        self.images = images
        self.taggedImages = taggedImages
    }
}

enum TMDBPersonPresentationHelper {
    enum PersonHeroArtwork: Equatable, Sendable {
        case landscape(String)
        case portrait(String)
        case fallback
    }

    static func resolveHeroArtwork(
        detail: TMDBPersonDetail?,
        initialProfilePath: String?,
        forceFallback: Bool = false
    ) -> PersonHeroArtwork {
        if forceFallback {
            return .fallback
        }

        if let tagged = detail?.taggedImages?.results,
           let wide = tagged.first(where: { ($0.aspectRatio ?? 0) >= 1.25 && !$0.filePath.isEmpty }) {
            return .landscape(wide.filePath)
        }

        if let profiles = detail?.images?.profiles,
           let wide = profiles.first(where: { ($0.aspectRatio ?? 0) >= 1.25 && !$0.filePath.isEmpty }) {
            return .landscape(wide.filePath)
        }

        if let portraitPath = detail?.profilePath ?? initialProfilePath,
           !portraitPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .portrait(portraitPath)
        }

        return .fallback
    }

    static func compactMetadataLine(
        detail: TMDBPersonDetail?,
        initialKnownFor: String?,
        referenceDate: Date = Date()
    ) -> String? {
        var parts: [String] = []

        if let rawDept = detail?.knownForDepartment ?? initialKnownFor {
            let trimmed = rawDept.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let role: String = {
                    switch trimmed.lowercased() {
                    case "acting": return "Actor"
                    case "directing": return "Director"
                    case "writing": return "Writer"
                    default: return trimmed
                    }
                }()
                parts.append(role)
            }
        }

        if let place = detail?.placeOfBirth?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
            let country = place
                .split(separator: ",")
                .last?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let country, !country.isEmpty {
                parts.append(country)
            } else {
                parts.append(place)
            }
        }

        if let birthday = detail?.birthday, birthday.count >= 4, let birthYear = Int(birthday.prefix(4)) {
            if let deathday = detail?.deathday, deathday.count >= 4, let deathYear = Int(deathday.prefix(4)) {
                parts.append("\(birthYear)–\(deathYear)")
            } else if let age = computedAge(from: birthday, referenceDate: referenceDate) {
                parts.append("\(birthYear) (\(age))")
            } else {
                parts.append("\(birthYear)")
            }
        }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func splitFilmographySections(
        from works: [TMDBPersonCredit]
    ) -> (knownFor: [TMDBPersonCredit], movies: [TMDBPersonCredit], series: [TMDBPersonCredit]) {
        let knownFor = Array(works.prefix(4))
        let movies = works.filter { !$0.isTVSeries }
        let series = works.filter { $0.isTVSeries }
        return (knownFor, movies, series)
    }

    private static func computedAge(from birthdayString: String, referenceDate: Date) -> Int? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let birthDate = formatter.date(from: String(birthdayString.prefix(10))) else {
            return nil
        }
        let years = Calendar(identifier: .gregorian).dateComponents([.year], from: birthDate, to: referenceDate).year
        return years.flatMap { $0 > 0 ? $0 : nil }
    }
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
    private static let unscriptedGenreIds: Set<Int> = [99, 10764] // Documentary, Reality

    static func sortedUniqueWorks(
        from response: TMDBPersonCombinedCreditsResponse?,
        limit: Int = 36,
        includeAllRoutableWorks: Bool = false
    ) -> [TMDBPersonCredit] {
        guard let response else { return [] }
        let combined = (response.cast ?? []) + (response.crew ?? [])
        return sortedUniqueWorks(from: combined, limit: limit, includeAllRoutableWorks: includeAllRoutableWorks)
    }

    private static func isSelfOrUnscriptedCredit(_ credit: TMDBPersonCredit) -> Bool {
        if let genreIds = credit.genreIds,
           genreIds.contains(where: { unscriptedGenreIds.contains($0) }) {
            return true
        }
        if let rawCharacter = credit.character?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !rawCharacter.isEmpty {
            if rawCharacter == "self"
                || rawCharacter.hasPrefix("self ")
                || rawCharacter.hasPrefix("self-")
                || rawCharacter.contains("himself")
                || rawCharacter.contains("herself")
                || rawCharacter.contains("(archive footage)") {
                return true
            }
        }
        return false
    }

    private static func relevanceScore(for credit: TMDBPersonCredit) -> Double {
        let pop = credit.popularity ?? 0
        let votes = Double(max(credit.voteCount ?? 0, 0))
        let voteBoost = log10(votes + 1.0) * 18.0
        let unscriptedPenalty = isSelfOrUnscriptedCredit(credit) ? -120.0 : 0.0
        return pop + voteBoost + unscriptedPenalty
    }

    static func sortedUniqueWorks(
        from credits: [TMDBPersonCredit],
        limit: Int = 36,
        includeAllRoutableWorks: Bool = false
    ) -> [TMDBPersonCredit] {
        var bestByKey: [String: TMDBPersonCredit] = [:]

        for credit in credits {
            guard credit.id > 0 else { continue }
            if let mediaType = credit.mediaType,
               mediaType != "movie" && mediaType != "tv" {
                continue
            }
            if !includeAllRoutableWorks {
                if let genreIds = credit.genreIds,
                   genreIds.contains(where: { excludedGenreIds.contains($0) }) {
                    continue
                }
                guard credit.posterPath != nil || credit.backdropPath != nil else { continue }
            }

            let key = credit.uniqueCreditKey
            if let existing = bestByKey[key] {
                if relevanceScore(for: credit) > relevanceScore(for: existing) {
                    bestByKey[key] = credit
                }
            } else {
                bestByKey[key] = credit
            }
        }

        let sorted = bestByKey.values.sorted { lhs, rhs in
            let lhsScore = relevanceScore(for: lhs)
            let rhsScore = relevanceScore(for: rhs)
            if abs(lhsScore - rhsScore) > 0.25 {
                return lhsScore > rhsScore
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
