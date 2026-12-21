import Foundation
import Network
import Security
import RefractCore

public actor BridgeServer {
    public static let defaultPort: UInt16 = 48123
    public static let chunkSizeBytes = 8 * 1024 * 1024 // 8 MB chunks

    public typealias PairingApprover = @Sendable (PairingPrompt) async -> Bool
    public typealias ActivityObserver = @Sendable ([BridgeActivitySummary]) -> Void

    private var listener: NWListener?
    private let networkQueue = DispatchQueue(label: "dev.refract.bridge.network", qos: .userInitiated)
    private let cacheRoot: URL
    private var authToken: String
    private let useSharedStoreToken: Bool
    private var configProvider: @Sendable () async -> BridgeConfigSnapshot
    private var maxConcurrentVideoJobsProvider: @Sendable () async -> Int
    private var pairingApprover: PairingApprover
    private var activityObserver: ActivityObserver?

    private var jobs: [String: JobRecord] = [:]
    private var cleanupTask: Task<Void, Never>?

    public private(set) var activePort: UInt16 = 0
    public private(set) var isRunning: Bool = false

    private struct JobRecord {
        var id: String
        var filename: String
        var workDir: URL
        var inputURL: URL
        var outputDir: URL
        var preset: UniquifyPreset
        var overrides: TransformOverrides
        var copies: Int
        var namingMode: OutputNamingMode
        var expectedBytes: Int64?
        var receivedBytes: Int64
        var status: BridgeJobState
        var progress: Double
        var phase: String
        var error: String?
        var files: [BridgeOutputFileInfo]
        var outputURLs: [URL]
        var createdAt: Date
        var task: Task<Void, Never>?
    }

    public init(
        token: String? = nil,
        cacheDirectory: URL? = nil,
        configProvider: @escaping @Sendable () async -> BridgeConfigSnapshot = { BridgeConfigSnapshot() },
        maxConcurrentVideoJobsProvider: @escaping @Sendable () async -> Int = { 1 },
        pairingApprover: @escaping PairingApprover = { _ in false },
        activityObserver: ActivityObserver? = nil
    ) {
        self.useSharedStoreToken = (token == nil)
        self.authToken = token ?? SharedBridgeStore.loadOrCreateToken()
        self.cacheRoot = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dev.refract.app/bridge-jobs", isDirectory: true)
        self.configProvider = configProvider
        self.maxConcurrentVideoJobsProvider = maxConcurrentVideoJobsProvider
        self.pairingApprover = pairingApprover
        self.activityObserver = activityObserver
    }

    public func currentToken() -> String {
        if useSharedStoreToken {
            authToken = SharedBridgeStore.loadOrCreateToken()
        }
        return authToken
    }

    public func regenerateToken() -> String {
        let fresh = SharedBridgeStore.regenerateToken()
        authToken = fresh
        return fresh
    }

    public func setPairingApprover(_ approver: @escaping PairingApprover) {
        self.pairingApprover = approver
    }

    public func setConfigProvider(_ provider: @escaping @Sendable () async -> BridgeConfigSnapshot) {
        self.configProvider = provider
    }

    public func setActivityObserver(_ observer: ActivityObserver?) {
        self.activityObserver = observer
    }

    public func start(preferredPort: UInt16 = defaultPort) async throws -> UInt16 {
        if isRunning { return activePort }
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)

        for candidate in preferredPort...(preferredPort + 9) {
            if let boundPort = try? await tryStartListener(on: candidate) {
                activePort = boundPort
                isRunning = true
                startCleanupLoop()
                return boundPort
            }
        }
        throw NSError(domain: "RefractBridge", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Could not bind loopback HTTP bridge on ports \(preferredPort)...\(preferredPort + 9)."
        ])
    }

    public func stop() {
        cleanupTask?.cancel()
        cleanupTask = nil
        listener?.cancel()
        listener = nil
        isRunning = false
        activePort = 0

        for (_, job) in jobs {
            job.task?.cancel()
            try? FileManager.default.removeItem(at: job.workDir)
        }
        jobs.removeAll()
        notifyActivity()
    }

    private func tryStartListener(on port: UInt16) async throws -> UInt16 {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "RefractBridge", code: 2)
        }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        let newListener = try NWListener(using: params)

        return try await withCheckedThrowingContinuation { continuation in
            let resumed = OnceFlag()
            newListener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if resumed.claim() {
                        let actualPort = newListener.port?.rawValue ?? port
                        continuation.resume(returning: actualPort)
                    }
                case .failed(let error):
                    if resumed.claim() {
                        newListener.cancel()
                        continuation.resume(throwing: error)
                    }
                case .cancelled:
                    if resumed.claim() {
                        continuation.resume(throwing: CancellationError())
                    }
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                Task {
                    await self.handleConnection(connection)
                }
            }

            self.listener = newListener
            newListener.start(queue: self.networkQueue)
        }
    }

    private func startCleanupLoop() {
        cleanupTask?.cancel()
        cleanupTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                await self?.purgeExpiredJobs()
            }
        }
    }

    private func purgeExpiredJobs() {
        let cutoff = Date().addingTimeInterval(-15 * 60)
        let expiredIDs = jobs.compactMap { id, rec -> String? in
            guard rec.status == .completed || rec.status == .failed || rec.status == .cancelled else { return nil }
            return rec.createdAt < cutoff ? id : nil
        }
        for id in expiredIDs {
            if let rec = jobs.removeValue(forKey: id) {
                try? FileManager.default.removeItem(at: rec.workDir)
            }
        }
        if !expiredIDs.isEmpty { notifyActivity() }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: networkQueue)
        Task.detached { [weak self] in
            guard let self else {
                connection.cancel()
                return
            }
            defer { connection.cancel() }
            do {
                guard let (head, initialBody) = try await HTTPConnectionIO.readHeaders(from: connection) else {
                    return
                }
                await self.routeRequest(head: head, initialBody: initialBody, connection: connection)
            } catch {
                try? await HTTPConnectionIO.sendJSON(
                    connection: connection,
                    status: 400,
                    origin: nil,
                    body: ["error": error.localizedDescription]
                )
            }
        }
    }

    private func routeRequest(head: HTTPRequestHead, initialBody: Data, connection: NWConnection) async {
        let origin = head.headers["origin"]

        // Strict origin check: if Origin header is present, only allow chrome-extension:// origins
        if let origin, !origin.isEmpty, !origin.hasPrefix("chrome-extension://") {
            try? await HTTPConnectionIO.sendJSON(
                connection: connection,
                status: 403,
                origin: nil,
                body: ["error": "Forbidden origin"]
            )
            return
        }

        // Handle CORS / Private Network Access preflight
        if head.method == "OPTIONS" {
            try? await HTTPConnectionIO.sendEmpty(connection: connection, status: 204, origin: origin)
            return
        }

        let pathOnly = head.path.split(separator: "?").first.map(String.init) ?? head.path
        let parts = pathOnly.split(separator: "/").map(String.init)

        let expectedToken = currentToken()

        // 1. Public health check (no sensitive data)
        if head.method == "GET" && pathOnly == "/v1/health" {
            let suppliedToken = head.headers["x-refract-token"]
            let isPaired = suppliedToken == expectedToken
            let ffmpegOK = (try? await BinaryLocator.shared.resolveCapabilities()) != nil
            let resp = BridgeHealthResponse(
                ffmpegAvailable: ffmpegOK,
                paired: isPaired,
                port: activePort
            )
            try? await HTTPConnectionIO.sendEncodable(connection: connection, status: 200, origin: origin, payload: resp)
            return
        }

        // 2. 1-Click Pairing request (triggers native macOS confirmation prompt)
        if head.method == "POST" && pathOnly == "/v1/pair/request" {
            let body = (try? await HTTPConnectionIO.readRemainingBody(
                from: connection,
                initial: initialBody,
                contentLength: head.contentLength
            )) ?? Data()
            let payload = (try? JSONDecoder().decode(PairingRequestPayload.self, from: body))
            let prompt = PairingPrompt(
                extensionId: payload?.extensionId ?? origin ?? "chrome-extension",
                extensionName: payload?.extensionName ?? "Refract for Chrome"
            )
            let approved = await pairingApprover(prompt)
            if approved {
                try? await HTTPConnectionIO.sendJSON(
                    connection: connection,
                    status: 200,
                    origin: origin,
                    body: ["token": currentToken()]
                )
            } else {
                try? await HTTPConnectionIO.sendJSON(
                    connection: connection,
                    status: 403,
                    origin: origin,
                    body: ["error": "Pairing denied by user"]
                )
            }
            return
        }

        // Authenticate all remaining routes
        guard head.headers["x-refract-token"] == expectedToken else {
            try? await HTTPConnectionIO.sendJSON(
                connection: connection,
                status: 401,
                origin: origin,
                body: ["error": "Unauthorized. Pair Chrome extension with Refract first."]
            )
            return
        }

        // 3. GET /v1/config
        if head.method == "GET" && pathOnly == "/v1/config" {
            let snapshot = await configProvider()
            try? await HTTPConnectionIO.sendEncodable(connection: connection, status: 200, origin: origin, payload: snapshot)
            return
        }

        // 4. POST /v1/jobs (create chunked upload job session)
        if head.method == "POST" && pathOnly == "/v1/jobs" {
            do {
                let body = try await HTTPConnectionIO.readRemainingBody(
                    from: connection,
                    initial: initialBody,
                    contentLength: head.contentLength
                )
                let req = try JSONDecoder().decode(BridgeCreateJobRequest.self, from: body)
                let created = try await createJob(req)
                try? await HTTPConnectionIO.sendEncodable(connection: connection, status: 201, origin: origin, payload: created)
            } catch {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 400, origin: origin, body: ["error": error.localizedDescription])
            }
            return
        }

        // 5. PUT /v1/jobs/:id/chunks/:index (stream binary chunk straight to disk)
        if head.method == "PUT" && parts.count == 5 && parts[0] == "v1" && parts[1] == "jobs" && parts[3] == "chunks" {
            let jobId = parts[2]
            guard let job = jobs[jobId] else {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 404, origin: origin, body: ["error": "Job not found"])
                return
            }
            do {
                let written = try await HTTPConnectionIO.streamBodyToFile(
                    from: connection,
                    initial: initialBody,
                    contentLength: head.contentLength,
                    destinationURL: job.inputURL
                )
                jobs[jobId]?.receivedBytes += written
                try? await HTTPConnectionIO.sendJSON(
                    connection: connection,
                    status: 200,
                    origin: origin,
                    body: ["receivedBytes": "\(jobs[jobId]?.receivedBytes ?? written)"]
                )
            } catch {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 500, origin: origin, body: ["error": error.localizedDescription])
            }
            return
        }

        // 6. POST /v1/jobs/:id/start
        if head.method == "POST" && parts.count == 4 && parts[0] == "v1" && parts[1] == "jobs" && parts[3] == "start" {
            let jobId = parts[2]
            if startProcessingJob(id: jobId) {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 202, origin: origin, body: ["status": "queued"])
            } else {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 404, origin: origin, body: ["error": "Job not found"])
            }
            return
        }

        // 7. GET /v1/jobs/:id
        if head.method == "GET" && parts.count == 3 && parts[0] == "v1" && parts[1] == "jobs" {
            let jobId = parts[2]
            if let status = jobStatusResponse(id: jobId) {
                try? await HTTPConnectionIO.sendEncodable(connection: connection, status: 200, origin: origin, payload: status)
            } else {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 404, origin: origin, body: ["error": "Job not found"])
            }
            return
        }

        // 8. GET /v1/jobs/:id/files/:index (supports Range requests for chunked download)
        if head.method == "GET" && parts.count == 5 && parts[0] == "v1" && parts[1] == "jobs" && parts[3] == "files",
           let fileIndex = Int(parts[4]) {
            let jobId = parts[2]
            guard let job = jobs[jobId], fileIndex >= 0, fileIndex < job.outputURLs.count else {
                try? await HTTPConnectionIO.sendJSON(connection: connection, status: 404, origin: origin, body: ["error": "File not found"])
                return
            }
            let fileURL = job.outputURLs[fileIndex]
            let fileInfo = job.files[fileIndex]
            try? await HTTPConnectionIO.streamFileResponse(
                connection: connection,
                fileURL: fileURL,
                mimeType: fileInfo.mimeType,
                downloadFilename: fileInfo.filename,
                rangeHeader: head.headers["range"],
                origin: origin
            )
            return
        }

        // 9. DELETE /v1/jobs/:id
        if head.method == "DELETE" && parts.count == 3 && parts[0] == "v1" && parts[1] == "jobs" {
            let jobId = parts[2]
            cancelAndRemoveJob(id: jobId)
            try? await HTTPConnectionIO.sendEmpty(connection: connection, status: 204, origin: origin)
            return
        }

        try? await HTTPConnectionIO.sendJSON(connection: connection, status: 404, origin: origin, body: ["error": "Not found"])
    }

    private func createJob(_ req: BridgeCreateJobRequest) async throws -> BridgeCreateJobResponse {
        let copies = min(max(req.copies ?? 1, 1), RecipeGenerator.maxCopies)
        let config = await configProvider()

        var preset = req.preset ?? config.defaultPreset
        var overrides = req.overrides ?? TransformOverrides(
            metadataMode: config.metadataMode,
            encoderPreference: config.encoderPreference
        )
        if let customId = req.customPresetId,
           let custom = config.customPresets.first(where: { $0.id == customId }) {
            preset = custom.basePreset
            overrides = custom.overrides
        }

        let safeFilename = Self.sanitizeFilename(req.filename)
        let jobId = UUID().uuidString.lowercased()
        let workDir = cacheRoot.appendingPathComponent(jobId, isDirectory: true)
        let outputDir = workDir.appendingPathComponent("output", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let inputURL = workDir.appendingPathComponent(safeFilename)
        FileManager.default.createFile(atPath: inputURL.path, contents: nil)

        jobs[jobId] = JobRecord(
            id: jobId,
            filename: safeFilename,
            workDir: workDir,
            inputURL: inputURL,
            outputDir: outputDir,
            preset: preset,
            overrides: overrides,
            copies: copies,
            namingMode: req.namingMode ?? .cameraStyle,
            expectedBytes: req.totalBytes,
            receivedBytes: 0,
            status: .uploading,
            progress: 0.0,
            phase: "uploading",
            error: nil,
            files: [],
            outputURLs: [],
            createdAt: Date(),
            task: nil
        )
        notifyActivity()
        return BridgeCreateJobResponse(jobId: jobId, chunkSize: Self.chunkSizeBytes)
    }

    private func startProcessingJob(id: String) -> Bool {
        guard var job = jobs[id] else { return false }
        job.status = .queued
        job.phase = "queued"
        job.progress = 0.02

        let inputURL = job.inputURL
        let outputDir = job.outputDir
        let preset = job.preset
        let overrides = job.overrides
        let copies = job.copies
        let namingMode = job.namingMode

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let maxConc = await self.maxConcurrentVideoJobsProvider()
                let (_, results) = try await RefractEngine.shared.processFile(
                    inputURL: inputURL,
                    outputDirectory: outputDir,
                    preset: preset,
                    overrides: overrides,
                    copies: copies,
                    namingMode: namingMode,
                    maxConcurrentVideoJobs: maxConc,
                    onProgress: { prog in
                        Task {
                            await self.updateJobProgress(id: id, progress: prog)
                        }
                    }
                )
                await self.finishJob(id: id, results: results)
            } catch is CancellationError {
                await self.markJobCancelled(id: id)
            } catch {
                await self.failJob(id: id, error: error.localizedDescription)
            }
        }

        job.task = task
        jobs[id] = job
        notifyActivity()
        return true
    }

    private func updateJobProgress(id: String, progress: ProcessingProgress) {
        guard var job = jobs[id],
              job.status != .cancelled,
              job.status != .completed,
              job.status != .failed else { return }
        switch progress.phase {
        case .probing, .processing:
            job.status = .processing
        case .verifying:
            job.status = .verifying
        case .completed:
            return
        }
        job.phase = progress.phase.rawValue
        job.progress = max(job.progress, progress.fractionCompleted)
        jobs[id] = job
        notifyActivity()
    }

    private func finishJob(id: String, results: [ProcessedCopyResult]) {
        guard var job = jobs[id], job.status != .cancelled else { return }
        job.status = .completed
        job.phase = "completed"
        job.progress = 1.0
        job.outputURLs = results.map(\.outputURL)
        job.files = results.enumerated().map { idx, res in
            BridgeOutputFileInfo(
                index: idx,
                filename: res.outputURL.lastPathComponent,
                mimeType: res.mimeType,
                sizeBytes: res.outputFileSizeBytes,
                verification: res.verification
            )
        }
        jobs[id] = job
        notifyActivity()
    }

    private func failJob(id: String, error: String) {
        guard var job = jobs[id] else { return }
        job.status = .failed
        job.phase = "failed"
        job.error = error
        jobs[id] = job
        notifyActivity()
    }

    private func markJobCancelled(id: String) {
        guard var job = jobs[id] else { return }
        job.status = .cancelled
        job.phase = "cancelled"
        jobs[id] = job
        notifyActivity()
    }

    private func cancelAndRemoveJob(id: String) {
        if let job = jobs.removeValue(forKey: id) {
            job.task?.cancel()
            try? FileManager.default.removeItem(at: job.workDir)
            notifyActivity()
        }
    }

    private func jobStatusResponse(id: String) -> BridgeJobStatusResponse? {
        guard let job = jobs[id] else { return nil }
        return BridgeJobStatusResponse(
            jobId: job.id,
            filename: job.filename,
            status: job.status,
            progress: job.progress,
            phase: job.phase,
            error: job.error,
            files: job.files
        )
    }

    private func notifyActivity() {
        guard let observer = activityObserver else { return }
        let summaries = jobs.values
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(15)
            .map {
                BridgeActivitySummary(
                    id: $0.id,
                    filename: $0.filename,
                    status: $0.status,
                    progress: $0.progress,
                    createdAt: $0.createdAt,
                    outputCount: $0.files.count
                )
            }
        observer(Array(summaries))
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw).lastPathComponent
        let cleaned = base.replacingOccurrences(of: #"[^A-Za-z0-9._-]"#, with: "_", options: .regularExpression)
        return cleaned.isEmpty ? "media.mp4" : cleaned
    }

    private static func loadOrCreatePersistedToken() -> String {
        let key = "dev.refract.bridge.authToken"
        if let existing = UserDefaults.standard.string(forKey: key), existing.count >= 32 {
            return existing
        }
        let fresh = generateRandomHexToken()
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }

    private static func generateRandomHexToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Minimal Streaming HTTP/1.1 Connection I/O

