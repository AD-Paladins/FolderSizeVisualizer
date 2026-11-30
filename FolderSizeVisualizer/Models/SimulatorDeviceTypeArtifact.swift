//
//  SimulatorDeviceTypeArtifact.swift
//  FolderSizeVisualizer
//
//  Specialized artifact type for CoreSimulator device type profiles
//  Contains profile definition metadata

import Foundation

// MARK: - Simulator Device Type Artifact
struct SimulatorDeviceTypeArtifact: Codable, Sendable, Identifiable {
    let id = UUID()
    
    var deviceTypeName: String
    var version: String  // e.g., "Xcode 26.2.1"
    var sizeBytes: Int64
    var lastUsedDate: Date?
    
    var isSafeToDelete: Bool
    var isCurrentlyUsed: Bool
    var underlyingPaths: [URL]
    
    init(deviceTypeName: String, version: String,
         sizeBytes: Int64,
         lastUsedDate: Date? = nil,
         isSafeToDelete: Bool = true,
         isCurrentlyUsed: Bool = false,
         underlyingPaths: [URL] = []) {
        self.deviceTypeName = deviceTypeName
        self.version = version
        self.sizeBytes = sizeBytes
        self.lastUsedDate = lastUsedDate
        self.isSafeToDelete = isSafeToDelete
        self.isCurrentlyUsed = isCurrentlyUsed
        self.underlyingPaths = underlyingPaths
    }
    
    var displayName: String {
        return "\(deviceTypeName) (Xcode \(version))"
    }
}
