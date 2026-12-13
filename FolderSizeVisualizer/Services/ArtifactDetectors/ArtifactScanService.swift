//
//  ArtifactScanService.swift
//  FolderSizeVisualizer
//
//  Coordinates all artifact detectors and provides unified scanning API
//

import Foundation
import os

/// Structured scan diagnostics (RES-M-002): the unified log keeps a
/// post-mortem trace of a scan on a user machine, unlike stdout prints.
private nonisolated let scanLog = Logger(
    subsystem: "com.andrespaladines.folder.size.visualizer",
    category: "ArtifactScan"
)

/// Lock-guarded monotonic progress emitter shared by concurrent detector tasks.
/// Emmissions never decrease, so the UI progress bar cannot jump backwards
/// when detectors finish out of order.
private actor MonotonicProgress {
    private var last: Double = 0

    func emit(_ value: Double) -> Double {
        last = max(last, value)
        return last
    }
}

/// Outcome of one detector task. `summary` on success, `error` on failure;
/// skipped or artifact-less detectors carry neither (RES-M-001).
private struct DetectorOutcome: Sendable {
    var summary: ToolArtifactSummary?
    var error: String?
}

actor ArtifactScanService {
    
    struct PathConfig: Sendable {
        // Default known locations
        var derivedData: URL = URL(fileURLWithPath: "~/Library/Developer/Xcode/DerivedData").standardizedFileURL
        var archives: URL = URL(fileURLWithPath: "~/Library/Developer/Xcode/Archives").standardizedFileURL
        var simulatorRuntimesRoot: URL = URL(fileURLWithPath: "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime").standardizedFileURL
        var assetsRoot: URL = URL(fileURLWithPath: "/System/Library/AssetsV2").standardizedFileURL
        var simulatorDevices: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        var simulatorLogs: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/CoreSimulator")
        var simulatorCache: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Caches")
        var simulatorDeviceTypes: URL = URL(fileURLWithPath: "/Library/Developer/CoreSimulator/Profiles/DeviceTypes")
        var simulatorRuntimeAssets: URL = URL(fileURLWithPath: "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime")
        var simulatorXcodeDeviceSupport: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport")
        var simulatorXcodeDeviceLogs: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/Xcode/iOS Device Logs")
        var simulatorDiskImages: URL = URL(fileURLWithPath: "/Library/Developer/DeveloperDiskImages")

        // Per-tool override roots (if user wants custom locations)
        var overrides: [String: URL] = [:]

        func url(for key: String, default url: URL) -> URL {
            if let override = overrides[key] { return override }
            return url
        }
    }
    
    // MARK: - Scan Result
    
    struct ScanResult: Sendable {
        let toolSummaries: [ToolArtifactSummary]
        let totalSize: Int64
        let totalSafeToDelete: Int64
        let scanDate: Date
        /// Per-detector failure messages (RES-M-001). Empty on a healthy
        /// scan. The scan still completes when a detector fails (JD-20-002);
        /// this keeps the failure visible to the UI layer instead of silent.
        let detectorErrors: [String]
        
        var formattedTotalSize: String {
            ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
        }
        
        var formattedSafeToDeleteSize: String {
            ByteCountFormatter.string(fromByteCount: totalSafeToDelete, countStyle: .file)
        }
    }
    
    // MARK: - Properties
    
    private var detectors: [ArtifactDetector] = []

    // Test seam: injected detectors bypass ensureDetectorsInitialized.
    init(detectors: [ArtifactDetector]? = nil) {
        self.detectors = detectors ?? []
    }
    
    private var pathConfig = PathConfig()

    // MARK: - Path Overrides API

    enum ToolPathKey: String { case xcodeDerivedData, xcodeArchives, simulatorRuntimes, assetsRoot, android, node, docker, homebrew, python, rust, simulatorDevices, simulatorLogs, simulatorCache, simulatorDeviceTypes, simulatorRuntimeAssets, simulatorXcodeDeviceSupport, simulatorXcodeDeviceLogs, simulatorDiskImages }

    func setOverride(_ url: URL, for key: ToolPathKey) {
        pathConfig.overrides[key.rawValue] = url
        clearCache()
    }

    func clearOverride(for key: ToolPathKey) {
        pathConfig.overrides.removeValue(forKey: key.rawValue)
        clearCache()
    }

    func resolvedURL(for key: ToolPathKey) -> URL {
        switch key {
        case .xcodeDerivedData:
            return pathConfig.url(for: key.rawValue, default: pathConfig.derivedData)
        case .xcodeArchives:
            return pathConfig.url(for: key.rawValue, default: pathConfig.archives)
        case .simulatorRuntimes:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorRuntimesRoot)
        case .assetsRoot:
            return pathConfig.url(for: key.rawValue, default: pathConfig.assetsRoot)
        case .simulatorDevices:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorDevices)
        case .simulatorLogs:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorLogs)
        case .simulatorCache:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorCache)
        case .simulatorDeviceTypes:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorDeviceTypes)
        case .simulatorRuntimeAssets:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorRuntimeAssets)
        case .simulatorXcodeDeviceSupport:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorXcodeDeviceSupport)
        case .simulatorXcodeDeviceLogs:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorXcodeDeviceLogs)
        case .simulatorDiskImages:
            return pathConfig.url(for: key.rawValue, default: pathConfig.simulatorDiskImages)
        case .android, .node, .docker, .homebrew, .python, .rust:
            // For non-Xcode tools, provide the override only; callers decide sensible defaults
            return pathConfig.url(for: key.rawValue, default: FileManager.default.homeDirectoryForCurrentUser)
        }
    }

    // MARK: - Well-known paths (with existence checks)

    func derivedDataDirectory() -> URL? {
        let url = resolvedURL(for: .xcodeDerivedData)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func archivesDirectory() -> URL? {
        let url = resolvedURL(for: .xcodeArchives)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func simulatorRuntimesDirectory() -> URL? {
        let url = resolvedURL(for: .simulatorRuntimes)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func systemAssetsDirectory() -> URL? {
        let url = resolvedURL(for: .assetsRoot)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    
    private var cachedResult: ScanResult?
    private let fileHelper = FileSystemHelper()
    
    // MARK: - Initialization
    
    init() { }
    
    /// Lazily construct detectors on first use to avoid calling any main-actor isolated initializers from a synchronous context
    private func ensureDetectorsInitialized() async {
        if detectors.isEmpty {
            async let myartifacts: [ArtifactDetector] =  [
                XcodeArtifactDetector(),
                SimulatorArtifactDetector(),
                AndroidArtifactDetector(),
                NodeJSArtifactDetector(),
                DockerArtifactDetector(),
                HomebrewArtifactDetector(),
                PythonArtifactDetector(),
                VenvArtifactDetector(),
                RustArtifactDetector(),
                LLMArtifactDetector()
            ]

            await self.detectors = myartifacts
        }
    }
    
    // MARK: - Scanning
    
    /// Scan all installed developer tools
    /// - Parameter progress: Callback for reporting progress (0.0 to 1.0) and current tool name
    /// - Returns: Scan result with all detected artifacts grouped by tool
    func scanAll(progress: @Sendable @escaping (Double, String) async -> Void) async throws -> ScanResult {
        await ensureDetectorsInitialized()
        
        var allToolSummaries: [ToolArtifactSummary] = []
        
        let totalDetectors = detectors.count
        let progressCounter = MonotonicProgress()
        
        // Each detector owns a fixed slice of the [0, 1] range by index. The
        // shared counter keeps the global bar monotonic, and skipped detectors
        // complete their slice immediately so the bar cannot stall on them.
        await progress(0.0, "Scanning developer tools...")
        
        var detectorErrors: [String] = []

        do {
            try await withThrowingTaskGroup(of: DetectorOutcome.self) { group in
                for (index, detector) in detectors.enumerated() {
                    let tool = detector.tool
                    let toolName = await tool.displayName
                    let sliceStart = Double(index) / Double(totalDetectors)
                    let sliceWidth = 1.0 / Double(totalDetectors)

                    // Run the install check and detection inside the task so even
                    // subprocess-backed checks overlap across tools.
                    group.addTask {
                        do {
                            try Task.checkCancellation()

                            let isInstalled = await detector.isToolInstalled()

                            scanLog.debug(
                                "Checking \(toolName, privacy: .public): installed=\(isInstalled, privacy: .public)"
                            )

                            guard isInstalled else {
                                let emitted = await progressCounter.emit(sliceStart + sliceWidth)
                                await progress(emitted, "Skipping \(toolName) (not installed)")
                                return DetectorOutcome()
                            }

                            let artifacts = try await detector.detect { subProgress, subMessage in
                                let emitted = await progressCounter.emit(sliceStart + subProgress * sliceWidth)
                                await progress(emitted, "\(toolName): \(subMessage)")
                            }

                            if !artifacts.isEmpty {
                                scanLog.info(
                                    "Found \(artifacts.count, privacy: .public) artifacts for \(toolName, privacy: .public)"
                                )
                                let summary = await ToolArtifactSummary(
                                    tool: tool,
                                    artifacts: artifacts
                                )
                                return DetectorOutcome(summary: summary)
                            } else {
                                scanLog.info("No artifacts found for \(toolName, privacy: .public)")
                                return DetectorOutcome()
                            }
                        } catch let cancellation as CancellationError {
                            // Propagate cancellation so the group aborts instead of
                            // committing a partial scan as a success.
                            throw cancellation
                        } catch {
                            // Log error but continue with other detectors; surface
                            // it in the result so the UI is not silently partial.
                            let failure = error.localizedDescription
                            scanLog.error(
                                "Error \(toolName, privacy: .public): \(failure, privacy: .public)"
                            )
                            let errorMessage = "\(toolName): \(failure)"
                            return DetectorOutcome(error: errorMessage)
                        }
                    }
                }

                for try await outcome in group {
                    if let summary = outcome.summary {
                        allToolSummaries.append(summary)
                        let completedName = await summary.tool.displayName
                        scanLog.info("Completed \(completedName, privacy: .public)")
                    }
                    if let error = outcome.error {
                        detectorErrors.append(error)
                    }
                }
            }
        } catch {
            scanLog.error("Scan aborted: \(error.localizedDescription, privacy: .public)")
            throw error
        }
        
        // El módulo "Limpiador de simuladores" entra a la lista de objetos
        // como los demás herramientas (sin artefactos propios).
        let cleanerSummary = await ToolArtifactSummary(tool: .simulatorCleaner, artifacts: [])
        allToolSummaries.append(cleanerSummary)

        // Calculate totals
        let totalSize = allToolSummaries.reduce(0) { $0 + $1.totalSize }
        let totalSafeToDelete = allToolSummaries.reduce(0) { $0 + $1.safeToDeleteSize }
        
        // Deterministic order: size descending, ties broken by tool rawValue so
        // task-completion order can never leak into the UI list.
        let result = ScanResult(
            toolSummaries: allToolSummaries.sorted {
                if $0.totalSize != $1.totalSize {
                    return $0.totalSize > $1.totalSize
                }
                return $0.tool.rawValue < $1.tool.rawValue
            },
            totalSize: totalSize,
            totalSafeToDelete: totalSafeToDelete,
            scanDate: Date(),
            detectorErrors: detectorErrors
        )
        
        cachedResult = result
        await progress(1.0, "Scan completed")
        
        return result
    }
    
    /// Scan a specific tool
    /// - Parameters:
    ///   - tool: The tool to scan
    ///   - progress: Progress callback
    /// - Returns: Tool summary for the specified tool
    func scanTool(_ tool: DeveloperTool, progress: @Sendable @escaping (Double, String) async -> Void) async throws -> ToolArtifactSummary? {
        await ensureDetectorsInitialized()
        
        guard let detector = detectors.first(where: { $0.tool == tool }) else {
            return nil
        }
        
        let isInstalled = await detector.isToolInstalled()
        guard isInstalled else {
            await progress(1.0, "\(tool.displayName) is not installed")
            return nil
        }
        
        let artifacts = try await detector.detect(progress: progress)
        
        guard !artifacts.isEmpty else {
            return nil
        }
        
        return await ToolArtifactSummary(tool: tool, artifacts: artifacts)
    }
    
    // MARK: - Cache Management
    
    func getCachedResult() -> ScanResult? {
        cachedResult
    }
    
    func clearCache() {
        cachedResult = nil
    }
    
    // MARK: - Deletion Operations
    
    /// Delete an artifact safely
    /// - Parameter artifact: The artifact to delete
    /// - Returns: Success status and optional error message
    ///
    /// Simulator device data (`CoreSimulator/Devices/<UDID>`) is NEVER removed
    /// with FileManager: it goes through `xcrun simctl delete <UDID>` (repo
    /// rule: simulator deletion only via simctl; the cleaner spec's only
    /// FileManager exception is the caches folder). This also covers a booted
    /// simulator, whose data folder must not be pulled out from under a running
    /// device.
    func deleteArtifact(_ artifact: DeveloperArtifact) async -> (success: Bool, error: String?) {
        guard artifact.safeToDelete else {
            return (false, "Artifact is marked as unsafe to delete")
        }

        var failures: [String] = []

        // Simulator device: route through simctl instead of FileManager.
        if let udid = simulatorDeleteUDID(for: artifact) {
            guard let result = await fileHelper.runProcess(
                launchPath: "/usr/bin/xcrun",
                arguments: ["simctl", "delete", udid]
            ), result.exitCode == 0 else {
                return (false, "Could not delete simulator device \(udid) with xcrun simctl delete")
            }
            clearCache()
            return (true, nil)
        }

        do {
            for path in artifact.underlyingPaths {
                do {
                    try await fileHelper.delete(at: path)
                } catch {
                    failures.append("\(path.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }

        // Invalidate cache
        clearCache()

        if !failures.isEmpty {
            return (false, "Failed to delete: " + failures.joined(separator: "; "))
        }
        return (true, nil)
    }

    /// UDID of the simulator device behind this artifact, if any.
    /// Prefers the explicit marker set by the cleaner mapping; falls back to
    /// detecting a device data folder under CoreSimulator/Devices/<UDID>.
    nonisolated private func simulatorDeleteUDID(for artifact: DeveloperArtifact) -> String? {
        if let udid = artifact.simulatorDeleteUDID, !udid.isEmpty {
            return udid
        }
        guard let path = artifact.underlyingPaths.first,
              SimulatorCleanerToArtifact.isSimulatorDeviceDataPath(path) else {
            return nil
        }
        let leaf = path.lastPathComponent
        return leaf.isEmpty ? nil : leaf
    }
    
    /// Delete multiple artifacts
    /// - Parameter artifacts: Array of artifacts to delete
    /// - Returns: Number of successfully deleted artifacts and array of errors
    func deleteArtifacts(_ artifacts: [DeveloperArtifact]) async -> (deletedCount: Int, errors: [String]) {
        var deletedCount = 0
        var errors: [String] = []
        
        for artifact in artifacts {
            let result = await deleteArtifact(artifact)
            if result.success {
                deletedCount += 1
            } else if let error = result.error {
                errors.append("\(artifact.artifactType): \(error)")
            }
        }
        
        return (deletedCount, errors)
    }
    
    /// Delete all safe artifacts for a specific tool
    /// - Parameter tool: The tool whose safe artifacts should be deleted
    /// - Returns: Deletion result
    func deleteSafeArtifacts(for tool: DeveloperTool) async -> (deletedCount: Int, reclaimedSize: Int64, errors: [String]) {
        guard let summary = cachedResult?.toolSummaries.first(where: { $0.tool == tool }) else {
            return (0, 0, ["No cached data for \(await tool.displayName)"])
        }
        
        let safeArtifacts = summary.artifacts.filter { $0.safeToDelete }
        let reclaimableSize = safeArtifacts.reduce(0) { $0 + $1.sizeBytes }
        
        let result = await deleteArtifacts(safeArtifacts)
        
        return (result.deletedCount, reclaimableSize, result.errors)
    }
    
    /// Xcode Containers path is intentionally ignored as it is typically empty in sandboxed contexts.
    func xcodeContainersDirectory() -> URL? { return nil }
}

