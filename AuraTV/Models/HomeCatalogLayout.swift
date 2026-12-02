import Foundation
import Observation

// MARK: - Home Catalog Layout Configuration

enum HomeCatalogRowKind: String, Codable, Hashable, Sendable {
    case builtIn
    case addon
}

struct HomeCatalogRowDescriptor: Hashable, Sendable {
    let id: String
    let kind: HomeCatalogRowKind
    let defaultTitle: String
    let addonName: String?
    let mediaType: String?
}

struct HomeCatalogRowConfig: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let kind: HomeCatalogRowKind
    var defaultTitle: String
    var customTitle: String?
    var isVisible: Bool
    var addonName: String?
    var mediaType: String?

    static let storageKey = "auratv.homeCatalogLayout.v1"
    static let tvShowsID = "builtin.tvShows"
    static let moviesID = "builtin.movies"

    static let builtInDescriptors: [HomeCatalogRowDescriptor] = [
        HomeCatalogRowDescriptor(
            id: tvShowsID,
            kind: .builtIn,
            defaultTitle: "TV Shows",
            addonName: "TMDB",
            mediaType: "series"
        ),
        HomeCatalogRowDescriptor(
            id: moviesID,
            kind: .builtIn,
            defaultTitle: "Movies",
            addonName: "TMDB",
            mediaType: "movie"
        )
    ]

    init(
        id: String,
        kind: HomeCatalogRowKind,
        defaultTitle: String,
        customTitle: String? = nil,
        isVisible: Bool = true,
        addonName: String? = nil,
        mediaType: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.defaultTitle = defaultTitle
        self.customTitle = customTitle
        self.isVisible = isVisible
        self.addonName = addonName
        self.mediaType = mediaType
    }

    var effectiveTitle: String {
        if let custom = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return defaultTitle
    }

    var hasCustomTitle: Bool {
        guard let custom = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !custom.isEmpty && custom != defaultTitle
    }

    var sourceSubtitle: String {
        if kind == .builtIn {
            return "Built-in · Default: \(defaultTitle)"
        }
        let typeLabel: String = {
            switch mediaType?.lowercased() {
            case "series", "tv": return "Series"
            case "movie": return "Movie"
            case let raw? where !raw.isEmpty: return raw.capitalized
            default: return "Catalog"
            }
        }()
        if let addonName, !addonName.isEmpty {
            return "\(addonName) · \(typeLabel)"
        }
        return "JSON Addon · \(typeLabel)"
    }

    mutating func applyRename(_ rawTitle: String?) {
        let trimmed = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed == defaultTitle {
            customTitle = nil
        } else {
            customTitle = trimmed
        }
    }

    mutating func resetName() {
        customTitle = nil
    }

    /// Stable identifier combining addon identity (addonId or normalized URL), catalog media type, and catalog ID.
    static func addonCatalogID(
        addonId: String?,
        addonURL: String,
        mediaType: String,
        catalogId: String
    ) -> String {
        let trimmedAddonId = addonId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let addonKey = (trimmedAddonId.isEmpty ? addonURL.trimmingCharacters(in: .whitespacesAndNewlines) : trimmedAddonId).lowercased()
        let normalizedType = mediaType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedCatalog = catalogId.trimmingCharacters(in: .whitespacesAndNewlines)
        return "addon::\(addonKey)::\(normalizedType)::\(normalizedCatalog)"
    }

    // MARK: - Pure Reconciliation & Mutation Helpers

    static func reconcile(
        saved: [HomeCatalogRowConfig],
        available: [HomeCatalogRowDescriptor]
    ) -> [HomeCatalogRowConfig] {
        var availableById: [String: HomeCatalogRowDescriptor] = [:]
        availableById.reserveCapacity(available.count)
        for desc in available {
            availableById[desc.id] = desc
        }

        var result: [HomeCatalogRowConfig] = []
        var seenIds = Set<String>()

        for entry in saved {
            guard let desc = availableById[entry.id], seenIds.insert(entry.id).inserted else {
                continue
            }
            var updated = entry
            updated.defaultTitle = desc.defaultTitle
            updated.addonName = desc.addonName
            updated.mediaType = desc.mediaType
            if let custom = updated.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
               custom.isEmpty || custom == desc.defaultTitle {
                updated.customTitle = nil
            }
            result.append(updated)
        }

        for desc in available where seenIds.insert(desc.id).inserted {
            result.append(
                HomeCatalogRowConfig(
                    id: desc.id,
                    kind: desc.kind,
                    defaultTitle: desc.defaultTitle,
                    customTitle: nil,
                    isVisible: true,
                    addonName: desc.addonName,
                    mediaType: desc.mediaType
                )
            )
        }

        return result
    }

    static func moveUp(id: String, in rows: [HomeCatalogRowConfig]) -> [HomeCatalogRowConfig] {
        guard let idx = rows.firstIndex(where: { $0.id == id }), idx > 0 else { return rows }
        var copy = rows
        copy.swapAt(idx, idx - 1)
        return copy
    }

    static func moveDown(id: String, in rows: [HomeCatalogRowConfig]) -> [HomeCatalogRowConfig] {
        guard let idx = rows.firstIndex(where: { $0.id == id }), idx + 1 < rows.count else { return rows }
        var copy = rows
        copy.swapAt(idx, idx + 1)
        return copy
    }

    static func rename(id: String, to rawTitle: String?, in rows: [HomeCatalogRowConfig]) -> [HomeCatalogRowConfig] {
        guard let idx = rows.firstIndex(where: { $0.id == id }) else { return rows }
        var copy = rows
        copy[idx].applyRename(rawTitle)
        return copy
    }

    static func setVisible(id: String, isVisible: Bool, in rows: [HomeCatalogRowConfig]) -> [HomeCatalogRowConfig] {
        guard let idx = rows.firstIndex(where: { $0.id == id }) else { return rows }
        var copy = rows
        copy[idx].isVisible = isVisible
        return copy
    }

    static func isBuiltInRowVisible(_ id: String, in rows: [HomeCatalogRowConfig]) -> Bool {
        rows.first(where: { $0.id == id })?.isVisible ?? true
    }

    /// Applies explicit built-in visibility flags and row ID order while preserving relative order
    /// of any rows not yet listed in `orderedIds`.
    static func applyingPreferences(
        showTVShows: Bool,
        showMovies: Bool,
        orderedIds: [String],
        to rows: [HomeCatalogRowConfig]
    ) -> [HomeCatalogRowConfig] {
        var reordered: [HomeCatalogRowConfig]
        if orderedIds.isEmpty {
            reordered = rows
        } else {
            var byId = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            reordered = []
            reordered.reserveCapacity(rows.count)
            for id in orderedIds {
                if let match = byId.removeValue(forKey: id) {
                    reordered.append(match)
                }
            }
            for row in rows where byId[row.id] != nil {
                reordered.append(row)
            }
        }
        reordered = setVisible(id: tvShowsID, isVisible: showTVShows, in: reordered)
        reordered = setVisible(id: moviesID, isVisible: showMovies, in: reordered)
        return reordered
    }

    /// Orders and optionally filters loaded addon catalogs using the resolved Home layout rows.
    static func orderedAddonCatalogs(
        _ catalogs: [LoadedAddonCatalog],
        using rows: [HomeCatalogRowConfig],
        includeHidden: Bool = false
    ) -> [LoadedAddonCatalog] {
        guard !catalogs.isEmpty else { return [] }
        let rowIndexByID = Dictionary(
            rows.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let visibilityByID = Dictionary(
            rows.map { ($0.id, $0.isVisible) },
            uniquingKeysWith: { first, _ in first }
        )
        let filtered = includeHidden
            ? catalogs
            : catalogs.filter { visibilityByID[$0.homeConfigID] ?? true }

        return filtered.enumerated().sorted { lhs, rhs in
            let leftRank = rowIndexByID[lhs.element.homeConfigID] ?? (rows.count + lhs.offset)
            let rightRank = rowIndexByID[rhs.element.homeConfigID] ?? (rows.count + rhs.offset)
            if leftRank != rightRank {
                return leftRank < rightRank
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    static func defaultRows(from available: [HomeCatalogRowDescriptor]) -> [HomeCatalogRowConfig] {
        reconcile(saved: [], available: available)
    }

    static func load(from defaults: UserDefaults = .standard) -> [HomeCatalogRowConfig] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HomeCatalogRowConfig].self, from: data) else {
            return []
        }
        return decoded
    }

    static func save(_ rows: [HomeCatalogRowConfig], to defaults: UserDefaults = .standard) {
        if rows.isEmpty {
            defaults.removeObject(forKey: storageKey)
            return
        }
        if let data = try? JSONEncoder().encode(rows) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

// MARK: - Observable Store (Immediate Reflect on Home & Settings)

@Observable
@MainActor
final class HomeCatalogLayoutStore {
    static let shared = HomeCatalogLayoutStore()

    private(set) var rows: [HomeCatalogRowConfig] = []
    private(set) var revision: Int = 0

    private init() {
        reloadFromDefaults()
    }

    func reloadFromDefaults(defaults: UserDefaults = .standard) {
        let saved = HomeCatalogRowConfig.load(from: defaults)
        let available = Self.currentAvailableDescriptors(loadedCatalogs: [])
        self.rows = HomeCatalogRowConfig.reconcile(saved: saved, available: available)
        self.revision &+= 1
    }

    func currentAvailableDescriptors(loadedCatalogs: [LoadedAddonCatalog] = []) -> [HomeCatalogRowDescriptor] {
        Self.currentAvailableDescriptors(loadedCatalogs: loadedCatalogs)
    }

    private static func currentAvailableDescriptors(loadedCatalogs: [LoadedAddonCatalog]) -> [HomeCatalogRowDescriptor] {
        var descriptors = HomeCatalogRowConfig.builtInDescriptors
        var seenIds = Set(descriptors.map(\.id))

        let serviceDescriptors = AIOStreamsService.shared.expectedHomeCatalogDescriptors()
        for desc in serviceDescriptors where seenIds.insert(desc.id).inserted {
            descriptors.append(desc)
        }

        if loadedCatalogs.isEmpty,
           let cachedCatalogs = AuraHomeSnapshotStore.load()?.addonCatalogs,
           !cachedCatalogs.isEmpty {
            let enabledURLs = Set(
                AIOStreamsService.shared.enabledCatalogAddons.map {
                    $0.url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                }
            )
            for catalog in cachedCatalogs {
                let normURL = catalog.addonURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard enabledURLs.contains(normURL) else { continue }
                let desc = HomeCatalogRowDescriptor(
                    id: catalog.homeConfigID,
                    kind: .addon,
                    defaultTitle: catalog.catalogName,
                    addonName: catalog.addonName,
                    mediaType: catalog.mediaType
                )
                if seenIds.insert(desc.id).inserted {
                    descriptors.append(desc)
                }
            }
        }

        for catalog in loadedCatalogs {
            let desc = HomeCatalogRowDescriptor(
                id: catalog.homeConfigID,
                kind: .addon,
                defaultTitle: catalog.catalogName,
                addonName: catalog.addonName,
                mediaType: catalog.mediaType
            )
            if seenIds.insert(desc.id).inserted {
                descriptors.append(desc)
            }
        }

        return descriptors
    }

    @discardableResult
    func sync(with loadedCatalogs: [LoadedAddonCatalog] = [], defaults: UserDefaults = .standard) -> [HomeCatalogRowConfig] {
        let available = Self.currentAvailableDescriptors(loadedCatalogs: loadedCatalogs)
        let merged = mergeKeepingDormantCustomizations(saved: HomeCatalogRowConfig.load(from: defaults), available: available)
        let reconciled = HomeCatalogRowConfig.reconcile(saved: merged, available: available)
        if reconciled != rows {
            rows = reconciled
            revision &+= 1
        }
        return reconciled
    }

    func resolvedRows(loadedCatalogs: [LoadedAddonCatalog]) -> [HomeCatalogRowConfig] {
        let available = Self.currentAvailableDescriptors(loadedCatalogs: loadedCatalogs)
        return HomeCatalogRowConfig.reconcile(saved: rows, available: available)
    }

    func moveUp(id: String) {
        let updated = HomeCatalogRowConfig.moveUp(id: id, in: resolvedRows(loadedCatalogs: []))
        commitActiveRows(updated)
    }

    func moveDown(id: String) {
        let updated = HomeCatalogRowConfig.moveDown(id: id, in: resolvedRows(loadedCatalogs: []))
        commitActiveRows(updated)
    }

    func rename(id: String, to newTitle: String?) {
        let updated = HomeCatalogRowConfig.rename(id: id, to: newTitle, in: resolvedRows(loadedCatalogs: []))
        commitActiveRows(updated)
    }

    func resetName(id: String) {
        rename(id: id, to: nil)
    }

    var showTVShowsRow: Bool {
        HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.tvShowsID, in: rows)
    }

    var showMoviesRow: Bool {
        HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.moviesID, in: rows)
    }

    var orderedRowIDs: [String] {
        rows.map(\.id)
    }

    func setVisible(id: String, isVisible: Bool) {
        let current = resolvedRows(loadedCatalogs: [])
        guard let existing = current.first(where: { $0.id == id }), existing.isVisible != isVisible else {
            return
        }
        let updated = HomeCatalogRowConfig.setVisible(id: id, isVisible: isVisible, in: current)
        commitActiveRows(updated)
    }

    func applyPreferences(showTVShows: Bool, showMovies: Bool, orderedIds: [String], loadedCatalogs: [LoadedAddonCatalog] = []) {
        let available = Self.currentAvailableDescriptors(loadedCatalogs: loadedCatalogs)
        let saved = HomeCatalogRowConfig.load(from: .standard)
        let merged = mergeKeepingDormantCustomizations(saved: saved, available: available)
        let allCurrent = merged.isEmpty ? HomeCatalogRowConfig.defaultRows(from: available) : merged
        let updatedAll = HomeCatalogRowConfig.applyingPreferences(
            showTVShows: showTVShows,
            showMovies: showMovies,
            orderedIds: orderedIds,
            to: allCurrent
        )
        let availableIds = Set(available.map(\.id))
        let updatedActive = updatedAll.filter { availableIds.contains($0.id) }
        guard updatedAll != saved || updatedActive != rows else { return }
        HomeCatalogRowConfig.save(updatedAll, to: .standard)
        rows = updatedActive
        revision &+= 1
    }

    func toggleVisibility(id: String) {
        let current = resolvedRows(loadedCatalogs: [])
        guard let target = current.first(where: { $0.id == id }) else { return }
        let updated = HomeCatalogRowConfig.setVisible(id: id, isVisible: !target.isVisible, in: current)
        commitActiveRows(updated)
    }

    func resetToDefault() {
        let available = Self.currentAvailableDescriptors(loadedCatalogs: [])
        let defaults = HomeCatalogRowConfig.defaultRows(from: available)
        rows = defaults
        HomeCatalogRowConfig.save([], to: .standard)
        revision &+= 1
    }

    func applyRestoredLayout(_ restored: [HomeCatalogRowConfig], defaults: UserDefaults = .standard) {
        HomeCatalogRowConfig.save(restored, to: defaults)
        reloadFromDefaults(defaults: defaults)
    }

    /// Preserves saved customizations for addon catalogs that may not be currently enabled while ordering active rows cleanly.
    private func mergeKeepingDormantCustomizations(
        saved: [HomeCatalogRowConfig],
        available: [HomeCatalogRowDescriptor]
    ) -> [HomeCatalogRowConfig] {
        guard !saved.isEmpty else { return [] }
        let availableIds = Set(available.map(\.id))
        var active = HomeCatalogRowConfig.reconcile(saved: saved, available: available)
        for row in saved where !availableIds.contains(row.id) && row.kind == .addon {
            active.append(row)
        }
        return active
    }

    private func commitActiveRows(_ updatedActive: [HomeCatalogRowConfig]) {
        let previousSaved = HomeCatalogRowConfig.load(from: .standard)
        let activeIds = Set(updatedActive.map(\.id))
        let dormantAddons = previousSaved.filter { !activeIds.contains($0.id) && $0.kind == .addon }
        HomeCatalogRowConfig.save(updatedActive + dormantAddons, to: .standard)
        rows = updatedActive
        revision &+= 1
    }
}
