//
//  SimulatorCleanerModels.swift
//  FolderSizeVisualizer
//

import Foundation

// MARK: - Device types

enum SimulatorDeviceType: String, Codable, CaseIterable {
    case iphone, ipad, watch, tv, vision
}

/// Dispositivo según la spec (entidad "Dispositivo").
struct CleanerDevice: Identifiable, Sendable {
    let udid: String
    let name: String
    let type: SimulatorDeviceType
    let osVersion: String?
    let state: String // "booted" / "off"
    let isAvailable: Bool
    let availabilityError: String?
    let sizeBytes: Int64?

    var id: String { udid }

    /// Huérfano: el dispositivo no está disponible.
    var isOrphan: Bool { !isAvailable }
}

/// Runtime según la spec (entidad "Runtime").
struct CleanerRuntime: Identifiable, Sendable {
    let id: String
    let name: String // "iOS 18.2"
    let version: String?
    let isAvailable: Bool
    let sizeBytes: Int64?
}

// MARK: - Cleanup elements

enum CleanupElementKind: String {
    case device
    case runtime
    case cache
}

enum CleanupRecommendation: String {
    case recommended
    case optional
    case none
}

/// Elemento de limpieza según la spec.
struct CleanupElement: Identifiable, Sendable {
    let id: String
    let kind: CleanupElementKind
    let name: String
    let bytes: Int64?
    let reason: String?
    let recommendation: CleanupRecommendation
    var isSelected: Bool
    var isBlocked: Bool
}

/// Plan de limpieza según la spec.
struct CleanupPlan: Sendable {
    let elements: [CleanupElement]
    let preservedDeviceUDIDs: [String]

    var totalBytesToRelease: Int64 {
        elements.filter(\.isSelected).reduce(0) { $0 + ($1.bytes ?? 0) }
    }
}

// MARK: - Scan result

/// Resultado del escaneo del módulo.
struct CleanerScan: Sendable {
    let devices: [CleanerDevice]
    let runtimes: [CleanerRuntime]
    let cacheElement: CleanupElement?
    let dataWithoutDeviceElements: [CleanupElement]
    let freeDiskBytes: Int64?
}
