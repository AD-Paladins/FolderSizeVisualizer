//
//  SimulatorArtifactDetector.swift
//  FolderSizeVisualizer
//
//  Detects iOS Simulator artifacts with runtime-aware management
//

import Foundation

// MARK: - Simulator Runtime Info

struct SimulatorRuntime: Codable, Sendable {
    let identifier: String
    let version: String
    let name: String
    let isAvailable: Bool

    var displayName: String {
        "\(name) \(version)"
    }
}

// MARK: - Simulator Device Info

struct SimulatorDevice: Codable, Sendable {
    let udid: String
    let name: String
    let state: String
    let runtime: String
    let dataPath: URL?
    let lastBootedAt: Date?
    let isAvailable: Bool

    var isRunning: Bool {
        state.lowercased() == "booted"
    }
}

// MARK: - Simulator Artifact Detector

actor SimulatorArtifactDetector: ArtifactDetector {
    nonisolated let tool: DeveloperTool = .iosSimulator
    private let fileHelper = FileSystemHelper()

    func detect(progress: @Sendable @escaping (Double, String) async -> Void) async throws -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []

        // Step 1: Parse simulator data using simctl
        await progress(0.1, "Reading simulator configuration...")
        let devices = await parseSimulatorDevices()
        let runtimes = await parseSimulatorRuntimes()

        // Step 2: Detect individual simulator devices
        await progress(0.3, "Analyzing simulator devices...")
        let deviceArtifacts = await detectSimulatorDevices(devices: devices, runtimes: runtimes)
        artifacts.append(contentsOf: deviceArtifacts)

        // Step 3: Detect unavailable devices (safe to delete)
        await progress(0.45, "Checking unavailable devices...")
        let unavailableArtifacts = await detectUnavailableDevices(devices: devices)
        artifacts.append(contentsOf: unavailableArtifacts)

        // Step 4: Detect simulator logs, runtimes, caches and related artifacts
        await progress(0.65, "Scanning simulator caches...")
        let cacheArtifacts = await detectSimulatorCachesAndRelated()
        artifacts.append(contentsOf: cacheArtifacts)

        // Step 5: Detect orphaned simulator volumes (old Xcode)
        await progress(0.8, "Checking orphaned simulator volumes...")
        let orphanedArtifacts = await detectOrphanedSimulatorVolumes(
            devices: devices,
            volumesPath: await DeveloperPaths.simulatorVolumes
        )
        artifacts.append(contentsOf: orphanedArtifacts)

        await progress(1.0, "Completed simulator scan")

        return artifacts
    }

    func isToolInstalled() async -> Bool {
        let path = await DeveloperPaths.simulatorDevices
        let exists = await fileHelper.exists(at: path)
        print("  🔍 Simulator path check: \(path.path) - exists: \(exists)")
        return exists
    }

    // MARK: - Parse Simulator Data

    private func parseSimulatorDevices() async -> [SimulatorDevice] {
        guard let result = await fileHelper.runProcess(
            launchPath: "/usr/bin/xcrun",
            arguments: ["simctl", "list", "devices", "-j"]
        ), let data = result.output else {
            return []
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devicesDict = json["devices"] as? [String: [[String: Any]]] else {
            return []
        }

        var devices: [SimulatorDevice] = []

        for (runtime, deviceList) in devicesDict {
            for deviceData in deviceList {
                guard let udid = deviceData["udid"] as? String,
                      let name = deviceData["name"] as? String,
                      let state = deviceData["state"] as? String else {
                    continue
                }

                let dataPathString = deviceData["dataPath"] as? String
                let dataPath = dataPathString.map { URL(fileURLWithPath: $0) }
                let isAvailable = deviceData["isAvailable"] as? Bool ?? true

                let device = SimulatorDevice(
                    udid: udid,
                    name: name,
                    state: state,
                    runtime: runtime,
                    dataPath: dataPath,
                    lastBootedAt: nil,
                    isAvailable: isAvailable
                )

                devices.append(device)
            }
        }

        return devices
    }

    private func parseSimulatorRuntimes() async -> [SimulatorRuntime] {
        guard let result = await fileHelper.runProcess(
            launchPath: "/usr/bin/xcrun",
            arguments: ["simctl", "list", "runtimes", "-j"]
        ), let data = result.output else {
            return []
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimesList = json["runtimes"] as? [[String: Any]] else {
            return []
        }

        var runtimes: [SimulatorRuntime] = []

        for runtimeData in runtimesList {
            guard let identifier = runtimeData["identifier"] as? String,
                  let version = runtimeData["version"] as? String,
                  let name = runtimeData["name"] as? String else {
                continue
            }

            let isAvailable = runtimeData["isAvailable"] as? Bool ?? true

            let runtime = SimulatorRuntime(
                identifier: identifier,
                version: version,
                name: name,
                isAvailable: isAvailable
            )

            runtimes.append(runtime)
        }

        return runtimes
    }

    // MARK: - Device Detection

    private func detectSimulatorDevices(devices: [SimulatorDevice], runtimes: [SimulatorRuntime]) async -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []

        for device in devices {
            guard let dataPath = device.dataPath,
                  await fileHelper.exists(at: dataPath) else {
                continue
            }

            let size = await fileHelper.directorySize(at: dataPath)
            let lastUsed = await fileHelper.lastAccessDate(at: dataPath)

            let runtimeName = await runtimes.first(where: { device.runtime.contains($0.identifier) })?.displayName ?? device.runtime

            let safeToDelete = await !device.isRunning && device.isAvailable
            let riskLevel: ArtifactRiskLevel = await device.isRunning ? .unsafe : .safe

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Simulator Device",
                sizeBytes: size,
                safeToDelete: safeToDelete,
                riskLevel: riskLevel,
                rebuildCostEstimate: device.isRunning ? "Cannot delete while running" : "Recreate in seconds",
                lastUsedDate: lastUsed,
                explanationText: "\(device.name) (\(runtimeName)). Contains app data, settings, and files for this simulator. \(device.isRunning ? "Currently running - cannot delete." : "Safe to delete - recreate anytime.")",
                underlyingPaths: [dataPath]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }

    // MARK: - Unavailable Devices Detection

    private func detectUnavailableDevices(devices: [SimulatorDevice]) async -> [DeveloperArtifact] {
        let unavailableDevices = devices.filter { !$0.isAvailable }
        var artifacts: [DeveloperArtifact] = []

        for device in unavailableDevices {
            guard let dataPath = device.dataPath,
                  await fileHelper.exists(at: dataPath) else {
                continue
            }

            let size = await fileHelper.directorySize(at: dataPath)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Unavailable Device",
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "No rebuild needed",
                lastUsedDate: nil,
                explanationText: "\(device.name) is unavailable (runtime not installed or incompatible). Safe to delete.",
                underlyingPaths: [dataPath]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }

    // MARK: - Cache & Related Detection

    private func detectSimulatorCachesAndRelated() async -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []

        // 1. Simulator logs
        let logArtifacts = await detectSimulatorLogs()
        artifacts.append(contentsOf: logArtifacts)

        // 2. System simulator runtimes/assets (large - several GB)
        let runtimeArtifacts = await detectSystemSimulatorRuntimes()
        artifacts.append(contentsOf: runtimeArtifacts)

        // 3. Device types profiles
        let deviceTypeArtifacts = await detectSimulatorDeviceTypes()
        artifacts.append(contentsOf: deviceTypeArtifacts)

        // 4. CoreSimulator caches (user + system level)
        let cacheArtifacts = await detectCoreSimulatorCaches()
        artifacts.append(contentsOf: cacheArtifacts)

        // 5. Xcode iOS DeviceSupport and Device Logs
        let deviceSupportArtifacts = await detectXcodeDeviceSupport()
        artifacts.append(contentsOf: deviceSupportArtifacts)

        return artifacts
    }

    // MARK: - Log Detection

    private func detectSimulatorLogs() async -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []
        let logRoot = await DeveloperPaths.simulatorLogs

        guard await fileHelper.exists(at: logRoot) else {
            return []
        }

        let fm = FileManager.default
        guard let logContents = try? fm.contentsOfDirectory(at: logRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }

        for logDir in logContents {
            let size = await fileHelper.directorySize(at: logDir)
            let lastUsed = await fileHelper.lastAccessDate(at: logDir)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Simulator Logs",
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "Auto-regenerated as needed",
                lastUsedDate: lastUsed,
                explanationText: "Simulator logs for \(logDir.lastPathComponent). Safe to delete - auto-regenerated.",
                underlyingPaths: [logDir]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }

    // MARK: - System Runtimes Detection

    private func detectSystemSimulatorRuntimes() async -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []
        let runtimesPath = await DeveloperPaths.simulatorRuntimeAssets

        guard await fileHelper.exists(at: runtimesPath) else {
            return []
        }

        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: runtimesPath, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }

        for content in contents {
            let size = await fileHelper.directorySize(at: content)
            let lastUsed = await fileHelper.lastAccessDate(at: content)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Simulator Runtime",
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "Auto-downloaded when needed",
                lastUsedDate: lastUsed,
                explanationText: "iOS Simulator runtime image at \(content.lastPathComponent). Contains the runtime for testing. Safe to delete - automatically re-downloaded when needed.",
                underlyingPaths: [content]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }

    // MARK: - Device Types Detection

    private func detectSimulatorDeviceTypes() async -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []
        let deviceTypesPath = await DeveloperPaths.simulatorDeviceTypes

        guard await fileHelper.exists(at: deviceTypesPath) else {
            return []
        }

        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: deviceTypesPath, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }

        for content in contents {
            let size = await fileHelper.directorySize(at: content)
            let lastUsed = await fileHelper.lastAccessDate(at: content)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Simulator Device Type",
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "Auto-regenerated",
                lastUsedDate: lastUsed,
                explanationText: "Device type profile at \(content.lastPathComponent). Used for simulator device definitions. Safe to delete - auto-regenerated.",
                underlyingPaths: [content]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }

    // MARK: - CoreSimulator Caches Detection

    private func detectCoreSimulatorCaches() async -> [DeveloperArtifact] {
        let cachePath = await DeveloperPaths.simulatorCache

        guard await fileHelper.exists(at: cachePath) else {
            return []
        }

        let size = await fileHelper.directorySize(at: cachePath)
        let lastUsed = await fileHelper.lastAccessDate(at: cachePath)

        let artifact = await DeveloperArtifact(
            toolName: .iosSimulator,
            artifactType: "Simulator Caches",
            sizeBytes: size,
            safeToDelete: true,
            riskLevel: .safe,
            rebuildCostEstimate: "Auto-regenerated as needed",
            lastUsedDate: lastUsed,
            explanationText: "CoreSimulator caches at \(cachePath.path). Temporary files and caches used by the iOS Simulator. Safe to delete - auto-regenerated.",
            underlyingPaths: [cachePath]
        )

        return [artifact]
    }

    // MARK: - Orphaned Volume Detection

    /// Volume directory names that look like a device UDID (UUID) but do not
    /// match any device known to simctl. After an Xcode upgrade, old simulator
    /// volumes are left behind in CoreSimulator/Volumes and are no longer
    /// reported by simctl, so they are orphaned.
    nonisolated static func orphanedVolumeNames(_ volumeNames: [String], knownUDIDs: Set<String>) -> [String] {
        volumeNames.filter { Self.isUDID($0) && !knownUDIDs.contains($0) }
    }

    /// Returns true when the string parses as a UUID (the format used for
    /// simulator device UDIDs).
    nonisolated static func isUDID(_ name: String) -> Bool {
        UUID(uuidString: name) != nil
    }

    /// Detects simulator volumes that are no longer listed by simctl. After an
    /// Xcode upgrade these volumes remain on disk, are inaccessible from
    /// Xcode and are never self-cleaned.
    func detectOrphanedSimulatorVolumes(
        devices: [SimulatorDevice],
        volumesPath: URL
    ) async -> [DeveloperArtifact] {
        guard await fileHelper.exists(at: volumesPath) else {
            return []
        }

        let fm = FileManager.default
        guard let volumeContents = try? fm.contentsOfDirectory(
            at: volumesPath,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let knownUDIDs = Set(devices.map(\.udid))
        let orphanedNames = Self.orphanedVolumeNames(
            volumeContents.map(\.lastPathComponent),
            knownUDIDs: knownUDIDs
        )

        var artifacts: [DeveloperArtifact] = []

        for name in orphanedNames {
            guard let volumeDir = volumeContents.first(where: { $0.lastPathComponent == name }) else {
                continue
            }

            let size = await fileHelper.directorySize(at: volumeDir)
            let lastUsed = await fileHelper.lastAccessDate(at: volumeDir)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Orphaned Simulator Volume",
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "Recreate in seconds",
                lastUsedDate: lastUsed,
                explanationText: "Simulator volume not listed by simctl. Left behind by an older Xcode version and no longer accessible from Xcode. Safe to delete - data cannot be recovered in Xcode.",
                underlyingPaths: [volumeDir]
            )

            artifacts.append(artifact)
        }

        // Non-UDID entries are not device volumes; report them as caches so
        // nothing in the directory is silently ignored.
        for volumeDir in volumeContents
            .filter { !Self.isUDID($0.lastPathComponent) } {
            let size = await fileHelper.directorySize(at: volumeDir)
            let lastUsed = await fileHelper.lastAccessDate(at: volumeDir)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: "Simulator Caches",
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "Auto-regenerated as needed",
                lastUsedDate: lastUsed,
                explanationText: "CoreSimulator content at \(volumeDir.path). Temporary files used by the iOS Simulator. Safe to delete - auto-regenerated.",
                underlyingPaths: [volumeDir]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }

    // MARK: - Xcode Device Support & Logs Detection

    private func detectXcodeDeviceSupport() async -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []

        let supportPaths: [(URL, String, String)] = [
            (await DeveloperPaths.simulatorXcodeDeviceSupport, "iOS DeviceSupport", "Device support files for physical iOS devices. Safe to delete - regenerated when device reconnects."),
            (await DeveloperPaths.simulatorXcodeDeviceLogs, "iOS Device Logs", "Logs collected from physical iOS devices. Safe to delete.")
        ]

        for (path, type, explanation) in supportPaths {
            guard await fileHelper.exists(at: path) else {
                continue
            }

            let size = await fileHelper.directorySize(at: path)
            let lastUsed = await fileHelper.lastAccessDate(at: path)

            let artifact = await DeveloperArtifact(
                toolName: .iosSimulator,
                artifactType: type,
                sizeBytes: size,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "Auto-regenerated as needed",
                lastUsedDate: lastUsed,
                explanationText: explanation,
                underlyingPaths: [path]
            )

            artifacts.append(artifact)
        }

        return artifacts
    }
}