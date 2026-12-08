//
//  ArtifactGroupingTests.swift
//  FolderSizeVisualizerTests
//
//  T3 + T5 (S13): el agrupador de artefactos de simuladores.
//  Test-first: este archivo define el contrato; la implementación va en
//  ArtifactGrouping.swift.
//

import XCTest

@testable import FolderSizeVisualizer

final class ArtifactGroupingTests: XCTestCase {

    /// Construye un artefacto de simuladores con el artifactType dado.
    private func simArtifact(_ type: String, size: Int64 = 10) -> DeveloperArtifact {
        DeveloperArtifact(
            toolName: .iosSimulator,
            artifactType: type,
            sizeBytes: size,
            safeToDelete: type == "Simulator Caches",
            riskLevel: .safe,
            rebuildCostEstimate: "x",
            explanationText: "",
            underlyingPaths: [],
            recommendation: .optional
        )
    }

    func testGroupOrderDevicesRuntimesCachesData() {
        let artifacts = [
            simArtifact("Simulator Caches"),       // caches
            simArtifact("Simulator Device"),       // devices
            simArtifact("Device Data (no device)"), // dataWithoutDevice
            simArtifact("Unavailable Device"),     // devices (orphan)
            simArtifact("Simulator Runtime"),      // runtimes
        ]
        let groups = ArtifactGrouping.simulatorArtifactGroups(artifacts: artifacts)
        XCTAssertEqual(groups.map(\.title), ["Devices", "Runtimes", "Caches", "Data without device"])
    }

    func testDevicesGroupContainsOrphanAndAvailable() {
        let artifacts = [simArtifact("Simulator Device"), simArtifact("Unavailable Device")]
        let groups = ArtifactGrouping.simulatorArtifactGroups(artifacts: artifacts)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.title, "Devices")
        XCTAssertEqual(groups.first?.artifacts.count, 2)
    }

    func testEmptyGroupsAreFiltered() {
        // Solo hay datos sin dispositivo -> un único grupo.
        let artifacts = [simArtifact("Device Data (no device)")]
        let groups = ArtifactGrouping.simulatorArtifactGroups(artifacts: artifacts)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.title, "Data without device")
        XCTAssertEqual(groups.first?.artifacts.first?.artifactType, "Device Data (no device)")
    }

    func testGroupKeyMapsArtifactType() {
        XCTAssertEqual(ArtifactGrouping.groupKey(for: simArtifact("Simulator Device")), "devices")
        XCTAssertEqual(ArtifactGrouping.groupKey(for: simArtifact("Unavailable Device")), "devices")
        XCTAssertEqual(ArtifactGrouping.groupKey(for: simArtifact("Simulator Runtime")), "runtimes")
        XCTAssertEqual(ArtifactGrouping.groupKey(for: simArtifact("Simulator Caches")), "caches")
        XCTAssertEqual(ArtifactGrouping.groupKey(for: simArtifact("Device Data (no device)")), "dataWithoutDevice")
        XCTAssertEqual(ArtifactGrouping.groupKey(for: simArtifact("Some Other Tool")), "other")
    }
}
