//
//  ArtifactScanServiceTests.swift
//  FolderSizeVisualizerTests
//
//  Pins the concurrency contract of ArtifactScanService.scanAll: monotonic
//  progress, skip feedback, cancellation propagation, and per-detector error
//  swallowing (Judgment Day ledger JD-20-001..JD-20-004 for PR #20).
//

import XCTest

@testable import FolderSizeVisualizer

/// Minimal detector stub with programmable install state, timing and failure.
private final class FakeDetector: ArtifactDetector {
    let tool: DeveloperTool
    let installed: Bool
    let delayNanoseconds: UInt64
    let subProgressSteps: [Double]
    let failsWithError: Bool
    let artifacts: [DeveloperArtifact]

    nonisolated init(tool: DeveloperTool,
         installed: Bool = true,
         delayNanoseconds: UInt64 = 0,
         subProgressSteps: [Double] = [1.0],
         failsWithError: Bool = false,
         artifacts: [DeveloperArtifact] = []) {
        self.tool = tool
        self.installed = installed
        self.delayNanoseconds = delayNanoseconds
        self.subProgressSteps = subProgressSteps
        self.failsWithError = failsWithError
        self.artifacts = artifacts
    }

    func detect(progress: @Sendable @escaping (Double, String) async -> Void) async throws -> [DeveloperArtifact] {
        if failsWithError {
            throw NSError(domain: "FakeDetector", code: 1)
        }
        for step in subProgressSteps {
            if delayNanoseconds > 0 {
                try await Task.sleep(nanoseconds: delayNanoseconds)
            }
            try Task.checkCancellation()
            await progress(step, "fake step")
        }
        return artifacts
    }

    func isToolInstalled() async -> Bool { installed }
}

/// Collects progress emissions for assertions.
private actor ProgressRecorder {
    private(set) var emissions: [(value: Double, message: String)] = []

    func record(_ value: Double, _ message: String) {
        emissions.append((value, message))
    }
}

final class ArtifactScanServiceTests: XCTestCase {

    nonisolated private func handler(_ recorder: ProgressRecorder) -> @Sendable (Double, String) async -> Void {
        { value, message in await recorder.record(value, message) }
    }

    // JD-20-001: the global bar must never jump backwards, even when a fast
    // high-index detector reports ahead of a slow low-index one.
    func testProgressNeverDecreasesAcrossConcurrentDetectors() async throws {
        let fast = FakeDetector(tool: .xcode,
                                delayNanoseconds: 0,
                                subProgressSteps: [0.1, 0.5, 0.9])
        let slow = FakeDetector(tool: .docker,
                                delayNanoseconds: 30_000_000,
                                subProgressSteps: [0.2, 0.6, 1.0])
        let service = ArtifactScanService(detectors: [fast, slow])
        let recorder = ProgressRecorder()

        _ = try await service.scanAll(progress: handler(recorder))

        let values = await recorder.emissions.map(\.value)
        XCTAssertFalse(values.isEmpty, "no progress emissions recorded")
        for (previous, current) in zip(values, values.dropFirst()) {
            XCTAssertGreaterThanOrEqual(current, previous,
                                        "progress jumped backwards: \(values)")
        }
    }

    // JD-20-001: skipped (not installed) detectors must still emit feedback.
    func testSkippedDetectorEmitsSkipFeedback() async throws {
        let installed = FakeDetector(tool: .xcode)
        let missing = FakeDetector(tool: .nodeJS, installed: false)
        let service = ArtifactScanService(detectors: [installed, missing])
        let recorder = ProgressRecorder()

        _ = try await service.scanAll(progress: handler(recorder))

        let messages = await recorder.emissions.map(\.message)
        XCTAssertTrue(messages.contains { $0.contains("Skipping") },
                      "no skip feedback emitted: \(messages)")
    }

