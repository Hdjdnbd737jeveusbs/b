import CryptoKit
import Foundation
import Network
import Security
import SwiftData
import Observation
import Darwin
import os

// MARK: - Hardened Local Configuration HTTP Types

enum LocalConfigSensitiveAction: String, Sendable, Equatable {
    case backupExport
    case backupRestore
    case fontUpload

    var displayTitle: String {
        switch self {
        case .backupExport: return "Download Credential-Free Backup"
        case .backupRestore: return "Restore Credential-Free Backup"
        case .fontUpload: return "Install Custom Subtitle Font"
        }
    }
}

struct LocalConfigPendingApproval: Identifiable, Equatable, Sendable {
    let id: UUID
    let action: LocalConfigSensitiveAction
    let detail: String
    let requestedAt: Date
    let sessionID: UUID
    let bodyDigest: Data
}

struct LocalConfigHTTPRequest: Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }
}

struct LocalConfigHTTPResponse: Sendable {
    let status: Int
    let contentType: String
    let body: Data
    let headers: [String: String]
}

enum LocalConfigHTTPParseResult: Sendable {
    case incomplete
    case complete(LocalConfigHTTPRequest)
    case headerTooLarge
    case payloadTooLarge
    case malformed(String)
}

// MARK: - Local Authenticated LAN Companion Server (Non-Credential Operations Only)

@Observable
@MainActor
final class LocalConfigServer {
    // Security policy constants
    nonisolated static let sessionLifetimeSeconds: TimeInterval = 300
    nonisolated static let approvalLifetimeSeconds: TimeInterval = 60
    nonisolated static let maxFailedPairAttempts: Int = 5
    nonisolated static let maxConcurrentConnections: Int = 8
    nonisolated static let connectionTimeoutSeconds: TimeInterval = 10
    nonisolated static let maxHeaderBytes: Int = 8 * 1024
    nonisolated static let maxControlBodyBytes: Int = 16 * 1024
    nonisolated static let maxBackupBodyBytes: Int = AuraBackupService.maxBackupBytes
    nonisolated static let maxFontBodyBytes: Int = ImportedSubtitleFonts.maximumBytes
    nonisolated static let maxTotalBodyBytes: Int = max(AuraBackupService.maxBackupBytes, ImportedSubtitleFonts.maximumBytes)
    private nonisolated static let maxActiveNonces: Int = 16

    // Observable TV UI state
    var isRunning: Bool = false
    var setupURLString: String? = nil
    var pairingCodeDisplay: String? = nil
    var sessionExpiresAt: Date? = nil
    var isPaired: Bool = false
    var isLockedOut: Bool = false
    var failedPairAttempts: Int = 0
    var pendingApproval: LocalConfigPendingApproval? = nil
    var activeApprovalSummary: String? = nil
    var statusMessage: String = "Starting local pairing server..."
    var errorMessage: String? = nil
    var savedSubmissionsCount: Int = 0
    var lastSavedSummary: String? = nil

