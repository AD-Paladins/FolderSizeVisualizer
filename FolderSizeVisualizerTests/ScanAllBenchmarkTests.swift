//
//  ScanAllBenchmarkTests.swift
//  FolderSizeVisualizerTests
//
//  Benchmark for `ArtifactScanService.scanAll()` (T1): the helper below is
//  `@MainActor`, wraps the `scanAll` call with `Date()` timestamps, and
//  reports the total elapsed time plus per-detector elapsed time in ms.
//

import Foundation
import Testing

@testable import FolderSizeVisualizer

// MARK: - Progress recorder

private actor ScanProgressRecorder {
    struct Entry: Sendable {
        let date: Date
        let message: String
    }

    private(set) var entries: [Entry] = []

    func record(_ entry: Entry) {
        entries.append(entry)
    }

    func recordedEntries() -> [Entry] {
        entries
    }
}

// MARK: - Benchmark model

struct ScanEvent {
    let date: Date
    let tool: String?
}

struct ScanAllBenchmarkReport {
    let totalMs: Double
    let perDetectorMs: [String: Double]
}

@Suite("ScanAll Benchmark")
struct ScanAllBenchmarkTests {

    // MARK: - Helpers

    /// @MainActor helper (T1): cronetee `Date()` around `scanAll` and
    /// derives per-detector and total elapsed times in ms.
    @MainActor
    private func benchmarkScanAll(service: ArtifactScanService) async -> ScanAllBenchmarkReport {
        let recorder = ScanProgressRecorder()
        let start = Date()
        do {
            _ = try await service.scanAll(progress: { _, message in
                await recorder.record(.init(date: Date(), message: message))
            })
        } catch {
            // Benchmark tolerates thrown errors from scanAll.
        }
        let end = Date()

        let entries = await recorder.recordedEntries()
        let events = topLevelEvents(from: entries)

        var perDetectorMs: [String: Double] = [:]
        for (index, event) in events.enumerated() {
            guard let tool = event.tool else { continue }
            let endDate: Date
            if index + 1 < events.count {
                endDate = events[index + 1].date
            } else if let last = entries.last {
                endDate = last.date
            } else {
                endDate = event.date
            }
            perDetectorMs[tool] = endDate.timeIntervalSince(event.date) * 1000
        }

        return ScanAllBenchmarkReport(
            totalMs: end.timeIntervalSince(start) * 1000,
            perDetectorMs: perDetectorMs
        )
    }

    /// Extracts top-level progress events from the recorded messages:
    /// "Scanning X...", "Skipping X (not installed)", "Error scanning X"
    /// and "Scan completed". Sub-messages ("X: ...") are ignored.
    private func topLevelEvents(from entries: [ScanProgressRecorder.Entry]) -> [ScanEvent] {
        var events: [ScanEvent] = []
        for entry in entries {
            let message = entry.message
            if message == "Scan completed" {
                events.append(ScanEvent(date: entry.date, tool: nil))
            } else if message.hasPrefix("Scanning "), message.hasSuffix("...") {
                let tool = String(message.dropFirst("Scanning ".count).dropLast("...".count))
                events.append(ScanEvent(date: entry.date, tool: tool))
            } else if message.hasPrefix("Skipping "), message.hasSuffix(" (not installed)") {
                let tool = String(message.dropFirst("Skipping ".count).dropLast(" (not installed)".count))
                events.append(ScanEvent(date: entry.date, tool: tool))
            } else if message.hasPrefix("Error scanning ") {
                events.append(ScanEvent(date: entry.date, tool: nil))
            }
        }
        return events
    }

    // MARK: - Test

    @Test("scanAll reports total and per-detector elapsed time in ms")
    func scanAllReportsTotalAndPerDetectorTimingInMs() async {
        let service = ArtifactScanService()
        let report = await benchmarkScanAll(service: service)

        var lines = ["[BENCHMARK] scanAll", "  total: \(String(format: "%.1f", report.totalMs)) ms"]
        for tool in report.perDetectorMs.keys.sorted() {
            lines.append("  \(tool): \(String(format: "%.1f", report.perDetectorMs[tool] ?? 0)) ms")
        }
        print(lines.joined(separator: "\n"))

        #expect(report.totalMs >= 0)
        #expect(!report.perDetectorMs.isEmpty)
    }
}