    // JD-20-002: cancelling must abort the scan and never cache a partial result.
    func testCancellationAbortsScanWithoutCachingPartialResult() async throws {
        let slow = FakeDetector(tool: .xcode,
                                delayNanoseconds: 200_000_000,
                                subProgressSteps: [0.1, 0.2, 0.3, 0.4, 0.5])
        let service = ArtifactScanService(detectors: [slow])
        let recorder = ProgressRecorder()

        let scanTask = Task { try await service.scanAll(progress: handler(recorder)) }
        try await Task.sleep(nanoseconds: 50_000_000)
        scanTask.cancel()

        do {
            _ = try await scanTask.value
            XCTFail("expected cancellation to abort the scan")
        } catch is CancellationError {
            // Expected path.
        }

        let cached = await service.getCachedResult()
        XCTAssertNil(cached, "cancelled scan must not cache a partial result")
    }

    // JD-20-006: equal-size summaries keep a deterministic order (size desc,
    // then tool rawValue asc), independent of task-completion order.
    @MainActor
    func testEqualSizeSummariesKeepDeterministicOrder() async throws {
        func fakeArtifact(for tool: DeveloperTool) -> DeveloperArtifact {
            DeveloperArtifact(
                toolName: tool,
                artifactType: "fake",
                sizeBytes: 0,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "none",
                explanationText: "fake",
                underlyingPaths: []
            )
        }

        let docker = FakeDetector(tool: .docker, artifacts: [fakeArtifact(for: .docker)])
        let xcode = FakeDetector(tool: .xcode, artifacts: [fakeArtifact(for: .xcode)])
        let service = ArtifactScanService(detectors: [xcode, docker])
        let recorder = ProgressRecorder()

        let result = try await service.scanAll(progress: handler(recorder))

        XCTAssertEqual(result.toolSummaries.map(\.tool),
                       [.docker, .simulatorCleaner, .xcode],
                       "equal-size summaries must sort deterministically by tool rawValue")
    }

    // JD-20-002: a failing detector must not take the whole scan down.
    func testDetectorErrorIsSwallowedAndScanStillCompletes() async throws {
        let broken = FakeDetector(tool: .xcode, failsWithError: true)
        let healthy = FakeDetector(tool: .docker)
        let service = ArtifactScanService(detectors: [broken, healthy])
        let recorder = ProgressRecorder()

        let result = try await service.scanAll(progress: handler(recorder))

        XCTAssertGreaterThanOrEqual(result.toolSummaries.count, 1)
    }

    // RES-M-001: a failing detector must not only keep the scan alive
    // (JD-20-002); its failure has to remain visible to the UI layer.
    @MainActor
    func testDetectorErrorsAreSurfacedInScanResult() async throws {
        func fakeArtifact(for tool: DeveloperTool) -> DeveloperArtifact {
            DeveloperArtifact(
                toolName: tool,
                artifactType: "fake",
                sizeBytes: 10,
                safeToDelete: true,
                riskLevel: .safe,
                rebuildCostEstimate: "none",
                explanationText: "fake",
                underlyingPaths: []
            )
        }

        let broken = FakeDetector(tool: .xcode, failsWithError: true)
        let docker = FakeDetector(tool: .docker, artifacts: [fakeArtifact(for: .docker)])
        let service = ArtifactScanService(detectors: [broken, docker])
        let recorder = ProgressRecorder()

        let result = try await service.scanAll(progress: handler(recorder))

        XCTAssertEqual(result.detectorErrors.count, 1)
        XCTAssertTrue(
            result.detectorErrors.first?.contains("Xcode") == true,
            "the surfaced error must name the failing tool: \(result.detectorErrors)"
        )
        XCTAssertEqual(result.toolSummaries.map(\.tool), [.docker, .simulatorCleaner])
    }

    @MainActor
    func testHealthyScanSurfacesNoDetectorErrors() async throws {
        let docker = FakeDetector(tool: .docker, artifacts: [])
        let service = ArtifactScanService(detectors: [docker])
        let recorder = ProgressRecorder()

        let result = try await service.scanAll(progress: handler(recorder))

        XCTAssertTrue(result.detectorErrors.isEmpty)
    }
}