    // Internal session & network state
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "LocalConfigServer")
    private let networkQueue = DispatchQueue(label: "com.auratv.localconfigserver", qos: .userInitiated)
    private var listener: NWListener?
    private var activeConnections: [UUID: HTTPClientConnection] = [:]
    private weak var modelContext: ModelContext?
    private var backupDefaults: UserDefaults = .standard
    @ObservationIgnored private var onConfigSaved: (() -> Void)?
    @ObservationIgnored private var nowProvider: () -> Date = { Date() }

    private var boundHost: String = "127.0.0.1"
    private var boundPort: UInt16 = 0
    private var rawPairingCode: String = ""
    private var sessionID = UUID()
    private var activeSessionToken: String? = nil {
        didSet {
            sessionID = UUID()
            pendingApproval = nil
            grantedApproval = nil
            activeApprovalSummary = nil
        }
    }
    private var activeNonces: Set<String> = []
    private struct Grant {
        let request: LocalConfigPendingApproval
        let expiresAt: Date
    }
    private var grantedApproval: Grant?

    var activeConnectionCount: Int { activeConnections.count }

    // MARK: - Lifecycle

    func start(
        context: ModelContext,
        defaults: UserDefaults = .standard,
        onConfigSaved: @escaping () -> Void
    ) {
        stop()
        self.modelContext = context
        self.backupDefaults = defaults
        self.onConfigSaved = onConfigSaved
        self.nowProvider = { Date() }
        self.errorMessage = nil
        self.statusMessage = "Starting local pairing server..."
        rotatePairingSessionLocked()

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params)
            self.listener = listener

            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    self?.handleListenerState(state)
                }
            }

            listener.newConnectionHandler = { [weak self] nwConnection in
                Task { @MainActor in
                    self?.acceptConnection(nwConnection)
                }
            }

            listener.start(queue: networkQueue)
        } catch {
            self.isRunning = false
            self.rawPairingCode = ""
            self.pairingCodeDisplay = nil
            self.sessionExpiresAt = nil
            self.errorMessage = "Could not start local server: \(error.localizedDescription)"
            self.statusMessage = "Server unavailable"
        }
    }

    /// Deterministic in-process session startup for unit tests (no live socket binding).
    func startForTesting(
        context: ModelContext,
        defaults: UserDefaults = .standard,
        host: String = "127.0.0.1",
        port: UInt16 = 8089,
        now: @escaping () -> Date = { Date() },
        onConfigSaved: @escaping () -> Void = {}
    ) -> String {
        stop()
        self.modelContext = context
        self.backupDefaults = defaults
        self.onConfigSaved = onConfigSaved
        self.nowProvider = now
        self.boundHost = host
        self.boundPort = port
        self.setupURLString = "http://\(host):\(port)"
        self.isRunning = true
        self.errorMessage = nil
        rotatePairingSessionLocked()
        self.statusMessage = "Ready for pairing on http://\(host):\(port)"
        return rawPairingCode
    }

    func rotatePairingCode() {
        guard isRunning else { return }
        rotatePairingSessionLocked()
        statusMessage = "New pairing code generated. Waiting for phone."
    }

    func approvePendingAction(id: UUID) {
        guard let pending = pendingApproval, pending.id == id else { return }
        let now = nowProvider()
        guard isRunning, !isLockedOut, !isSessionExpired(), activeSessionToken != nil,
              pending.sessionID == sessionID, now >= pending.requestedAt,
              now.timeIntervalSince(pending.requestedAt) < Self.approvalLifetimeSeconds else {
            pendingApproval = nil
            activeApprovalSummary = nil
            return
        }
        let expiry = now.addingTimeInterval(Self.approvalLifetimeSeconds)
        grantedApproval = Grant(request: pending, expiresAt: expiry)
        pendingApproval = nil
        activeApprovalSummary = "Approved once: \(pending.action.displayTitle) (valid 60s)"
        statusMessage = activeApprovalSummary ?? "Approved on Apple TV"
    }

    func denyPendingAction() {
        if let pending = pendingApproval {
            statusMessage = "Denied: \(pending.action.displayTitle)"
        }
        pendingApproval = nil
        grantedApproval = nil
        activeApprovalSummary = nil
    }

    func stop() {
        for conn in activeConnections.values {
            conn.cancel()
        }
        activeConnections.removeAll()

        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil

        invalidateSessionState()
        isRunning = false
        setupURLString = nil
        boundHost = "127.0.0.1"
        boundPort = 0
        statusMessage = "Server stopped"
    }

    private func invalidateSessionState() {
        rawPairingCode = ""
        pairingCodeDisplay = nil
        activeSessionToken = nil
        activeNonces.removeAll()
        sessionExpiresAt = nil
        isPaired = false
        isLockedOut = false
        failedPairAttempts = 0
        pendingApproval = nil
        grantedApproval = nil
        activeApprovalSummary = nil
    }

    private func rotatePairingSessionLocked() {
        let digits = Self.randomDigits(count: 8)
        rawPairingCode = digits
        let prefix = digits.prefix(4)
        let suffix = digits.dropFirst(4)
        pairingCodeDisplay = "\(prefix)-\(suffix)"
        activeSessionToken = nil
        activeNonces.removeAll()
        sessionExpiresAt = nowProvider().addingTimeInterval(Self.sessionLifetimeSeconds)
        isPaired = false
        isLockedOut = false
        failedPairAttempts = 0
        pendingApproval = nil
        grantedApproval = nil
        activeApprovalSummary = nil
    }

    private func isSessionExpired() -> Bool {
        guard let expiresAt = sessionExpiresAt else { return true }
        return nowProvider() >= expiresAt
    }

    // MARK: - Listener Lifecycle

    private func handleListenerState(_ state: NWListener.State) {
        switch state {
        case .ready:
            guard let port = listener?.port?.rawValue else { return }
            let ip = Self.localIPv4Address() ?? "127.0.0.1"
            boundHost = ip
            boundPort = port
            let url = "http://\(ip):\(port)"
            setupURLString = url
            isRunning = true
            errorMessage = nil
            statusMessage = "Waiting for pairing on \(url)"
        case .failed(let error):
            isRunning = false
            setupURLString = nil
            invalidateSessionState()
            errorMessage = error.localizedDescription
            statusMessage = "Server error"
        case .cancelled:
            isRunning = false
        default:
            break
        }
    }

    private func acceptConnection(_ nwConnection: NWConnection) {
        guard isRunning, !isSessionExpired() else {
            nwConnection.cancel()
            return
        }
        guard activeConnections.count < Self.maxConcurrentConnections else {
            Self.logger.warning("Rejected excess local config connection (limit: \(Self.maxConcurrentConnections))")
            nwConnection.cancel()
            return
        }

        let id = UUID()
        let client = HTTPClientConnection(
            connection: nwConnection,
            queue: networkQueue,
            timeoutSeconds: Self.connectionTimeoutSeconds,
            maxHeaderBytes: Self.maxHeaderBytes,
            maxBodyBytes: Self.maxTotalBodyBytes,
            onRequest: { [weak self] request in
                guard let self else {
                    return Self.plainTextResponse(status: 503, text: "Server stopped")
                }
                return await self.handleHTTPRequest(request)
            },
            onClose: { [weak self] in
                Task { @MainActor in
                    self?.activeConnections.removeValue(forKey: id)
                }
            }
        )
        activeConnections[id] = client
        client.start()
    }

    // MARK: - HTTP Request Handling & Security Enforcement

    func handleHTTPRequest(_ request: LocalConfigHTTPRequest) async -> LocalConfigHTTPResponse {
        guard isRunning else {
            return Self.jsonResponse(status: 503, ok: false, key: "error", value: "Pairing server is not running.")
        }

        if isSessionExpired() {
            invalidateSessionState()
            statusMessage = "Pairing session expired. Generate a new pairing code on Apple TV."
            return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Pairing session expired. Start a new session on Apple TV.")
        }

        guard isValidHostHeader(request.header("host")) else {
            return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Invalid Host header.")
        }

        let cleanPath = Self.normalizedRoutePath(request.path)
        let method = request.method.uppercased()

        guard method == "GET" || method == "POST" else {
            return Self.jsonResponse(
                status: 405,
                ok: false,
                key: "error",
                value: "Method not allowed.",
                extraHeaders: ["Allow": "GET, POST"]
            )
        }

        if method == "POST" {
            guard isValidSameOriginPost(request) else {
                return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Cross-origin request rejected.")
            }
        }

        switch cleanPath {
        case "/":
            guard method == "GET" else {
                return Self.methodNotAllowed(allow: "GET")
            }
            if isAuthenticatedRequest(request) {
                let csrfNonce = issueNonce()
                let cspNonce = Self.randomHex(byteCount: 16)
                let html = Self.pairedWorkspaceHTML(
                    csrfNonce: csrfNonce,
                    cspNonce: cspNonce,
                    approvalStatus: activeApprovalSummary ?? (pendingApproval != nil ? "Waiting for approval on Apple TV..." : nil)
                )
                return Self.htmlResponse(status: 200, html: html, cspNonce: cspNonce)
            } else {
                let cspNonce = Self.randomHex(byteCount: 16)
                let html = Self.pairingScreenHTML(isLockedOut: isLockedOut, cspNonce: cspNonce)
                return Self.htmlResponse(status: 200, html: html, cspNonce: cspNonce)
            }

        case "/pair":
            guard method == "POST" else {
                return Self.methodNotAllowed(allow: "POST")
            }
            guard request.body.count <= Self.maxControlBodyBytes else {
                return Self.jsonResponse(status: 413, ok: false, key: "error", value: "Request body too large.")
            }
            return handlePairRequest(request)

        case "/logout":
            guard method == "POST" else {
                return Self.methodNotAllowed(allow: "POST")
            }
            guard isAuthenticatedRequest(request) else {
                return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Authentication required.")
            }
            guard validateAndConsumeNonce(from: request) else {
                return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Invalid or replayed request token.")
            }
            activeSessionToken = nil
            activeNonces.removeAll()
            isPaired = false
            pendingApproval = nil
            grantedApproval = nil
            activeApprovalSummary = nil
            statusMessage = "Phone disconnected. Waiting for pairing."
            return Self.jsonResponse(
                status: 200,
                ok: true,
                key: "message",
                value: "Disconnected.",
                extraHeaders: ["Set-Cookie": "auratv_session=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict"]
            )

        case "/save":
            guard method == "POST" else {
                return Self.methodNotAllowed(allow: "POST")
            }
            guard isAuthenticatedRequest(request) else {
                return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Authentication required.")
            }
            return Self.jsonResponse(
                status: 403,
                ok: false,
                key: "error",
                value: "Transmitting API keys or secret URLs over plaintext HTTP is disabled. Enter credentials directly in AuraTV Settings using Apple TV's encrypted iPhone keyboard."
            )

        case "/backup.json":
            return Self.methodNotAllowed(allow: "POST")

        case "/backup/download":
            guard method == "POST" else {
                return Self.methodNotAllowed(allow: "POST")
            }
            guard request.body.count <= Self.maxControlBodyBytes else {
                return Self.jsonResponse(status: 413, ok: false, key: "error", value: "Request body too large.")
            }
            guard isAuthenticatedRequest(request) else {
                return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Authentication required.")
            }
            guard validateAndConsumeNonce(from: request) else {
                return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Invalid or replayed request token.")
            }
            let nextNonce = issueNonce()
            guard let _ = consumeExplicitTVApproval(for: .backupExport, body: request.body, detail: "Phone requested a credential-free backup download.") else {
                return Self.approvalRequiredResponse(nextNonce: nextNonce)
            }
            guard let context = modelContext else {
                return Self.jsonResponse(status: 503, ok: false, key: "error", value: "Storage unavailable.", extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce])
            }
            do {
                let jsonData = try AuraBackupService.exportJSONData(
                    context: context,
                    defaults: backupDefaults,
                    includeCredentials: false
                )
                lastSavedSummary = "Exported credential-free backup to phone"
                return LocalConfigHTTPResponse(
                    status: 200,
                    contentType: "application/json; charset=utf-8",
                    body: jsonData,
                    headers: Self.baseSecurityHeaders(extra: [
                        "Content-Disposition": "attachment; filename=\"auratv-backup-redacted.json\"",
                        "X-AuraTV-Next-Nonce": nextNonce
                    ])
                )
            } catch {
                return Self.jsonResponse(status: 500, ok: false, key: "error", value: "Backup export failed.", extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce])
            }

        case "/restore":
            guard method == "POST" else {
                return Self.methodNotAllowed(allow: "POST")
            }
            guard request.body.count <= Self.maxBackupBodyBytes else {
                return Self.jsonResponse(status: 413, ok: false, key: "error", value: "Backup exceeds maximum allowed size.")
            }
            guard isAuthenticatedRequest(request) else {
                return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Authentication required.")
            }
            guard validateAndConsumeNonce(from: request) else {
                return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Invalid or replayed request token.")
            }
            let nextNonce = issueNonce()
            guard let grant = consumeExplicitTVApproval(for: .backupRestore, body: request.body, detail: "Phone requested restoring preferences and library metadata (\(request.body.count) bytes).") else {
                return Self.approvalRequiredResponse(nextNonce: nextNonce)
            }
            guard let context = modelContext else {
                return Self.jsonResponse(status: 503, ok: false, key: "error", value: "Storage unavailable.", extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce])
            }
            do {
                let snapshot = try await AuraBackgroundWork.run(priority: .userInitiated) {
                    try AuraBackupService.decodeAndValidate(request.body)
                }
                if Self.snapshotContainsSensitiveCredentials(snapshot) {
                    return Self.jsonResponse(
                        status: 400,
                        ok: false,
                        key: "error",
                        value: "Backups containing API keys or addon credentials cannot be uploaded over plaintext HTTP.",
                        extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce]
                    )
                }
                guard isRunning, grant.request.sessionID == sessionID, isAuthenticatedRequest(request),
                      nowProvider() < grant.expiresAt, !Task.isCancelled else {
                    return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Restore authorization expired.")
                }
                let summary = try AuraBackupService.restoreSnapshot(
                    snapshot,
                    context: context,
                    defaults: backupDefaults,
                    syncRuntimeSingletons: backupDefaults === UserDefaults.standard
                )
                savedSubmissionsCount += 1
                lastSavedSummary = summary.conciseDescription
                statusMessage = summary.conciseDescription
                onConfigSaved?()
                return Self.jsonResponse(
                    status: 200,
                    ok: true,
                    key: "summary",
                    value: summary.conciseDescription,
                    extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce]
                )
            } catch {
                return Self.jsonResponse(
                    status: 400,
                    ok: false,
                    key: "error",
                    value: error.localizedDescription,
                    extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce]
                )
            }

        case "/fonts/upload":
            guard method == "POST" else {
                return Self.methodNotAllowed(allow: "POST")
            }
            guard request.body.count <= Self.maxFontBodyBytes else {
                return Self.jsonResponse(status: 413, ok: false, key: "error", value: "Font file exceeds 6 MB limit.")
            }
            guard isAuthenticatedRequest(request) else {
                return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Authentication required.")
            }
            guard validateAndConsumeNonce(from: request) else {
                return Self.jsonResponse(status: 403, ok: false, key: "error", value: "Invalid or replayed request token.")
            }
            let nextNonce = issueNonce()
            guard let _ = consumeExplicitTVApproval(for: .fontUpload, body: request.body, detail: "Phone requested installing a custom subtitle font (\(request.body.count) bytes).") else {
                return Self.approvalRequiredResponse(nextNonce: nextNonce)
            }
            do {
                let name = try ImportedSubtitleFonts.install(request.body)
                let message = "Font installed: \(name)"
                savedSubmissionsCount += 1
                lastSavedSummary = message
                statusMessage = message
                onConfigSaved?()
                return Self.jsonResponse(
                    status: 200,
                    ok: true,
                    key: "message",
                    value: message,
                    extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce]
                )
            } catch {
                return Self.jsonResponse(
                    status: 400,
                    ok: false,
                    key: "error",
                    value: error.localizedDescription,
                    extraHeaders: ["X-AuraTV-Next-Nonce": nextNonce]
                )
            }

        default:
            return Self.jsonResponse(status: 404, ok: false, key: "error", value: "Not found.")
        }
    }

    // MARK: - Pairing, Authorization & Replay Helpers

    private func handlePairRequest(_ request: LocalConfigHTTPRequest) -> LocalConfigHTTPResponse {
        if isLockedOut {
            return Self.jsonResponse(
                status: 429,
                ok: false,
                key: "error",
                value: "Too many failed pairing attempts. Generate a new pairing code on Apple TV."
            )
        }

        let fields = Self.parseFormURLEncoded(request.body)
        let submittedCode = (fields["pairing_code"] ?? "")
            .filter(\.isNumber)

        guard !rawPairingCode.isEmpty,
              Self.constantTimeEquals(submittedCode, rawPairingCode) else {
            failedPairAttempts += 1
            if failedPairAttempts >= Self.maxFailedPairAttempts {
                isLockedOut = true
                activeSessionToken = nil
                activeNonces.removeAll()
                statusMessage = "Pairing locked after repeated invalid codes. Generate a new code on Apple TV."
                return Self.jsonResponse(
                    status: 429,
                    ok: false,
                    key: "error",
                    value: "Too many failed pairing attempts. Generate a new pairing code on Apple TV."
                )
            }
            return Self.jsonResponse(status: 401, ok: false, key: "error", value: "Invalid pairing code.")
        }

        failedPairAttempts = 0
        let token = Self.randomHex(byteCount: 32)
        activeSessionToken = token
        activeNonces.removeAll()
        isPaired = true
        let csrfNonce = issueNonce()
        statusMessage = "Phone paired. Sensitive actions still require approval on Apple TV."

        let payload: [String: Any] = ["ok": true, "nonce": csrfNonce]
        let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{\"ok\":true}".utf8)
        return LocalConfigHTTPResponse(
            status: 200,
            contentType: "application/json; charset=utf-8",
            body: body,
            headers: Self.baseSecurityHeaders(extra: [
                "Set-Cookie": "auratv_session=\(token); Path=/; HttpOnly; SameSite=Strict",
                "X-AuraTV-Next-Nonce": csrfNonce
            ])
        )
    }

    private func isAuthenticatedRequest(_ request: LocalConfigHTTPRequest) -> Bool {
        guard let activeSessionToken, !activeSessionToken.isEmpty else { return false }
        guard !isSessionExpired(), !isLockedOut else { return false }
        guard let cookieHeader = request.header("cookie") else { return false }
        guard let candidate = Self.extractCookie(named: "auratv_session", from: cookieHeader) else { return false }
        return Self.constantTimeEquals(candidate, activeSessionToken)
    }

    private func issueNonce() -> String {
        if activeNonces.count >= Self.maxActiveNonces {
            activeNonces.removeAll()
        }
        let nonce = Self.randomHex(byteCount: 16)
        activeNonces.insert(nonce)
        return nonce
    }

    private func validateAndConsumeNonce(from request: LocalConfigHTTPRequest) -> Bool {
        let candidate: String? = {
            if let headerNonce = request.header("x-auratv-nonce"), !headerNonce.isEmpty {
                return headerNonce.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let contentType = request.header("content-type")?.lowercased(),
               contentType.contains("application/x-www-form-urlencoded") {
                return Self.parseFormURLEncoded(request.body)["_nonce"]
            }
            return nil
        }()
        guard let candidate, !candidate.isEmpty else { return false }
        for existing in activeNonces {
            if Self.constantTimeEquals(existing, candidate) {
                activeNonces.remove(existing)
                return true
            }
        }
        return false
    }

    private func consumeExplicitTVApproval(
        for action: LocalConfigSensitiveAction, body: Data, detail: String
    ) -> Grant? {
        let now = nowProvider()
        // Each retry needs a fresh nonce. Only the operation and raw body stay stable.
        let digest = Data(SHA256.hash(data: body))
        if let grant = grantedApproval {
            grantedApproval = nil
            activeApprovalSummary = nil
            if now < grant.expiresAt, grant.request.sessionID == sessionID,
               grant.request.action == action, grant.request.bodyDigest == digest {
                return grant
            }
        }
        pendingApproval = LocalConfigPendingApproval(
            id: UUID(), action: action, detail: detail, requestedAt: now,
            sessionID: sessionID, bodyDigest: digest
        )
        statusMessage = "Approval requested on Apple TV: \(action.displayTitle)"
        return nil
    }

    private func isValidHostHeader(_ hostHeader: String?) -> Bool {
        guard let rawHost = hostHeader?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !rawHost.isEmpty else {
            return false
        }
        let expected = "\(boundHost.lowercased()):\(boundPort)"
        if rawHost == expected { return true }
        if boundHost == "127.0.0.1" && rawHost == "localhost:\(boundPort)" { return true }
        return false
    }

    private func isValidSameOriginPost(_ request: LocalConfigHTTPRequest) -> Bool {
        let expectedOrigin = "http://\(boundHost.lowercased()):\(boundPort)"
        let alternateLoopbackOrigin = boundHost == "127.0.0.1" ? "http://localhost:\(boundPort)" : nil

        if let origin = request.header("origin")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !origin.isEmpty {
            return origin == expectedOrigin || (alternateLoopbackOrigin != nil && origin == alternateLoopbackOrigin)
        }
        if let referer = request.header("referer")?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: referer),
           let scheme = url.scheme?.lowercased(),
           let host = url.host?.lowercased(),
           let port = url.port {
            let derivedOrigin = "\(scheme)://\(host):\(port)"
            return derivedOrigin == expectedOrigin || (alternateLoopbackOrigin != nil && derivedOrigin == alternateLoopbackOrigin)
        }
        return false
    }

    private static func snapshotContainsSensitiveCredentials(_ snapshot: AuraBackupSnapshot) -> Bool {
        if !snapshot.installedAddons.isEmpty {
            return true
        }
        guard let settings = snapshot.settings else { return false }
        let sensitiveValues = [
            settings.tmdbApiKey,
            settings.mdblistApiKey,
            settings.subdlApiKey,
            settings.openSubtitlesApiKey,
            settings.aiTranslationApiKey,
            settings.aioStreamsUrl,
            settings.aioStreamsAdditionalUrls
        ]
        return sensitiveValues.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: - Cryptographic Random & Constant-Time Utilities (Public Security.framework)

    nonisolated static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: max(1, byteCount))
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed with status \(status)")
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func randomDigits(count: Int) -> String {
        var result = ""
        result.reserveCapacity(count)
        while result.count < count {
            var byte: UInt8 = 0
            let status = SecRandomCopyBytes(kSecRandomDefault, 1, &byte)
            precondition(status == errSecSuccess, "SecRandomCopyBytes failed with status \(status)")
            // Rejection sampling to eliminate modulo bias (250 is a multiple of 10).
            if byte < 250 {
                result.append(String(byte % 10))
            }
        }
        return result
    }

    nonisolated static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for idx in 0..<a.count {
            diff |= a[idx] ^ b[idx]
        }
        return diff == 0
    }

    // MARK: - Parsing & Response Helpers

    nonisolated static func parseRawHTTPRequest(
        _ buffer: Data,
        isEOF: Bool,
        maxHeaderBytes: Int = LocalConfigServer.maxHeaderBytes,
        maxBodyBytes: Int = LocalConfigServer.maxTotalBodyBytes
    ) -> LocalConfigHTTPParseResult {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEndRange = buffer.range(of: separator) else {
            if buffer.count > maxHeaderBytes {
                return .headerTooLarge
            }
            return isEOF && !buffer.isEmpty ? .malformed("Incomplete HTTP headers.") : .incomplete
        }

        let headerLength = headerEndRange.lowerBound - buffer.startIndex
        guard headerLength <= maxHeaderBytes else {
            return .headerTooLarge
        }

        let headerData = buffer.subdata(in: buffer.startIndex..<headerEndRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .malformed("Non-UTF-8 HTTP headers.")
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .malformed("Missing HTTP request line.")
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            return .malformed("Malformed HTTP request line.")
        }

        let method = String(parts[0])
        let path = String(parts[1])
        let version = String(parts[2])
        guard !method.isEmpty,
              path.hasPrefix("/"),
              !path.contains("\0"),
              (version == "HTTP/1.1" || version == "HTTP/1.0") else {
            return .malformed("Unsupported HTTP request line.")
        }

        var headers: [String: String] = [:]
        var contentLength: Int? = nil

        for line in lines.dropFirst() {
            guard !line.isEmpty else { continue }
            guard let colonIndex = line.firstIndex(of: ":") else {
                return .malformed("Malformed HTTP header.")
            }
            let rawName = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let rawValue = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            guard !rawName.isEmpty else {
                return .malformed("Empty HTTP header name.")
            }

            if rawName == "transfer-encoding" {
                return .malformed("Chunked Transfer-Encoding is not supported.")
            }
            if rawName == "content-length" {
                guard contentLength == nil,
                      let parsedLength = Int(rawValue),
                      parsedLength >= 0 else {
                    return .malformed("Invalid or duplicate Content-Length.")
                }
                if parsedLength > maxBodyBytes {
                    return .payloadTooLarge
                }
                contentLength = parsedLength
            }

            if let existing = headers[rawName], rawName == "cookie" {
                headers[rawName] = "\(existing); \(rawValue)"
            } else {
                headers[rawName] = rawValue
            }
        }

        let expectedBodyLength = contentLength ?? 0
        let bodyStart = headerEndRange.upperBound
        let availableBody = buffer.endIndex - bodyStart
        if availableBody > maxBodyBytes {
            return .payloadTooLarge
        }
        if availableBody < expectedBodyLength {
            return isEOF ? .malformed("Truncated HTTP request body.") : .incomplete
        }

        let bodyEnd = bodyStart + expectedBodyLength
        let body = expectedBodyLength > 0 ? buffer.subdata(in: bodyStart..<bodyEnd) : Data()
        return .complete(LocalConfigHTTPRequest(method: method, path: path, headers: headers, body: body))
    }

    private static func normalizedRoutePath(_ rawPath: String) -> String {
        if let qIndex = rawPath.firstIndex(of: "?") {
            return String(rawPath[..<qIndex])
        }
        return rawPath
    }

    private static func extractCookie(named name: String, from header: String) -> String? {
        for part in header.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            let kv = trimmed.split(separator: "=", maxSplits: 1)
            if kv.count == 2, String(kv[0]) == name {
                return String(kv[1])
            }
        }
        return nil
    }

    private static func parseFormURLEncoded(_ data: Data) -> [String: String] {
        guard let bodyString = String(data: data, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for pair in bodyString.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let rawKey = parts.first else { continue }
            let rawVal = parts.count > 1 ? String(parts[1]) : ""
            let key = String(rawKey).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(rawKey)
            let val = rawVal.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? rawVal
            result[key] = val
        }
        return result
    }

    private nonisolated static func baseSecurityHeaders(extra: [String: String] = [:]) -> [String: String] {
        var headers: [String: String] = [
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
            "X-Frame-Options": "DENY",
            "Referrer-Policy": "no-referrer"
        ]
        for (k, v) in extra {
            headers[k] = v
        }
        return headers
    }

    private static func htmlResponse(status: Int, html: String, cspNonce: String) -> LocalConfigHTTPResponse {
        LocalConfigHTTPResponse(
            status: status,
            contentType: "text/html; charset=utf-8",
            body: Data(html.utf8),
            headers: baseSecurityHeaders(extra: [
                "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-\(cspNonce)'; connect-src 'self'; form-action 'self'; frame-ancestors 'none'"
            ])
        )
    }

    private nonisolated static func plainTextResponse(status: Int, text: String) -> LocalConfigHTTPResponse {
        LocalConfigHTTPResponse(
            status: status,
            contentType: "text/plain; charset=utf-8",
            body: Data(text.utf8),
            headers: baseSecurityHeaders()
        )
    }

    private static func methodNotAllowed(allow: String) -> LocalConfigHTTPResponse {
        jsonResponse(
            status: 405,
            ok: false,
            key: "error",
            value: "Method not allowed.",
            extraHeaders: ["Allow": allow]
        )
    }

    private static func approvalRequiredResponse(nextNonce: String) -> LocalConfigHTTPResponse {
        let dict: [String: Any] = [
            "ok": false,
            "approvalRequired": true,
            "error": "Approval required on Apple TV. Select Approve on your Apple TV screen, then retry."
        ]
        let body = (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{\"ok\":false,\"approvalRequired\":true}".utf8)
        return LocalConfigHTTPResponse(
            status: 403,
            contentType: "application/json; charset=utf-8",
            body: body,
            headers: baseSecurityHeaders(extra: ["X-AuraTV-Next-Nonce": nextNonce])
        )
    }

    private static func jsonResponse(
        status: Int,
        ok: Bool,
        key: String,
        value: String,
        extraHeaders: [String: String] = [:]
    ) -> LocalConfigHTTPResponse {
        let dict: [String: Any] = ["ok": ok, key: value]
        let data = (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{\"ok\":\(ok)}".utf8)
        return LocalConfigHTTPResponse(
            status: status,
            contentType: "application/json; charset=utf-8",
            body: data,
            headers: baseSecurityHeaders(extra: extraHeaders)
        )
    }

    private static func localIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var preferredEn0: String?
        var preferredEn1: String?
        var fallbackPrivate: String?
        var fallbackAny: String?

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let ifName = String(cString: interface.ifa_name)
                    if ifName == "en0" && !ip.hasPrefix("169.254.") {
                        preferredEn0 = ip
                    } else if ifName == "en1" && !ip.hasPrefix("169.254.") {
                        preferredEn1 = ip
                    } else if !ip.hasPrefix("169.254.") && fallbackPrivate == nil {
                        fallbackPrivate = ip
                    } else if fallbackAny == nil {
                        fallbackAny = ip
                    }
                }
            }
            ptr = interface.ifa_next
        }

        return preferredEn0 ?? preferredEn1 ?? fallbackPrivate ?? fallbackAny
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: - Responsive Mobile HTML Templates (Zero Secrets Rendered)

    private static func pairingScreenHTML(isLockedOut: Bool, cspNonce: String) -> String {
        let lockoutBanner = isLockedOut
            ? "<p class=\"warn\">Too many failed attempts. Generate a new pairing code on Apple TV.</p>"
            : ""
        return """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
          <title>Pair with AuraTV</title>
          <style>
            :root { color-scheme: dark; }
            body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; background: #090b10; color: #f4f6fb; padding: 24px 16px 40px; }
            .card { max-width: 520px; margin: 0 auto; background: #141822; border: 1px solid rgba(255,255,255,0.1); border-radius: 20px; padding: 24px; }
            h1 { margin: 0 0 8px; font-size: 24px; font-weight: 700; }
            p.sub { margin: 0 0 20px; color: #9aa3b2; font-size: 14px; line-height: 1.5; }
            .warn { color: #ff9f43; font-size: 13px; margin-bottom: 14px; }
            label { display: block; font-size: 13px; font-weight: 600; color: #dce2ee; margin-bottom: 6px; }
            input { width: 100%; box-sizing: border-box; background: #0c0f16; color: #fff; border: 1px solid rgba(255,255,255,0.18); border-radius: 12px; padding: 14px; font-size: 20px; letter-spacing: 0.14em; text-align: center; }
            button { margin-top: 18px; width: 100%; border: 0; border-radius: 999px; background: #ffffff; color: #090b10; font-size: 16px; font-weight: 700; padding: 14px 20px; cursor: pointer; }
            #pair-status { margin-top: 12px; font-size: 13px; color: #9aa3b2; min-height: 20px; }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>Pair with Apple TV</h1>
            <p class="sub">Enter the 8-digit pairing code shown on your Apple TV screen. Plaintext HTTP is restricted to non-credential backups and custom subtitle fonts; enter API keys directly in AuraTV Settings using Apple TV's encrypted iPhone keyboard.</p>
            \(lockoutBanner)
            <form id="pair-form">
              <label for="pairing_code">Apple TV Pairing Code</label>
              <input id="pairing_code" name="pairing_code" type="text" inputmode="numeric" autocomplete="one-time-code" placeholder="0000-0000" required />
              <button type="submit">Pair Session</button>
            </form>
            <p id="pair-status" role="status"></p>
          </div>
          <script nonce="\(escapeHTML(cspNonce))">
            document.getElementById('pair-form').onsubmit = async function (event) {
              event.preventDefault();
              const status = document.getElementById('pair-status');
              const code = document.getElementById('pairing_code').value;
              status.textContent = 'Verifying pairing code...';
              try {
                const body = new URLSearchParams({ pairing_code: code });
                const resp = await fetch('/pair', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body });
                const data = await resp.json();
                if (resp.ok && data.ok) {
                  window.location.reload();
                } else {
                  status.textContent = data.error || 'Pairing failed.';
                }
              } catch {
                status.textContent = 'Connection failed. Check that Apple TV pairing is still open.';
              }
            };
          </script>
        </body>
        </html>
        """
    }

    private static func pairedWorkspaceHTML(
        csrfNonce: String,
        cspNonce: String,
        approvalStatus: String?
    ) -> String {
        let approvalBanner = approvalStatus.map {
            "<p class=\"notice\">\(escapeHTML($0))</p>"
        } ?? ""
        return """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
          <title>AuraTV Local Tools</title>
          <style>
            :root { color-scheme: dark; }
            body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; background: #090b10; color: #f4f6fb; padding: 24px 16px 40px; }
            .card { max-width: 560px; margin: 0 auto; background: #141822; border: 1px solid rgba(255,255,255,0.1); border-radius: 20px; padding: 24px; }
            h1 { margin: 0 0 6px; font-size: 24px; font-weight: 700; }
            h2 { margin: 0 0 8px; font-size: 18px; }
            p.sub, .hint { margin: 0 0 14px; color: #9aa3b2; font-size: 14px; line-height: 1.45; }
            .notice { padding: 12px 14px; border-radius: 12px; background: rgba(255,255,255,0.06); color: #dce2ee; font-size: 13px; margin-bottom: 18px; }
            section { margin-top: 22px; padding-top: 20px; border-top: 1px solid rgba(255,255,255,0.1); }
            input { width: 100%; box-sizing: border-box; background: #0c0f16; color: #fff; border: 1px solid rgba(255,255,255,0.16); border-radius: 12px; padding: 12px 14px; font-size: 15px; }
            button { margin-top: 12px; width: 100%; border: 0; border-radius: 999px; background: #ffffff; color: #090b10; font-size: 15px; font-weight: 700; padding: 13px 18px; cursor: pointer; }
            button.secondary { background: #262b38; color: #ffffff; border: 1px solid rgba(255,255,255,0.2); }
            .status { font-size: 13px; color: #9aa3b2; margin-top: 10px; min-height: 18px; }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>AuraTV Paired Session</h1>
            <p class="sub">API keys and secret manifest URLs are never sent over plaintext HTTP. Enter credentials directly in AuraTV Settings using Apple TV's encrypted iPhone keyboard.</p>
            \(approvalBanner)
            <section>
              <h2>Credential-Free Backup &amp; Restore</h2>
              <p class="hint">Exports and restores preferences, Home layout, watch history, watchlist, and custom artwork without API keys or addon URLs. Each action requires one-time approval on Apple TV.</p>
              <button type="button" id="download-backup-btn">Download Redacted Backup (.json)</button>
              <p id="download-result" class="status" role="status"></p>
              <input type="file" id="restore-file" accept=".json,application/json" style="margin-top: 10px;" />
              <button type="button" id="restore-btn" class="secondary">Upload &amp; Restore Redacted Backup</button>
              <p id="restore-result" class="status" role="status"></p>
            </section>
            <section>
              <h2>Custom Subtitle Fonts</h2>
              <p class="hint">Upload a .ttf or .otf file (up to 6 MB). Requires one-time approval on Apple TV.</p>
              <input type="file" id="font-file" accept=".ttf,.otf" />
              <button type="button" id="font-btn" class="secondary">Upload Font</button>
              <p id="font-result" class="status" role="status"></p>
            </section>
          </div>
          <script nonce="\(escapeHTML(cspNonce))">
            let activeNonce = "\(escapeHTML(csrfNonce))";
            function updateNonce(resp) {
              const next = resp.headers.get('X-AuraTV-Next-Nonce');
              if (next) { activeNonce = next; }
            }
            document.getElementById('download-backup-btn').onclick = async function () {
              const status = document.getElementById('download-result');
              status.textContent = 'Requesting backup...';
              try {
                const resp = await fetch('/backup/download', { method: 'POST', headers: { 'X-AuraTV-Nonce': activeNonce } });
                updateNonce(resp);
                if (resp.ok) {
                  const blob = await resp.blob();
                  const url = URL.createObjectURL(blob);
                  const a = document.createElement('a');
                  a.href = url;
                  a.download = 'auratv-backup-redacted.json';
                  a.click();
                  URL.revokeObjectURL(url);
                  status.textContent = 'Redacted backup downloaded.';
                } else {
                  const payload = await resp.json();
                  status.textContent = payload.error || 'Backup request rejected.';
                }
              } catch {
                status.textContent = 'Backup request failed.';
              }
            };
            document.getElementById('restore-btn').onclick = async function () {
              const file = document.getElementById('restore-file').files[0];
              const status = document.getElementById('restore-result');
              if (!file) { status.textContent = 'Select a .json backup file first.'; return; }
              status.textContent = 'Uploading backup...';
              try {
                const text = await file.text();
                const resp = await fetch('/restore', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-AuraTV-Nonce': activeNonce }, body: text });
                updateNonce(resp);
                const payload = await resp.json();
                status.textContent = (resp.ok && payload.ok) ? (payload.summary || 'Restored.') : (payload.error || 'Restore failed.');
              } catch {
                status.textContent = 'Restore failed.';
              }
            };
            document.getElementById('font-btn').onclick = async function () {
              const file = document.getElementById('font-file').files[0];
              const status = document.getElementById('font-result');
              if (!file) { status.textContent = 'Select a .ttf or .otf font first.'; return; }
              if (file.size > 6 * 1024 * 1024) { status.textContent = 'File exceeds 6 MB.'; return; }
              status.textContent = 'Uploading font...';
              try {
                const resp = await fetch('/fonts/upload', { method: 'POST', headers: { 'X-AuraTV-Nonce': activeNonce }, body: file });
                updateNonce(resp);
                const payload = await resp.json();
                status.textContent = (resp.ok && payload.ok) ? (payload.message || 'Font installed.') : (payload.error || 'Upload failed.');
              } catch {
                status.textContent = 'Upload failed.';
              }
            };
          </script>
        </body>
        </html>
        """
    }
}

