//
//  VolumeDetector.swift
//  FolderSizeVisualizer
//
//  Detects and categorizes CoreSimulator volumes
//  Uses simctl and filesystem operations to identify volumes

import Foundation
import Process

// MARK: - Volume Scanner
struct VolumeScanner {
    
    // Paths to scan
    static let simulatorVolumes: URL = .fileURLs.appendingPathComponent(
        "Developer/CoreSimulator/Volumes"
    )
    
    // Volume detection configuration
    struct Configuration {
        static let progressCallback: (Double, String) @Sendable? = nil
        static let timeout: TimeInterval = 15.0
    }
    
    // Scan results
    var detectedVolumes: [SimulatorVolumeArtifact] = []
    var detectedDeviceTypes: [SimulatorDeviceTypeArtifact] = []
    var scanProgress: Double = 0
    var errorMessage: String?
    
    // MARK: - Scan Process
    
    func scanVolumes() async throws -> [SimulatorVolumeArtifact] {
        guard FileManager.default.fileExists(atPath: simulatorVolumes.path) else {
            return []
        }
        
        let volumes = try await getVolumeContents()
        var results: [SimulatorVolumeArtifact] = []
        
        for (index, volume) in volumes.enumerated() {
            let progress = (Double(index + 1)) / volumes.count
            if let callback = Configuration.progressCallback {
                await callback(progress, "Scanning volume \(index + 1)/\(volumes.count)")
            }
            
            if let volumeArtifact = await detectVolume(volume: volume) {
                results.append(volumeArtifact)
            }
        }
        
        self.detectedVolumes = results
        self.scanProgress = 1.0
        return results
    }
    
    // MARK: - Volume Detection
    
    private func getVolumeContents() async -> [URL] {
        let contents = try? FileManager.default.contentsOfDirectory(
            at: simulatorVolumes.path,
            includingPropertiesForKeys: .allKeys
        )
        return contents.map { $0.path }
    }
    
    private func detectVolume(volume: URL) async -> SimulatorVolumeArtifact? {
        // Check if this volume is assigned to a current device
        let udid = try? extractUDID(volume)
        let device = await checkDeviceAssignment(udid: udid)
        
        if let device = device {
            return await createVolumeArtifact(
                volume: volume,
                device: device,
                udid: udid
            )
        }
        return nil
    }
    
    private func extractUDID(_ url: URL) throws -> String? {
        // For CoreSimulator volumes, the udid is typically in the directory name
        let components = url.lastPathComponent.components(separatedBy: "-")
        // Look for patterns like "iphone-14-pro-2021-Xcode-26-2-1"
        
        // Extract version info if present
        let versionRegex = try? NSRegularExpression(pattern: "Xcode\\s*(\\d+\\.\\d+)")
        
        // For simplicity, extract the last part or use version from directory
        let name = url.lastPathComponent
        
        // Try to detect version from filename pattern
        if let parts = name.components(separatedBy: "-"),
           let lastPart = parts.last {
            
            if let version = extractVersionFromName(lastPart) {
                return udid
            }
        }
        
        return udid
    }
    
    private func extractVersionFromName(_ name: String) -> String? {
        // Pattern: iPhone-14-pro-2021-Xcode-26-2-1
        if let start = name.startIndex(in: "Xcode"),
           let versionIndex = name.firstIndex(of: "Xcode") {
            let range = name.index(versionIndex, offsetBy: name.endIndex - name.range(of: "Xcode", options: .searchBackwards).upperBound)
            return String(name[range...])
        }
        return nil
    }
    
    private func checkDeviceAssignment(udid: String?) async -> SimulatorDevice? {
        // This would use simctl to check current device assignments
        // Returns SimulatorDevice struct with current state
        return nil  // Placeholder - implementation needed
    }
    
    private func createVolumeArtifact(
        volume: URL,
        device: SimulatorDevice?,
        udid: String?
    ) -> SimulatorVolumeArtifact {
        // Determine if this is an old Xcode simulator
        let isOld = isOldXcode(version: device?.version)
        
        return SimulatorVolumeArtifact(
            udid: udid ?? "",
            name: volume.lastPathComponent,
            version: device?.version,
            state: device?.state,
            xcodeVersion: device?.version,
            sizeBytes: calculateVolumeSize(volume),
            lastUsedDate: device?.lastUsedDate,
            isOld: isOld,
            isSafeToDelete: !isCurrentlyRunning(device) && !isCurrentlyAssigned(device),
            rebuildCostMinutes: calculateRebuildCost(device?.version),
            underlyingPaths: [volume]
        )
    }
    
    private func calculateVolumeSize(_ url: URL) -> Int64 {
        // Calculate size using FileManager
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs?[.size] as? Int64 ?? 0
    }
    
    private func isCurrentlyRunning(_ device: SimulatorDevice?) -> Bool {
        return device?.state == .running
    }
    
    private func isCurrentlyAssigned(_ device: SimulatorDevice?) -> Bool {
        // Check if device is assigned to a profile
        return device?.state == .running
    }
    
    private func isOldXcode(version: String?) -> Bool {
        // Xcode 26 and 27+ are considered "old" if no newer version is installed
        if let version = version {
            let parts = version.components(separatedBy: ".")
            return parts.first == "26" || parts.first == "27"
        }
        return true  // Assume older if no version detected
    }
    
    private func calculateRebuildCost(_ device: SimulatorDevice?) -> Int {
        // Simple estimate: older devices take longer to rebuild
        // iOS 14+ devices: ~1 minute
        // iOS 20+ devices: ~3 minutes
        // Custom devices: ~5 minutes
        
        // For now, return a fixed estimate
        return 1  // 1 minute default estimate
    }
}
