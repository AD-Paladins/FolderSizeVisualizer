//
//  SimulatorCleanerGrouping.swift
//  FolderSizeVisualizer
//

import Foundation

// MARK: - CleanerScan → elementos de limpieza

extension CleanerScan {
    /// Construye los elementos de limpieza a partir del escaneo,
    /// aplicando los motivos y recomendaciones de la spec.
    func toCleanupElements() -> [CleanupElement] {
        var elements: [CleanupElement] = []

        // Huérfanos -> "Recommended to delete".
        for device in devices where device.isOrphan {
            elements.append(CleanupElement(
                id: "device-\(device.udid)",
                kind: .device,
                name: device.name,
                bytes: device.sizeBytes,
                reason: "Unused: Xcode no longer recognizes it",
                recommendation: .recommended,
                isSelected: false,
                isBlocked: false,
                deviceUDID: device.udid
            ))
        }

        // Datos sin dispositivo: tratan como huérfanos ("Recomendado borrar").
        elements.append(contentsOf: dataWithoutDeviceElements)

        // Runtimes viejos: runtime que no es el más reciente de SU PLATAFORMA
        // -> "Optional". La comparación vive en un solo lugar:
        // SimulatorRuntimeVersion.isNewest.
        for runtime in runtimes where !SimulatorRuntimeVersion.isNewest(runtime: runtime, among: runtimes) {
            elements.append(CleanupElement(
                id: "runtime-\(runtime.id)",
                kind: .runtime,
                name: runtime.name,
                bytes: runtime.sizeBytes,
                reason: "Not the latest version for its platform",
                recommendation: .optional,
                isSelected: false,
                isBlocked: false
            ))
        }

        // Disponibles -> sin etiqueta (la regla de conservación vive en
        // SimulatorCleanerSelection, no en el escaneo).
        for device in devices where !device.isOrphan {
            elements.append(CleanupElement(
                id: "device-\(device.udid)",
                kind: .device,
                name: device.name,
                bytes: device.sizeBytes,
                reason: nil,
                recommendation: .none,
                isSelected: false,
                isBlocked: false,
                deviceUDID: device.udid
            ))
        }

        // Caché de simuladores: "Opcional", se regenera sola.
        if let cache = cacheElement {
            elements.append(cache)
        }

        return elements
    }
}

// MARK: - Datos sin dispositivo

/// Crea un elemento de limpieza por cada carpeta que no corresponde a ningún dispositivo.
/// El `kind` es `.data` (no `.device`): su id `data-<folder>` NO es un UDID y
/// no debe fluir hacia las selecciones de dispositivos.
enum SimulatorCleanerDataWithoutDevice {
    static func elements(from urls: [URL]) -> [CleanupElement] {
        urls.map { url in
            CleanupElement(
                id: "data-\(url.lastPathComponent)",
                kind: .data,
                name: url.lastPathComponent.isEmpty ? "Folder without UDID" : url.lastPathComponent,
                bytes: nil,
                reason: "Does not belong to any simulator",
                recommendation: .recommended,
                isSelected: false,
                isBlocked: false
            )
        }
    }
}
