//
//  SafetyAssessment.swift
//  FolderSizeVisualizer
//
//  Assesses whether simulator artifacts can be safely deleted
//  without affecting current Xcode operations

import Foundation

// MARK: - Safety Assessment Service
struct SafetyAssessment {
    
    static func assess(artifact: IOSSimulatorArtifact) async -> (isSafe: Bool, isRunning: Bool, message: String) {
        guard let artifactType = artifact.artifactType else {
            return (true, false, "Unknown artifact type")
        }
        
        switch artifactType {
        case .coreSimulatorVolume, .deviceTypeProfile:
            // Volume and device type profiles are generally safe to delete
            // Only unsafe if currently assigned to a running simulator
            let isRunning = artifact.isCurrentlyRunning
            let message = isRunning 
                ? "⚠️ Currently running - deleting may break active devices"
                : "✓ Safe to delete"
            
            return (isSafe: !isRunning, isRunning: isRunning, message: message)
            
        case .simulatorLogs:
            // Logs are safe to delete
            return (true, false, "✓ Safe to delete")
            
        case .deviceSupport:
            // Device support can be reused
            return (true, false, "✓ Safe to delete (can be recreated)")
        }
    }
}

// MARK: - Rebuild Cost Calculator
struct RebuildCostCalculator {
    
    /// Estimates time to rebuild a simulator from an artifact
    /// - Parameter artifact: The detected artifact
    /// - Returns: Rebuild cost in minutes
    static func calculateRebuildCost(for artifact: IOSSimulatorArtifact) -> Int {
        // Default estimate for standard device types
        return 2  // ~2 minutes for most devices
        
        // More detailed cost calculation could be:
        // - iOS 14+ device types: 1 minute
        // - iOS 20+ device types: 3 minutes  
        // - Custom device types: 5 minutes
        // - Based on device complexity (screen density, features)
    }
    
    /// Returns formatted rebuild time string
    static func formatRebuildTime(_ minutes: Int) -> String {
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
