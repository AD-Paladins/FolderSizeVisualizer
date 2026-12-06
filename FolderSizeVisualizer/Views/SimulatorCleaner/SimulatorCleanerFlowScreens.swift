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
                    "No hay simuladores sobrantes",
                    systemImage: "checkmark.seal",
                    description: Text("No se encontró nada para liberar espacio.")
                )
            } else if viewModel.stage == .scan {
                ProgressView()
                Text("Calculando tamaños…")
            } else if let message = viewModel.scanErrorMessage {
                ContentUnavailableView(
                    "Sin datos",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
                Button("Reintentar") {
                    Task {
                        await viewModel.startScan()
                    }
                }
            } else {
                Text("Escaneo completado")
                Text("\(viewModel.devices.count) dispositivos · \(viewModel.runtimes.count) versiones de iOS")
                Text("Espacio libre: \(formatBytes(viewModel.freeDiskBytes))")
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
                Button("Marcar los recomendados") {
                    viewModel.applyRecommendedMarks()
                }
                Button("Conservar solo 1 iPhone y 1 iPad") {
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
                Text("Se liberarán \(formatGB(viewModel.totalSelectedBytes))")
                if viewModel.hasSelection {
                    Button("Revisar") {
                        viewModel.startReview()
                    }
                } else {
                    Text("Marca algo para ver cuánto se libera")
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
            Text("Solo dispositivos disponibles, en dos secciones: iPhone e iPad.")
            Text("Una opción por sección, sin nada preseleccionado.")
            Text("La etiqueta 'Más reciente' sirve de pista.")
            Text("Todo lo demás se marcará para borrar.")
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
            HStack {
                Button("Conservar") {
                    viewModel.confirmConserve()
                }
                Button("Cancelar") {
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
            Button("Iniciar") {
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
            Toggle("Modo Simular", isOn: $viewModel.isSimulating)
            Button("Cancelar") {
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
                Text("Liberaste \(formatGB(result.freedBytes)) · Espacio libre ahora: \(formatBytes(viewModel.freeDiskBytes))")
            } else {
                Text("Sin resultado")
            }
            if let failures = viewModel.result?.failures {
                List(failures.indices, id: \.self) { index in
                    Text(failures[index])
                }
            }
            HStack {
                Button("Listo") {
                    viewModel.reset()
                }
                Button("Volver a escanear") {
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
    case .pending: return "Pendiente"
    case .running: return "En curso"
    case .done: return "Hecho"
    case .failed: return "Falló"
    }
}
