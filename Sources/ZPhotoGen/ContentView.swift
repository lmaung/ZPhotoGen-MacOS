import SwiftUI
import ZPhotoGenKit

struct ContentView: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        HSplitView {
            ControlPanel(model: model)
                .frame(minWidth: 320, idealWidth: 340, maxWidth: 420)

            VStack(spacing: 0) {
                Canvas(model: model)
                StatusBar(model: model)
            }
            .frame(minWidth: 560)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.showLog.toggle()
                } label: {
                    Label("Diagnostics", systemImage: "text.alignleft")
                }
                .help("Show the runtime log")
            }
        }
        .sheet(isPresented: $model.showLog) {
            LogSheet(model: model)
        }
    }
}

// MARK: - Controls

private struct ControlPanel: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ModelFolderSection(model: model)
                Divider()
                PromptSection(model: model)
                Divider()
                SettingsSection(model: model)
                Spacer(minLength: 8)
                ActionButtons(model: model)
            }
            .padding(16)
        }
    }
}

private struct ModelFolderSection: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Models")

            HStack {
                Text(model.folderURL?.lastPathComponent ?? "No folder chosen")
                    .font(.callout)
                    .foregroundStyle(model.folderURL == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Choose…") { model.chooseFolder() }
                    .disabled(model.state.isBusy)
            }

            if let scan = model.scan {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ModelComponent.allCases, id: \.self) { component in
                        ComponentRow(component: component, candidate: scan.resolved[component])
                    }
                }
                .padding(.top, 2)
            }

            if case .incomplete(let detail) = model.state {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ComponentRow: View {
    let component: ModelComponent
    let candidate: ModelCandidate?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: candidate == nil ? "exclamationmark.circle" : "checkmark.circle.fill")
                .foregroundStyle(candidate == nil ? .orange : .green)
                .font(.caption)
            Text(component.displayName)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if let candidate {
                Text(candidate.quantization ?? "—")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .help(candidate?.filename ?? "Missing — \(component.sourceHint)")
    }
}

private struct PromptSection: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Prompt")
            TextEditor(text: $model.prompt)
                .font(.body)
                .frame(minHeight: 100)
                .overlay(alignment: .topLeading) {
                    if model.prompt.isEmpty {
                        Text("Describe the image…")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(.quaternary, lineWidth: 1)
                )
        }
    }
}

private struct SettingsSection: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Size")
            SizeControls(model: model)

            Divider().padding(.vertical, 2)

            SectionHeader("Sampling")

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Steps").font(.callout)
                    Spacer()
                    Text("\(Int(model.steps))").font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $model.steps, in: 1...30, step: 1)
                Text("Z-Image-Turbo is distilled; 8–10 steps is the useful range.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Lock seed", isOn: $model.lockSeed)
                    .font(.callout)
                TextField("random", text: $model.seedText)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .disabled(!model.lockSeed)
            }
        }
    }
}

private struct SizeControls: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Preset", selection: presetBinding) {
                Text("Custom").tag(nil as SizePreset?)
                Divider()
                ForEach(SizePreset.all) { preset in
                    Text(preset.name).tag(preset as SizePreset?)
                }
            }
            .labelsHidden()

            HStack(spacing: 8) {
                DimensionField(label: "W", value: $model.width)
                Text("×").foregroundStyle(.secondary)
                DimensionField(label: "H", value: $model.height)
                Button {
                    model.swapOrientation()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .help("Swap width and height")
                .disabled(model.state.isBusy)
            }

            if let note = model.matchingPreset?.note {
                Label(note, systemImage: "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            CostHint(model: model)
        }
    }

    private var presetBinding: Binding<SizePreset?> {
        Binding(
            get: { model.matchingPreset },
            set: { if let preset = $0 { model.apply(preset) } }
        )
    }
}

/// A width or height field.
///
/// Deliberately free of local view state: `@State` and `@FocusState` are
/// macro-backed and `SwiftUIMacros` ships only with Xcode. `TextField(value:
/// format:)` parses on commit without needing a shadow string, and the stepper
/// moves in alignment-sized increments so it always lands on a legal value.
private struct DimensionField: View {
    let label: String
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("", value: $value, format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospacedDigit())
                .frame(width: 66)
                .onSubmit { value = ImageSize.align(value) }
            Stepper("") {
                value = ImageSize.align(value + ImageSize.alignment)
            } onDecrement: {
                value = ImageSize.align(value - ImageSize.alignment)
            }
            .labelsHidden()
        }
    }
}

/// Generation cost scales with pixel count, and the measured baseline is
/// 1024x1024. Showing the multiplier is cheaper than letting someone discover
/// it by waiting several minutes.
private struct CostHint: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        let cost = model.relativeCost
        HStack(spacing: 4) {
            Image(systemName: cost > 2 ? "exclamationmark.triangle" : "clock")
                .font(.caption2)
            Text(String(format: "%.1f MP · roughly %.1f× the work of 1024×1024",
                        model.size.megapixels, cost))
                .font(.caption2)
        }
        .foregroundStyle(cost > 2 ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
    }
}

private struct ActionButtons: View {
    @ObservedObject var model: GenerationModel

    private var canGenerate: Bool {
        model.state.canGenerate && !model.prompt.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            if model.state.isBusy {
                Button(role: .destructive) {
                    model.cancel()
                } label: {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            } else {
                Button {
                    model.generate()
                } label: {
                    Text("Generate").frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canGenerate)
            }

            Button {
                model.saveImage()
            } label: {
                Text("Save Image…").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(model.image == nil)
        }
    }
}

private struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Canvas

private struct Canvas: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.28))

            if let image = model.image {
                Image(image, scale: 1, label: Text("Generated image"))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(16)
            } else {
                Placeholder(state: model.state)
            }

            if model.state.isBusy {
                ProgressOverlay(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Placeholder: View {
    let state: EngineState

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
    }

    private var icon: String {
        switch state {
        case .noFolder: return "folder"
        case .incomplete: return "exclamationmark.triangle"
        case .failed: return "xmark.octagon"
        default: return "photo"
        }
    }

    private var message: String {
        switch state {
        case .noFolder:
            return "Choose a folder containing your Z-Image-Turbo models to begin."
        case .incomplete(let detail):
            return detail
        case .failed(let detail):
            return detail
        default:
            return "Enter a prompt and generate."
        }
    }
}

private struct ProgressOverlay: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        VStack(spacing: 12) {
            if let progress = model.progress, progress.totalSteps > 0 {
                ProgressView(value: progress.fraction) {
                    Text("Step \(progress.step) of \(progress.totalSteps)")
                        .font(.callout.monospacedDigit())
                }
                .frame(width: 260)
                Text(String(format: "%.1fs per step", progress.stepDuration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.large)
                Text(model.state == .loading ? "Loading models…" : "Preparing…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct StatusBar: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        HStack(spacing: 12) {
            if case .failed(let detail) = model.state {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(detail).lineLimit(1).truncationMode(.tail)
            } else if let seed = model.lastSeed, let duration = model.lastDuration {
                Text("seed \(seed)").font(.caption.monospacedDigit())
                Text(String(format: "%.1fs", duration)).font(.caption.monospacedDigit())
                if let image = model.image {
                    Text("\(image.width)×\(image.height)").font(.caption.monospacedDigit())
                }
            } else {
                Text(" ")
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

private struct LogSheet: View {
    @ObservedObject var model: GenerationModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Runtime log").font(.headline)
                Spacer()
                Button("Done") { model.showLog = false }
            }
            .padding(12)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
            }
            .background(.black.opacity(0.2))
        }
        .frame(width: 720, height: 460)
    }
}
