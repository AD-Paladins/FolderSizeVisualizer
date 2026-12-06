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

    /// "Conservar solo 1 iPhone y 1 iPad":
    /// marca todo lo demás, excepto el iPhone y el iPad conservados
    /// y los runtimes que esos dos dispositivos necesitan.
    static func applyConservarSolo1iPhoneY1ipad(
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
    /// "Conservar solo 1 iPhone y 1 iPad":
    /// el iPhone y el iPad conservados (el de mayor tamaño) y
    /// los runtimes que esos dispositivos necesitan (misma versión de iOS).
    private static func conservedElementIDs(devices: [CleanerDevice], runtimes: [CleanerRuntime]) -> Set<String> {
        var ids: Set<String> = []
        for device in largestAvailableDevices(devices) {
            ids.insert("device-\(device.udid)")
        }
        for device in largestAvailableDevices(devices) {
            if let osVersion = device.osVersion {
                for runtime in runtimes where runtime.version == osVersion {
                    ids.insert("runtime-\(runtime.id)")
                }
            }
        }
        return ids
    }

    /// Los dispositivos conservados: el iPhone disponible con mayor tamaño,
    /// y el iPad disponible con mayor tamaño (el primero si hay empate).
    private static func largestAvailableDevices(_ devices: [CleanerDevice]) -> [CleanerDevice] {
        let largestIPhone = devices
            .filter { $0.type == .iphone && $0.isAvailable }
            .max { ($0.sizeBytes ?? 0) < ($1.sizeBytes ?? 0) }
        let largestIPad = devices
            .filter { $0.type == .ipad && $0.isAvailable }
            .max { ($0.sizeBytes ?? 0) < ($1.sizeBytes ?? 0) }
        return [largestIPhone, largestIPad].compactMap { $0 }
    }
}
