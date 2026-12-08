//
//  SimulatorCleanerModels.swift
//  FolderSizeVisualizer
//

import Foundation

// MARK: - Device types

enum SimulatorDeviceType: String, Codable, CaseIterable {
    case iphone, ipad, watch, tv, vision

    /// Etiqueta en inglés para mensajes de UI.
    nonisolated var displayLabel: String {
        switch self {
        case .iphone: return "iPhone"
        case .ipad: return "iPad"
        case .watch: return "Apple Watch"
        case .tv: return "Apple TV"
        case .vision: return "Vision"
        }
    }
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

/// Plataforma de un runtime de simulador. La regla "runtime viejo" de la spec
/// ("no es el más reciente de su plataforma") se aplica DENTRO de la plataforma:
/// el runtime más nuevo de watchOS no es "viejo" solo porque exista iOS 18.2.
nonisolated enum SimulatorRuntimePlatform: String, Sendable, CaseIterable {
    case ios, watchOS, tvOS, visionOS, unknown

    /// Deriva la plataforma del identificador de runtime de `simctl`
    /// (p. ej. `com.apple.CoreSimulator.SimRuntime.iOS-18-2` → `.ios`).
    nonisolated static func derive(from identifier: String) -> SimulatorRuntimePlatform {
        if identifier.contains("watchOS") { return .watchOS }
        if identifier.contains("tvOS") { return .tvOS }
        if identifier.contains("visionOS") { return .visionOS }
        if identifier.contains(".iOS") { return .ios }
        return .unknown
    }
}

/// Runtime según la spec (entidad "Runtime").
struct CleanerRuntime: Identifiable, Sendable {
    let id: String
    let name: String // "iOS 18.2"
    let version: String?
    let isAvailable: Bool
    let sizeBytes: Int64?
    /// Plataforma del runtime; se deriva del identificador. "Nuevo" se
    /// determina solo contra runtimes de la misma plataforma.
    let platform: SimulatorRuntimePlatform

    nonisolated init(
        id: String,
        name: String,
        version: String?,
        isAvailable: Bool,
        sizeBytes: Int64?,
        platform: SimulatorRuntimePlatform? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.isAvailable = isAvailable
        self.sizeBytes = sizeBytes
        self.platform = platform ?? SimulatorRuntimePlatform.derive(from: id)
    }
}

// MARK: - Version comparison (single source of truth)

/// Comparación de versiones puras compartida por la agrupación del Limpiador
/// (B) y el mapeo a artefactos (A): un runtime es "el más reciente" si ningún
/// otro runtime de su misma PLATAFORMA tiene versión mayor (spec: "no es el
/// más reciente de su plataforma").
nonisolated enum SimulatorRuntimeVersion {
    /// `true` si `runtime` es el más reciente entre los runtimes de su plataforma.
    nonisolated static func isNewest(
        runtime: CleanerRuntime,
        among runtimes: [CleanerRuntime]
    ) -> Bool {
        let current = components(of: runtime.version)
        return !runtimes.contains { other in
            other.id != runtime.id
                && other.platform == runtime.platform
                && isNewer(other.version, current)
        }
    }

    /// Componentes numéricos de una versión tipo "18.2".
    private nonisolated static func components(of version: String?) -> [Int] {
        guard let version else { return [] }
        return version.split(separator: ".").compactMap { Int($0) }
    }

    /// `true` si la versión `a` es más nueva que los componentes `b`.
    private nonisolated static func isNewer(_ a: String?, _ b: [Int]) -> Bool {
        let aComponents = components(of: a)
        guard !aComponents.isEmpty else { return false }
        var index = 0
        while index < aComponents.count && index < b.count {
            if aComponents[index] != b[index] { return aComponents[index] > b[index] }
            index += 1
        }
        return aComponents.count > b.count
    }
}

// MARK: - Cleanup elements

enum CleanupElementKind: String {
    case device
    case runtime
    case cache
    /// Carpeta de datos sin dispositivo en CoreSimulator/Devices. NO es un
    /// UDID: debe distinguirse de `.device` para que nunca contamine las
    /// selecciones de dispositivos (se borra su carpeta exacta, no `simctl delete`).
    case data
}

enum CleanupRecommendation: String, Codable {
    case recommended
    case optional
    case none

    /// Etiqueta concisa mostrada en el detalle del artefacto.
    var displayText: String {
        switch self {
        case .recommended:
            return "Recommended to clean"
        case .optional:
            return "Optional — remove it if you want to free space"
        case .none:
            return "Not recommended — review before removing"
        }
    }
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
    /// UDID del dispositivo al que pertenece este elemento (solo `kind == .device`).
    /// Permite conservar el dispositivo correcto al aplicar
    /// "Keep one per device type".
    let deviceUDID: String?

    init(
        id: String,
        kind: CleanupElementKind,
        name: String,
        bytes: Int64?,
        reason: String?,
        recommendation: CleanupRecommendation,
        isSelected: Bool,
        isBlocked: Bool,
        deviceUDID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.bytes = bytes
        self.reason = reason
        self.recommendation = recommendation
        self.isSelected = isSelected
        self.isBlocked = isBlocked
        self.deviceUDID = deviceUDID
    }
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

// MARK: - Cancelación

/// Flag de cancelación seguro entre hilos (VM en `@MainActor` ↔ actor de borrado).
/// Lo usa el criterio "cancelar en Progreso": el servicio lo verifica entre
/// operaciones, nunca a la mitad de una.
nonisolated final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = false
    nonisolated var value: Bool {
        lock.lock(); defer { lock.unlock() }; return storage
    }
    nonisolated func set(_ newValue: Bool) {
        lock.lock(); storage = newValue; lock.unlock()
    }
}

// MARK: - Consulta de escaneo

extension Array where Element == CleanupElement {
    /// La spec dice que el escaneo termina en "No hay simuladores sobrantes"
    /// cuando no hay nada que limpiar: ningún huérfano, ningún dato sin
    /// dispositivo, ningún runtime viejo ni la caché. Los dispositivos
    /// disponibles tienen recomendación `.none` y NO cuentan como sobrantes.
    var hasCleanableContent: Bool {
        contains { $0.recommendation != .none }
    }
}
