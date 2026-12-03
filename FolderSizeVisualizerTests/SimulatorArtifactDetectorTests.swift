//
//  SimulatorArtifactDetectorTests.swift
//  FolderSizeVisualizerTests
//

import Foundation
import Testing

@testable import FolderSizeVisualizer

@Suite("SimulatorArtifactDetector Unit Tests", .serialized)
@MainActor
struct SimulatorArtifactDetectorTests {

    private let knownUDID = "11111111-1111-1111-1111-111111111111"
    private let orphanedUDID = "22222222-2222-2222-2222-222222222222"

    // MARK: - Orphaned volume classification

    @Test("orphanedVolumeNames keeps only unknown UUID volumes")
    func orphanedVolumeNamesKeepsOnlyUnknownUUIDVolumes() {
        let names = [knownUDID, orphanedUDID, "not-a-uuid", "33333333-3333-3333-3333-333333333333"]
        let result = SimulatorArtifactDetector.orphanedVolumeNames(names, knownUDIDs: Set([knownUDID]))

        #expect(result == [orphanedUDID, "33333333-3333-3333-3333-333333333333"])
    }

    @Test("orphanedVolumeNames returns empty for empty input")
    func orphanedVolumeNamesEmptyInput() {
        #expect(SimulatorArtifactDetector.orphanedVolumeNames([], knownUDIDs: []).isEmpty)
    }

    @Test("orphanedVolumeNames ignores non-UUID entries even when unknown")
    func orphanedVolumeNamesIgnoresNonUUIDEntries() {
        let result = SimulatorArtifactDetector.orphanedVolumeNames(
            ["scratch", "temp", "11111111-1111-1111-1111-111111111111"],
            knownUDIDs: []
        )
        #expect(result == ["11111111-1111-1111-1111-111111111111"])
    }

    @Test("isUDID accepts valid UUIDs (case-insensitive)")
    func isUDIDAcceptsValidUUIDs() {
        #expect(SimulatorArtifactDetector.isUDID(knownUDID))
        #expect(SimulatorArtifactDetector.isUDID(knownUDID.lowercased()))
    }

    @Test("isUDID rejects non-UUID names")
    func isUDIDRejectsNonUUIDNames() {
        #expect(!SimulatorArtifactDetector.isUDID("not-a-uuid"))
        #expect(!SimulatorArtifactDetector.isUDID(""))
        #expect(!SimulatorArtifactDetector.isUDID("11111111"))
        #expect(!SimulatorArtifactDetector.isUDID("11111111-1111-1111-1111-1111111111"))
    }

    // MARK: - Orphaned volume detection (temp directory)

    private func makeVolume(name: String, inside volumesPath: URL) throws -> URL {
        let dir = volumesPath.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data([0, 1, 2, 3]).write(to: dir.appendingPathComponent("somefile.bin"))
        return dir
    }

    @Test("detects orphaned volumes and skips known devices")
    func detectsOrphanedVolumesAndSkipsKnownDevices() async throws {
        let volumesPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("sim-volumes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: volumesPath, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: volumesPath) }

        _ = try makeVolume(name: knownUDID, inside: volumesPath)
        let orphanedDir = try makeVolume(name: orphanedUDID, inside: volumesPath)
        let cacheDir = try makeVolume(name: "scratch", inside: volumesPath)

        let devices = [
            SimulatorDevice(
                udid: knownUDID,
                name: "iPhone 15",
                state: "unavailable",
                runtime: "iOS 17.5",
                dataPath: nil,
                lastBootedAt: nil,
                isAvailable: true
            )
        ]

        let detector = SimulatorArtifactDetector()
        let artifacts = try await detector.detectOrphanedSimulatorVolumes(
            devices: devices,
            volumesPath: volumesPath
        )

        #expect(artifacts.count == 2)
        let orphaned = try #require(artifacts.first { $0.artifactType == "Orphaned Simulator Volume" })
        #expect(orphaned.toolName == .iosSimulator)
        #expect(orphaned.safeToDelete)
        #expect(orphaned.riskLevel == .safe)
        #expect(orphaned.sizeBytes > 0)
        #expect(orphaned.underlyingPaths.map(\.standardizedFileURL) == [orphanedDir.standardizedFileURL])

        let cache = try #require(artifacts.first { $0.artifactType == "Simulator Caches" })
        #expect(cache.underlyingPaths.map(\.standardizedFileURL) == [cacheDir.standardizedFileURL])
    }

    @Test("returns empty when volumes directory does not exist")
    func returnsEmptyWhenVolumesDirectoryMissing() async throws {
        let volumesPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("does-not-exist-\(UUID().uuidString)")

        let detector = SimulatorArtifactDetector()
        let artifacts = try await detector.detectOrphanedSimulatorVolumes(devices: [], volumesPath: volumesPath)

        #expect(artifacts.isEmpty)
    }
}
