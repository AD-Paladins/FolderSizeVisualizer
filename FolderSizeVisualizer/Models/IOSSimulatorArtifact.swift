//
//  IOSSimulatorArtifact.swift
//  FolderSizeVisualizer
//
//  Artifact model for iOS Simulator Scanner
//  Represents detected simulator artifacts with metadata

import Foundation

// MARK: - Artifact Type
enum ArtifactType: String, CaseIterable {
    case coreSimulatorVolume = "Core Sim Volume"
    case deviceTypeProfile = "Device Type Profile"
    case simulatorLogs = "Simulator Logs"
    case deviceSupport = "Device Support"
}

// MARK: - Base Artifact Model
struct IOSSimulatorArtifact: Identifiable, Codable, Sendable {
    let id = UUID()
    let artifactType: ArtifactType
    
    // Device info (for volumes)
    var udid: String?
    var name: String?
    var version: String?  // e.g., "Xcode 26.2.1"
    
    // State and metadata
    var state: String?  // "booted", "poweredOff", etc.
    var lastUsedDate: Date?
    
    // Size
    var sizeBytes: Int64
    
    // Xcode version detection
    var xcodeVersion: String?
    var isOld: Bool  // true if from Xcode 26/27+ (previously active)
    
    // Safety metadata
    var isSafeToDelete: Bool
    var isCurrentlyRunning: Bool
    var isAvailable: Bool
    
    // Rebuild cost
    var rebuildCostMinutes: Int
    
    // Paths
    var underlyingPaths: [URL]
    
    init(artifactType: ArtifactType, udid: String? = nil, name: String? = nil,
         version: String? = nil, state: String? = nil, sizeBytes: Int64 = 0,
         lastUsedDate: Date? = nil, xcodeVersion: String? = nil,
         isOld: Bool = false, isSafeToDelete: Bool = true,
         isCurrentlyRunning: Bool = false, rebuildCostMinutes: Int = 0,
         underlyingPaths: [URL] = []) {
        self.artifactType = artifactType
        self.udid = udid
        self.name = name
        self.version = version
        self.state = state
        self.sizeBytes = sizeBytes
        self.lastUsedDate = lastUsedDate
        self.xcodeVersion = xcodeVersion
        self.isOld = isOld
        self.isSafeToDelete = isSafeToDelete
        self.isCurrentlyRunning = isCurrentlyRunning
        self.rebuildCostMinutes = rebuildCostMinutes
        self.underlyingPaths = underlyingPaths
    }
    
    var displayName: String {
        switch artifactType {
        case .coreSimulatorVolume:
            return name ?? "Unknown Volume"
        case .deviceTypeProfile:
            return name ?? "Unknown Device Type"
        case .simulatorLogs:
            return "Simulator Logs"
        case .deviceSupport:
            return "Device Support"
        }
    }
}
