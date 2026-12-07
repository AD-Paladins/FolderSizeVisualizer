//
//  SimulatorCleanerFlowScreens.swift
//  FolderSizeVisualizer
//

import SwiftUI

// MARK: - Contenedor de la flujo

struct SimulatorCleanerFlowView: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        NavigationStack {
            switch viewModel.stage {
            case .scan:
                SimulatorCleanerScanScreen(viewModel: viewModel)
            case .list:
                SimulatorCleanerListScreen(viewModel: viewModel)
            case .conserve:
                SimulatorCleanerConserveScreen(viewModel: viewModel)
            case .review:
                SimulatorCleanerReviewScreen(viewModel: viewModel)
            case .progress:
                SimulatorCleanerProgressScreen(viewModel: viewModel)
            case .result:
                SimulatorCleanerResultScreen(viewModel: viewModel)
            }
        }
        .task {
            viewModel.reset()
        }
    }
}

// MARK: - Escaneo

struct SimulatorCleanerScanScreen: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        VStack(spacing: 16) {
            if viewModel.nothingToClean {
                ContentUnavailableView(
                    "No spare simulators",
                    systemImage: "checkmark.seal",
                    description: Text("Nothing found that could free up space.")
                )
            } else if viewModel.stage == .scan {
                ProgressView()
                Text("Calculating sizes…")
            } else if let message = viewModel.scanErrorMessage {
                ContentUnavailableView(
                    "No data",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
                Button("Retry") {
                    Task {
                        await viewModel.startScan()
                    }
                }
            } else {
                Text("Scan complete")
                Text("\(viewModel.devices.count) devices · \(viewModel.runtimes.count) iOS versions")
                Text("Free space: \(formatBytes(viewModel.freeDiskBytes))")
            }
        }
        .task {
            await viewModel.startScan()
        }
    }
}

// MARK: - Lista

struct SimulatorCleanerListScreen: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        VStack {
            HStack {
                Button("Mark recommended") {
                    viewModel.applyRecommendedMarks()
                }
                Button("Keep one iPhone, one iPad and one Apple Watch") {
                    viewModel.startConserve()
                }
            }
            List(viewModel.elements) { element in
                SimulatorCleanerElementRow(element: element)
                    .onTapGesture {
                        viewModel.toggleElement(element)
                    }
            }
            VStack {
                Text("Will free \(formatGB(viewModel.totalSelectedBytes))")
                if viewModel.hasSelection {
                    Button("Review") {
                        viewModel.startReview()
                    }
                } else {
                    Text("Select something to see how much space is freed")
                }
            }
            .padding()
        }
    }
}

// MARK: - Elegir qué conservar

struct SimulatorCleanerConserveScreen: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        VStack {
            Text("Only available devices, in sections: iPhone, iPad and Apple Watch.")
            Text("One option per section, nothing preselected.")
            Text("The 'Newest' label is a hint.")
            Text("Everything else will be marked for deletion.")
            VStack(alignment: .leading) {
                Text("iPhone")
                ForEach(viewModel.devices.filter({ $0.type == .iphone && $0.isAvailable })) { device in
                    Text(device.name)
                }
            }
            .padding()
            VStack(alignment: .leading) {
                Text("iPad")
                ForEach(viewModel.devices.filter({ $0.type == .ipad && $0.isAvailable })) { device in
                    Text(device.name)
                }
            }
            .padding()
            VStack(alignment: .leading) {
                Text("Apple Watch")
                ForEach(viewModel.devices.filter({ $0.type == .watch && $0.isAvailable })) { device in
                    Text(device.name)
                }
            }
            .padding()
            HStack {
                Button("Keep") {
                    viewModel.confirmConserve()
                }
                Button("Cancel") {
                    viewModel.cancelConserve()
                }
            }
        }
    }
}

// MARK: - Revisión

struct SimulatorCleanerReviewScreen: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        VStack {
            List(viewModel.elements.filter(\.isSelected)) { element in
                SimulatorCleanerElementRow(element: element)
            }
            Button("Start") {
                viewModel.startProgress()
            }
        }
    }
}

// MARK: - Progreso

struct SimulatorCleanerProgressScreen: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        VStack {
            List(viewModel.progressSteps) { step in
                HStack {
                    Image(systemName: stepIcon(step.status))
                    Text(step.title)
                    Spacer()
                    Text(statusText(step.status))
                }
            }
            Toggle("Simulate mode", isOn: $viewModel.isSimulating)
            Button("Cancel") {
                viewModel.cancelProgress()
            }
        }
    }
}

// MARK: - Resultado

struct SimulatorCleanerResultScreen: View {
    @ObservedObject var viewModel: SimulatorCleanerFlowViewModel

    var body: some View {
        VStack {
            if let result = viewModel.result {
                Text("Freed \(formatGB(result.freedBytes)) · Free space now: \(formatBytes(viewModel.freeDiskBytes))")
            } else {
                Text("No result")
            }
            if let failures = viewModel.result?.failures {
                List(failures.indices, id: \.self) { index in
                    Text(failures[index])
                }
            }
            HStack {
                Button("Done") {
                    viewModel.reset()
                }
                Button("Scan again") {
                    Task {
                        await viewModel.startScan()
                    }
                }
            }
        }
    }
}

// MARK: - Helpers de fila

struct SimulatorCleanerElementRow: View {
    let element: CleanupElement

    var body: some View {
        HStack {
            Image(systemName: element.isSelected ? "checkmark.circle.fill" : "circle")
            VStack(alignment: .leading) {
                Text(element.name)
                if let reason = element.reason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let bytes = element.bytes {
                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            }
        }
    }
}

// MARK: - Utilidades

func formatGB(_ bytes: Int64) -> String {
    String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
}

func formatBytes(_ bytes: Int64?) -> String {
    guard let bytes else { return "—" }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func stepIcon(_ status: SimulatorCleanerFlowViewModel.StepStatus) -> String {
    switch status {
    case .pending: return "circle"
    case .running: return "hourglass"
    case .done: return "checkmark.circle.fill"
    case .failed: return "exclamationmark.triangle.fill"
    }
}

func statusText(_ status: SimulatorCleanerFlowViewModel.StepStatus) -> String {
    switch status {
    case .pending: return "Pending"
    case .running: return "Running"
    case .done: return "Done"
    case .failed: return "Failed"
    }
}
