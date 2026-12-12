//
//  DiskFreeSpace.swift
//  FolderSizeVisualizer
//

import Foundation
import Darwin

nonisolated enum DiskFreeSpace {
    /// Devuelve los bytes disponibles en el volume raíz.
    ///
    /// Nota: la spec menciona la API de volumen de macOS
    /// `volumeAvailableCapacityForImportantUsage` (propiedad de `URLResourceValues`,
    /// declarada en el interface de Foundation:
    /// .../MacOSX.sdk/System/Library/Frameworks/Foundation.framework/Versions/C/Modules/Foundation.swiftmodule/arm64e-apple-macos.swiftinterface).
    /// El cálculo por `statfs` es el fallback cuando esa API no está disponible.
    static func availableBytes() -> Int64? {
        var statfsBuffer = statfs()
        guard statfs("/", &statfsBuffer) == 0 else { return nil }
        return Int64(statfsBuffer.f_bavail) * Int64(statfsBuffer.f_bsize)
    }
}
