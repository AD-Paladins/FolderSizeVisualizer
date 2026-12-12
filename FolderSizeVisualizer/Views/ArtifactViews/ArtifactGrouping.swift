//
//  ArtifactGrouping.swift
//  FolderSizeVisualizer
//
//  T3 (S13): agrupa los artefactos de la herramienta `.iosSimulator` como en B
//  (devices / runtimes / caches / dataWithoutDevice). Cada grupo tiene un
//  encabezado y usa el diseño existente `ArtifactCard`.
//
//  Funciones puras y nonisolated: la vista las llama y los tests las verifican.
//

import Foundation

/// Grupo de artefactos con un encabezado compartido en la lista de la herramienta.
nonisolated struct ArtifactGroup: Identifiable, Hashable {
    let id: String
    let title: String
    let artifacts: [DeveloperArtifact]
}

enum ArtifactGrouping {

    /// Clave de grupo según el `artifactType` del artefacto.
    /// Los dispositivos huérfanos (`Unavailable Device`) y disponibles
    /// (`Simulator Device`) compinen el grupo `devices`.
    nonisolated static func groupKey(for artifact: DeveloperArtifact) -> String {
        switch artifact.artifactType {
        case "Simulator Device", "Unavailable Device": return "devices"
        case "Simulator Runtime": return "runtimes"
        case "Simulator Caches": return "caches"
        case "Device Data (no device)": return "dataWithoutDevice"
        default: return "other"
        }
    }

    /// Agrupa los artefactos de simuladores en el orden devices / runtimes /
    /// caches / dataWithoutDevice. Los grupos vacíos no se incluyen.
    nonisolated static func simulatorArtifactGroups(artifacts: [DeveloperArtifact]) -> [ArtifactGroup] {
        let order: [(key: String, title: String)] = [
            ("devices", "Devices"),
            ("runtimes", "Runtimes"),
            ("caches", "Caches"),
            ("dataWithoutDevice", "Data without device"),
        ]
        return order.compactMap { key, title in
            let groupArtifacts = artifacts.filter { groupKey(for: $0) == key }
            return groupArtifacts.isEmpty ? nil : ArtifactGroup(id: key, title: title, artifacts: groupArtifacts)
        }
    }
}
