//
//  SimulatorCleanerSelection.swift
//  FolderSizeVisualizer
//

import Foundation

enum SimulatorCleanerSelection {

    /// Marca como seleccionadas solo las filas con recomendación "Recomendado borrar".
    static func applyRecommendedMarks(_ elements: [CleanupElement]) -> [CleanupElement] {
        return selectWhere(elements) { $0.recommendation == .recommended }
    }

    /// "Keep one per device type":
    /// marca todo lo demás, excepto el dispositivo conservado de cada tipo
    /// (1 iPhone, 1 iPad, 1 Apple Watch, …) y los runtimes que esos
    /// dispositivos necesitan.
    static func applyKeepOnePerDeviceType(
        _ elements: [CleanupElement],
        devices: [CleanerDevice],
        runtimes: [CleanerRuntime]
    ) -> [CleanupElement] {
        let conserved = conservedElementIDs(devices: devices, runtimes: runtimes)
        return selectWhere(elements) { !conserved.contains($0.id) }
    }

    /// Total de bytes de los elementos seleccionados (lo que se liberará).
    static func totalSelectedBytes(_ elements: [CleanupElement]) -> Int64 {
        return elements.filter(\.isSelected).reduce(0) { $0 + ($1.bytes ?? 0) }
    }

    /// Indica si hay alguna fila seleccionada.
    static func hasSelection(_ elements: [CleanupElement]) -> Bool {
        return elements.contains { $0.isSelected }
    }

    // MARK: - Helpers

    /// Devuelve una copia de `elements` con `isSelected` según la cláusula `keep`.
    private static func selectWhere(_ elements: [CleanupElement], keep: (CleanupElement) -> Bool) -> [CleanupElement] {
        return elements.map { element -> CleanupElement in
            var copy = element
            copy.isSelected = keep(element)
            return copy
        }
    }

    /// IDs de elementos que se conservan (no se marcan) al usar
    /// "Keep one per device type": el dispositivo conservado de cada tipo
    /// (el disponible de mayor tamaño) y los runtimes que esos dispositivos
    /// necesitan (misma versión).
    private static func conservedElementIDs(devices: [CleanerDevice], runtimes: [CleanerRuntime]) -> Set<String> {
        var ids: Set<String> = []
        let kept = keptDevices(devices)
        for device in kept {
            ids.insert("device-\(device.udid)")
        }
        for device in kept {
            if let osVersion = device.osVersion {
                for runtime in runtimes where runtime.version == osVersion {
                    ids.insert("runtime-\(runtime.id)")
                }
            }
        }
        return ids
    }

    /// Dispositivos conservados: el disponible de mayor tamaño de cada tipo
    /// presente (iPhone, iPad, Apple Watch, Apple TV, Vision); el primero si
    /// hay empate de tamaño.
    nonisolated private static func keptDevices(_ devices: [CleanerDevice]) -> [CleanerDevice] {
        let available = devices.filter { $0.isAvailable }
        return SimulatorDeviceType.allCases.compactMap { type in
            available
                .filter { $0.type == type }
                .max { ($0.sizeBytes ?? 0) < ($1.sizeBytes ?? 0) }
        }
    }

    /// UDIDs conservados (el disponible de mayor tamaño de cada tipo). Lo usa
    /// también la lista de artefactos (A) para marcar como "recommended"
    /// solo los dispositivos que NO se conservan.
    nonisolated static func keptDeviceUDIDs(_ devices: [CleanerDevice]) -> Set<String> {
        Set(keptDevices(devices).map(\.udid))
    }
}
