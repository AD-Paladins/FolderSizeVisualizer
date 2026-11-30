//
//  SimulatorVolumeArtifact.swift
//  FolderSizeVisualizer
//
//  Specialized artifact type for CoreSimulator volumes
//  Contains device-specific metadata for volume detection

import Foundation

// MARK: - Device State
enum SimulatorDeviceState: String, CaseIterable {
    case poweredOff = "Powered Off"
    case booting = "Boot"
    case bootingDone = "Boot Done"
    case running = "Running"
    case suspended = "Suspended"
}

// MARK: - Simulator Volume Artifact
struct SimulatorVolumeArtifact: Codable, Sendable, Identifiable {
    let id = UUID()
    
    // Device info
    var udid: String
    var name: String
    var version: String  // e.g., "Xcode 26.2.1"
    var state: SimulatorDeviceState
    
    // Version detection
    var xcodeVersion: String?
    var isOld: Bool  // true if from Xcode 26/27+ and previously active
    
    // Size and timing
    var sizeBytes: Int64
    var lastUsedDate: Date?
    
    // Safety metadata
    var isSafeToDelete: Bool
    var isCurrentlyRunning: Bool
    
    // Rebuild cost (in minutes)
    var rebuildCostMinutes: Int
    
    // Paths
    var underlyingPaths: [URL]
    
    init(udid: String, name: String, version: String,
         state: SimulatorDeviceState = .poweredOff,
         xcodeVersion: String? = nil,
         sizeBytes: Int64 = 0,
         lastUsedDate: Date? = nil,
         isOld: Bool = false,
         isSafeToDelete: Bool = true,
         isCurrentlyRunning: Bool = false,
         rebuildCostMinutes: Int = 0,
         underlyingPaths: [URL] = []) {
        self.udid = udid
        self.name = name
        self.version = version
        self.state = state
        self.xcodeVersion = xcodeVersion
        self.sizeBytes = sizeBytes
        self.lastUsedDate = lastUsedDate
        self.isOld = isOld
        self.isSafeToDelete = isSafeToDelete
        self.isCurrentlyRunning = isCurrentlyRunning
        self.rebuildCostMinutes = rebuildCostMinutes
        self.underlyingPaths = underlyingPaths
    }
    
    var displayName: String {
        if let xcodeVersion = version {
            return "\(name) (Xcode \(xcodeVersion))"
        }
        return name
    }
}
