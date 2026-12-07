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

        // Runtimes viejos: runtime que no es el más reciente de su plataforma -> "Optional".
        for runtime in runtimes where !isNewestRuntime(of: runtime, among: runtimes) {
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

// MARK: - Helpers

/// Indica si `runtime` es el más reciente entre los runtimes dados.
private func isNewestRuntime(of runtime: CleanerRuntime, among runtimes: [CleanerRuntime]) -> Bool {
    let current = versionComponents(of: runtime.version)
    return !runtimes.contains { other in
        other.id != runtime.id && versionIsNewer(other.version, current)
    }
}

/// Extrae los componentes numéricos de una versión tipo "18.2".
private func versionComponents(of version: String?) -> [Int] {
    guard let version else { return [] }
    return version.split(separator: ".").compactMap { Int($0) }
}

/// `true` si la versión `a` es más nueva que `b`.
private func versionIsNewer(_ a: String?, _ b: [Int]) -> Bool {
    let aComponents = versionComponents(of: a)
    guard !aComponents.isEmpty else { return false }
    var index = 0
    while index < aComponents.count && index < b.count {
        if aComponents[index] != b[index] { return aComponents[index] > b[index] }
        index += 1
    }
    return aComponents.count > b.count
}

// MARK: - Datos sin dispositivo

/// Crea un elemento de limpieza por cada carpeta que no corresponde a ningún dispositivo.
enum SimulatorCleanerDataWithoutDevice {
    static func elements(from urls: [URL]) -> [CleanupElement] {
        urls.map { url in
            CleanupElement(
                id: "data-\(url.lastPathComponent)",
                kind: .device,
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