// MARK: - Bounded, Timeout-Enforced HTTP Connection Helper

private final class HTTPClientConnection: @unchecked Sendable {
    private struct ConnectionState: Sendable {
        var buffer = Data()
        var didHandleRequest = false
        var isClosed = false
    }

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let timeoutSeconds: TimeInterval
    private let maxHeaderBytes: Int
    private let maxBodyBytes: Int
    private let onRequest: @Sendable (LocalConfigHTTPRequest) async -> LocalConfigHTTPResponse
    private let onClose: @Sendable () -> Void
    private let stateLock = OSAllocatedUnfairLock(initialState: ConnectionState())
    private let timeoutLock = OSAllocatedUnfairLock<DispatchWorkItem?>(initialState: nil)

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        timeoutSeconds: TimeInterval,
        maxHeaderBytes: Int,
        maxBodyBytes: Int,
        onRequest: @escaping @Sendable (LocalConfigHTTPRequest) async -> LocalConfigHTTPResponse,
        onClose: @escaping @Sendable () -> Void
    ) {
        self.connection = connection
        self.queue = queue
        self.timeoutSeconds = timeoutSeconds
        self.maxHeaderBytes = maxHeaderBytes
        self.maxBodyBytes = maxBodyBytes
        self.onRequest = onRequest
        self.onClose = onClose
    }

    func start() {
        scheduleTimeout()
        connection.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.close()
            } else if case .cancelled = state {
                self?.close()
            }
        }
        connection.start(queue: queue)
        receiveNextChunk()
    }

    func cancel() {
        close()
    }

    private func scheduleTimeout() {
        let item = DispatchWorkItem { [weak self] in
            self?.close()
        }
        timeoutLock.withLock { existing in
            existing?.cancel()
            existing = item
        }
        queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: item)
    }

    private func cancelTimeout() {
        timeoutLock.withLock { existing in
            existing?.cancel()
            existing = nil
        }
    }

    private func close() {
        let shouldClose = stateLock.withLock { state -> Bool in
            guard !state.isClosed else { return false }
            state.isClosed = true
            return true
        }
        guard shouldClose else { return }
        cancelTimeout()
        connection.cancel()
        onClose()
    }

    private enum ReceiveAction: Sendable {
        case sendError(status: Int, message: String)
        case handleRequest(LocalConfigHTTPRequest)
        case closeConnection
        case continueReceiving
        case ignore
    }

    private func receiveNextChunk() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] content, _, isComplete, error in
            guard let self else { return }

            let action: ReceiveAction = self.stateLock.withLock { state in
                guard !state.isClosed else { return .ignore }

                if let content, !content.isEmpty {
                    let hardCap = self.maxBodyBytes + self.maxHeaderBytes + 64
                    guard state.buffer.count + content.count <= hardCap else {
                        state.didHandleRequest = true
                        return .sendError(status: 413, message: "Request payload too large.")
                    }
                    state.buffer.append(content)
                }

                if error != nil {
                    return .closeConnection
                }

                guard !state.didHandleRequest else {
                    return .ignore
                }

                let parsed = LocalConfigServer.parseRawHTTPRequest(
                    state.buffer,
                    isEOF: isComplete,
                    maxHeaderBytes: self.maxHeaderBytes,
                    maxBodyBytes: self.maxBodyBytes
                )
                switch parsed {
                case .complete(let request):
                    state.didHandleRequest = true
                    return .handleRequest(request)
                case .headerTooLarge:
                    state.didHandleRequest = true
                    return .sendError(status: 431, message: "Request headers too large.")
                case .payloadTooLarge:
                    state.didHandleRequest = true
                    return .sendError(status: 413, message: "Request payload too large.")
                case .malformed(let reason):
                    state.didHandleRequest = true
                    return .sendError(status: 400, message: reason)
                case .incomplete:
                    return isComplete ? .closeConnection : .continueReceiving
                }
            }

            switch action {
            case .sendError(let status, let message):
                self.cancelTimeout()
                self.sendResponse(
                    LocalConfigHTTPResponse(
                        status: status,
                        contentType: "text/plain; charset=utf-8",
                        body: Data(message.utf8),
                        headers: ["Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"]
                    )
                )
            case .handleRequest(let request):
                self.cancelTimeout()
                Task {
                    let response = await self.onRequest(request)
                    self.queue.async {
                        self.sendResponse(response)
                    }
                }
            case .closeConnection:
                self.close()
            case .continueReceiving:
                self.receiveNextChunk()
            case .ignore:
                break
            }
        }
    }

    private func sendResponse(_ response: LocalConfigHTTPResponse) {
        guard stateLock.withLock({ !$0.isClosed }) else { return }
        let reason = Self.reasonPhrase(for: response.status)
        var headerLines = [
            "HTTP/1.1 \(response.status) \(reason)",
            "Content-Type: \(response.contentType)",
            "Content-Length: \(response.body.count)",
            "Connection: close"
        ]
        for (key, value) in response.headers.sorted(by: { $0.key < $1.key }) {
            headerLines.append("\(key): \(value)")
        }
        let header = headerLines.joined(separator: "\r\n") + "\r\n\r\n"
        var fullData = Data(header.utf8)
        fullData.append(response.body)

        connection.send(content: fullData, completion: .contentProcessed { [weak self] _ in
            self?.close()
        })
    }

    private static func reasonPhrase(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        case 429: return "Too Many Requests"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 503: return "Service Unavailable"
        default: return "Error"
        }
    }
}
