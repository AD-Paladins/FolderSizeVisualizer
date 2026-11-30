//
//  IOSimulatorScanner.swift
//  FolderSizeVisualizer
//
//  Main scanner for iOS Simulator artifacts
//  Provides comprehensive detection and analysis

import Foundation
import SwiftUI
import AsyncFlow

// MARK: - iOS Simulator Scanner Service
class IOSimulatorScanner: ObservableObject {
    
    @Published var detectedArtifacts: [IOSSimulatorArtifact] = []
    @Published var isScanning = false
    @Published var errorMessage: String?
    @Published var scanProgress: Double = 0
    
    private let volumeScanner: VolumeScanner
    private let safetyAssessment = SafetyAssessment()
    
    init() {
        self.volumeScanner = VolumeScanner()
    }
    
    // MARK: - Public Methods
    
    func scanSimulators() async throws {
        isScanning = true
        scanProgress = 0
        detectedArtifacts = []
        errorMessage = nil
        
        await withCheckedContinuation { continuation in
            // Initialize progress callback
            VolumeScanner.Configuration.progressCallback = { value, _ in
                await MainActor.run {
                    self.scanProgress = value
                }
            }
            
            do {
                await volumeScanner.scanVolumes()
                
                // Process detected volumes
                await processDetectedVolumes()
                
                // Assessment complete
                self.isScanning = false
                continuation.resume()
                
            } catch {
                self.errorMessage = "Scan failed: \(error.localizedDescription)"
                self.isScanning = false
                continuation.resume()
            }
        }
    }
    
    // MARK: - Internal Processing
    
    private func processDetectedVolumes() async {
        for volume in volumeScanner.detectedVolumes {
            // Calculate rebuild cost
            if let xcodeVersion = volume.xcodeVersion {
                volume.rebuildCostMinutes = 2  // Default estimate
            }
            
            // Safety assessment
            let result = await safetyAssessment.assess(artifact: IOSSimulatorArtifact(
                artifactType: .coreSimulatorVolume,
                udid: volume.udid,
                name: volume.name,
                version: volume.version,
                state: volume.state,
                sizeBytes: volume.sizeBytes,
                lastUsedDate: volume.lastUsedDate,
                isOld: volume.isOld,
                isSafeToDelete: volume.isSafeToDelete,
                isCurrentlyRunning: volume.isCurrentlyRunning,
                rebuildCostMinutes: volume.rebuildCostMinutes,
                underlyingPaths: volume.underlyingPaths
            ))
            
            // Create final artifact with assessment results
            let artifact = IOSSimulatorArtifact(
                artifactType: .coreSimulatorVolume,
                udid: volume.udid,
                name: volume.name,
                version: volume.version,
                state: volume.state,
                sizeBytes: volume.sizeBytes,
                lastUsedDate: volume.lastUsedDate,
                xcodeVersion: volume.xcodeVersion,
                isOld: volume.isOld,
                isSafeToDelete: result.isSafe,
                isCurrentlyRunning: result.isRunning,
                rebuildCostMinutes: volume.rebuildCostMinutes,
                underlyingPaths: volume.underlyingPaths
            )
            
            detectedArtifacts.append(artifact)
        }
    }
    
    // MARK: - Utility Methods
    
    static func formatSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        return formatter.string(fromByteCount: bytes, countStyle: .file)
    }
    
    static func formatTime(_ minutes: Int) -> String {
        switch minutes {
        case 1:
            return "1 minute"
        case 2...5:
            return "\(minutes) minutes"
        case 6...10:
            return "Up to 10 minutes"
        default:
            return "Several minutes"
        }
    }
}
