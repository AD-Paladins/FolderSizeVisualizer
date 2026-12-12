//
//  SimulatorCleanerSizeMeasurement.swift
//  FolderSizeVisualizer
//

import Foundation

enum SimulatorCleanerSizeMeasurement {

    /// Parsea la salida de `du -sk`: la primera línea tiene el tamaño en KB.
    static func sizeBytes(from duOutput: Data) -> Int64? {
        guard let firstLine = String(data: duOutput, encoding: .utf8)?.split(separator: "\t").first,
              let kb = Int64(firstLine) else { return nil }
        return kb * 1024
    }

    /// Mide el tamaño de un directorio con `du -sk`.
    /// El resultado viene en KB: se multiplica por 1024 para obtener bytes.
    static func sizeBytes(ofDirectory url: URL) async throws -> Int64? {
        guard let result = await FileSystemHelper().runProcess(launchPath: "/usr/bin/du", arguments: ["-sk", url.path]),
              let data = result.output else { return nil }
        return sizeBytes(from: data)
    }

    /// Tamaño de un dispositivo: `du -sk` sobre la carpeta `~/Library/Developer/CoreSimulator/Devices/<UDID>`.
    static func deviceSize(udid: String) async throws -> Int64? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices")
            .appendingPathComponent(udid)
        return try await sizeBytes(ofDirectory: url)
    }

    /// Tamaño de la caché de simuladores: `du -sk` sobre `~/Library/Developer/CoreSimulator/Caches`.
    static func cacheSize() async throws -> Int64? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Caches")
        return try await sizeBytes(ofDirectory: url)
    }

    /// Mide los tamaños de todos los dispositivos (rellenando `sizeBytes` donde falte).
    static func withDeviceSizes(_ devices: [CleanerDevice]) async throws -> [CleanerDevice] {
        var result: [CleanerDevice] = []
        for device in devices {
            var measured = device
            if measured.sizeBytes == nil, let size = try? await deviceSize(udid: device.udid) {
                measured = CleanerDevice(
                    udid: device.udid,
                    name: device.name,
                    type: device.type,
                    osVersion: device.osVersion,
                    state: device.state,
                    isAvailable: device.isAvailable,
                    availabilityError: device.availabilityError,
                    sizeBytes: size
                )
            }
            result.append(measured)
        }
        return result
    }

    /// Mide la caché y rellena `bytes` del elemento de caché si faltaba.
    static func withCacheSize(_ element: CleanupElement?) async throws -> CleanupElement? {
        guard let element = element else { return nil }
        if element.bytes == nil, let size = try? await cacheSize() {
            return CleanupElement(
                id: element.id,
                kind: element.kind,
                name: element.name,
                bytes: size,
                reason: element.reason,
                recommendation: element.recommendation,
                isSelected: element.isSelected,
                isBlocked: element.isBlocked
            )
        }
        return element
    }
}