private struct HTTPRequestHead: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var contentLength: Int64
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if flag { return false }
        flag = true
        return true
    }
}

private enum HTTPConnectionIO {
    private static let headerTerminator = Data("\r\n\r\n".utf8)

    static func readHeaders(from connection: NWConnection) async throws -> (HTTPRequestHead, Data)? {
        var buffer = Data()
        while true {
            if let range = buffer.range(of: headerTerminator) {
                let headerData = buffer[..<range.lowerBound]
                let remainder = Data(buffer[range.upperBound...])
                guard let headerString = String(data: headerData, encoding: .utf8) else {
                    return nil
                }
                let lines = headerString.components(separatedBy: "\r\n")
                guard let requestLine = lines.first else { return nil }
                let reqParts = requestLine.split(separator: " ")
                guard reqParts.count >= 2 else { return nil }
                let method = String(reqParts[0]).uppercased()
                let path = String(reqParts[1])
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[key] = val
                    }
                }
                let contentLength = Int64(headers["content-length"] ?? "") ?? 0
                return (HTTPRequestHead(method: method, path: path, headers: headers, contentLength: contentLength), remainder)
            }
            if buffer.count > 65_536 {
                throw NSError(domain: "RefractBridge", code: 431, userInfo: [NSLocalizedDescriptionKey: "Headers too large"])
            }
            let chunk = try await receiveChunk(from: connection, maxBytes: 16_384)
            guard let chunk, !chunk.isEmpty else {
                return nil
            }
            buffer.append(chunk)
        }
    }

    static func readRemainingBody(from connection: NWConnection, initial: Data, contentLength: Int64) async throws -> Data {
        guard contentLength > 0 else { return Data() }
        let target = Int(min(contentLength, 16 * 1024 * 1024))
        var data = Data(initial.prefix(target))
        while data.count < target {
            let needed = min(65_536, target - data.count)
            guard let chunk = try await receiveChunk(from: connection, maxBytes: needed), !chunk.isEmpty else {
                break
            }
            data.append(chunk)
        }
        return data
    }

    static func streamBodyToFile(
        from connection: NWConnection,
        initial: Data,
        contentLength: Int64,
        destinationURL: URL
    ) async throws -> Int64 {
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }
        try handle.seekToEnd()

        var remaining = contentLength
        var written: Int64 = 0

        if !initial.isEmpty && remaining > 0 {
            let slice = initial.prefix(Int(min(Int64(initial.count), remaining)))
            try handle.write(contentsOf: slice)
            written += Int64(slice.count)
            remaining -= Int64(slice.count)
        }

        while remaining > 0 {
            let toRead = Int(min(65_536, remaining))
            guard let chunk = try await receiveChunk(from: connection, maxBytes: toRead), !chunk.isEmpty else {
                break
            }
            try handle.write(contentsOf: chunk)
            written += Int64(chunk.count)
            remaining -= Int64(chunk.count)
        }
        return written
    }

    static func sendEncodable<T: Encodable>(
        connection: NWConnection,
        status: Int,
        origin: String?,
        payload: T
    ) async throws {
        let data = try JSONEncoder().encode(payload)
        let header = buildResponseHeader(
            status: status,
            contentType: "application/json; charset=utf-8",
            contentLength: Int64(data.count),
            origin: origin,
            extraHeaders: []
        )
        var full = Data(header.utf8)
        full.append(data)
        try await sendData(connection: connection, data: full)
    }

    static func sendJSON(
        connection: NWConnection,
        status: Int,
        origin: String?,
        body: [String: String]
    ) async throws {
        try await sendEncodable(connection: connection, status: status, origin: origin, payload: body)
    }

    static func sendEmpty(connection: NWConnection, status: Int, origin: String?) async throws {
        let header = buildResponseHeader(
            status: status,
            contentType: nil,
            contentLength: 0,
            origin: origin,
            extraHeaders: []
        )
        try await sendData(connection: connection, data: Data(header.utf8))
    }

    static func streamFileResponse(
        connection: NWConnection,
        fileURL: URL,
        mimeType: String,
        downloadFilename: String,
        rangeHeader: String?,
        origin: String?
    ) async throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let totalSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        var start: Int64 = 0
        var end: Int64 = max(0, totalSize - 1)
        var isPartial = false

        if let rangeHeader, rangeHeader.lowercased().hasPrefix("bytes=") {
            let spec = rangeHeader.dropFirst("bytes=".count)
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
            if bounds.count == 2 {
                if let s = Int64(bounds[0]) {
                    start = min(max(0, s), max(0, totalSize - 1))
                }
                if !bounds[1].isEmpty, let e = Int64(bounds[1]) {
                    end = min(max(start, e), max(0, totalSize - 1))
                }
                isPartial = true
            }
        }

        let length = totalSize == 0 ? 0 : (end - start + 1)
        var extra = [
            "Accept-Ranges: bytes",
            "Content-Disposition: attachment; filename=\"\(downloadFilename)\"",
            "Access-Control-Expose-Headers: Content-Length, Content-Range, Content-Disposition, Accept-Ranges"
        ]
        if isPartial {
            extra.append("Content-Range: bytes \(start)-\(end)/\(totalSize)")
        }

        let header = buildResponseHeader(
            status: isPartial ? 206 : 200,
            contentType: mimeType,
            contentLength: length,
            origin: origin,
            extraHeaders: extra
        )
        try await sendData(connection: connection, data: Data(header.utf8))

        guard length > 0 else { return }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(start))

        var remaining = length
        while remaining > 0 {
            let chunkCount = Int(min(262_144, remaining))
            let chunk = try handle.read(upToCount: chunkCount) ?? Data()
            if chunk.isEmpty { break }
            try await sendData(connection: connection, data: chunk)
            remaining -= Int64(chunk.count)
        }
    }

    private static func buildResponseHeader(
        status: Int,
        contentType: String?,
        contentLength: Int64,
        origin: String?,
        extraHeaders: [String]
    ) -> String {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 201: reason = "Created"
        case 202: reason = "Accepted"
        case 204: reason = "No Content"
        case 206: reason = "Partial Content"
        case 400: reason = "Bad Request"
        case 401: reason = "Unauthorized"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        default: reason = "Error"
        }

        var lines: [String] = ["HTTP/1.1 \(status) \(reason)"]
        if let contentType {
            lines.append("Content-Type: \(contentType)")
        }
        lines.append("Content-Length: \(contentLength)")
        lines.append("Connection: close")
        if let origin, origin.hasPrefix("chrome-extension://") {
            lines.append("Access-Control-Allow-Origin: \(origin)")
            lines.append("Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS")
            lines.append("Access-Control-Allow-Headers: Content-Type, X-Refract-Token, Range")
            lines.append("Access-Control-Allow-Private-Network: true")
            lines.append("Vary: Origin")
        }
        lines.append(contentsOf: extraHeaders)
        return lines.joined(separator: "\r\n") + "\r\n\r\n"
    }

    private static func receiveChunk(from connection: NWConnection, maxBytes: Int) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: maxBytes) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }

    private static func sendData(connection: NWConnection, data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }
}
