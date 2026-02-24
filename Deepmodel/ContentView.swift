//
//  ContentView.swift
//  Deepmodel
//
//  Created by aristides lintzeris on 24/2/2026.
//

import SwiftUI
import Combine
import CoreMotion

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @State private var showModels = false
    @State private var showDebug = false

    var body: some View {
        ZStack {
            MotionGradientView()
                .ignoresSafeArea()

            VStack(spacing: 12) {
                TopBar(showModels: $showModels, showDebug: $showDebug, activeModel: viewModel.activeModelName)
                    .padding(.horizontal)

                MessagesScroll(messages: viewModel.messages)

                ComposerView(text: $viewModel.inputText, isSending: viewModel.isSending) {
                    Task { await viewModel.send() }
                }
                .padding(.horizontal)
                .padding(.bottom, 10)
            }
        }
        .sheet(isPresented: $showModels) {
            ModelPickerView(selected: viewModel.selectedModel, selections: viewModel.availableModels) { model in
                viewModel.setModel(model)
            }
        }
        .sheet(isPresented: $showDebug) {
            DebugPanel(stats: viewModel.debugStats)
        }
    }
}

// MARK: - Gradient backdrop driven by device motion

final class MotionManager: ObservableObject {
    private let manager = CMMotionManager()
    @Published var roll: Double = 0
    @Published var pitch: Double = 0

    init() {
        manager.deviceMotionUpdateInterval = 1 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let attitude = motion?.attitude else { return }
            self?.roll = attitude.roll
            self?.pitch = attitude.pitch
        }
    }

    deinit {
        manager.stopDeviceMotionUpdates()
    }
}

struct MotionGradientView: View {
    @StateObject private var motion = MotionManager()

    var body: some View {
        TimelineView(.animation) { _ in
            AngularGradient(
                gradient: Gradient(colors: [
                    Color(red: 0.35, green: 0.65, blue: 1.0),
                    Color(red: 0.85, green: 0.45, blue: 1.0),
                    Color(red: 1.0, green: 0.75, blue: 0.35)
                ]),
                center: .center,
                angle: .degrees((motion.roll + motion.pitch) * 90)
            )
            .blur(radius: 60)
            .scaleEffect(1.2)
        }
    }
}

// MARK: - UI Components

struct TopBar: View {
    @Binding var showModels: Bool
    @Binding var showDebug: Bool
    let activeModel: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Deepmodel")
                    .font(.title2.bold())
                Text(activeModel)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showDebug.toggle()
            } label: {
                Label("Debug", systemImage: "waveform.and.magnifyingglass")
            }
            .glassify()

            Button {
                showModels.toggle()
            } label: {
                Label("Models", systemImage: "shippingbox")
            }
            .glassify()
        }
    }
}

struct MessagesScroll: View {
    let messages: [ChatMessage]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                    }
                }
                .padding(.horizontal)
                .padding(.top, 6)
            }
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last?.id {
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
    }
}

struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: message.role == .user ? "person.crop.circle" : "sparkles")
                Text(message.role == .user ? "You" : "Assistant")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                if message.isStreaming { ProgressView().controlSize(.mini) }
            }
            Text(message.text)
                .textSelection(.enabled)
                .font(.body)
        }
        .padding(12)
        .glassify(in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ComposerView: View {
    @Binding var text: String
    let isSending: Bool
    let onSend: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            TextField("Message the assistant", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .glassify(in: RoundedRectangle(cornerRadius: 10))

            Button(action: onSend) {
                Image(systemName: isSending ? "stop.fill" : "paperplane.fill")
                    .font(.title3.weight(.semibold))
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending)
            .glassify(in: Circle())
        }
    }
}

struct ModelPickerView: View {
    let selected: ModelDescriptor?
    let selections: [ModelDescriptor]
    let onSelect: (ModelDescriptor) -> Void

    var body: some View {
        NavigationStack {
            List(selections) { model in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(model.name).font(.headline)
                        Spacer()
                        if selected?.id == model.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                        }
                    }
                    Text("\(model.sizeGB, specifier: "%.1f") GB · \(model.quantization) · ctx \(model.contextLength)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let tps = model.estimatedTokensPerSecond {
                        Text("~\(tps) tok/s (est)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { onSelect(model) }
            }
            .navigationTitle("Models")
        }
    }
}

struct DebugPanel: View {
    let stats: DebugStats

    var body: some View {
        NavigationStack {
            List {
                Section("Runtime") {
                    DebugRow(label: "Time to first token", value: stats.timeToFirstToken)
                    DebugRow(label: "Tokens/sec", value: stats.tokensPerSecond)
                    DebugRow(label: "Context used", value: stats.contextUsed)
                    DebugRow(label: "KV cache MB", value: stats.kvCacheMB)
                }
                Section("Device") {
                    DebugRow(label: "Thermal", value: stats.thermalState)
                    DebugRow(label: "Memory", value: stats.memoryFootprint)
                }
            }
            .navigationTitle("Debug")
        }
    }
}

struct DebugRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }
}

// MARK: - ViewModel stub

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = [
        .init(role: .assistant, text: "Welcome to Deepmodel. Choose a model to get started."),
        .init(role: .user, text: "How do I run everything locally?"),
        .init(role: .assistant, text: "Pick a quantized model, download it, and hit send.")
    ]

    @Published var inputText: String = ""
    @Published var isSending: Bool = false
    @Published var selectedModel: ModelDescriptor? = ModelDescriptor.sample.first

    var availableModels: [ModelDescriptor] { ModelDescriptor.sample }
    var activeModelName: String { selectedModel?.name ?? "No model" }

    var debugStats: DebugStats {
        DebugStats(
            timeToFirstToken: "320 ms",
            tokensPerSecond: "18 tok/s",
            contextUsed: "1200 / 4096",
            kvCacheMB: "480 MB",
            thermalState: "Nominal",
            memoryFootprint: "1.3 GB"
        )
    }

    func send() async {
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let userMessage = ChatMessage(role: .user, text: inputText)
        inputText = ""
        messages.append(userMessage)
        await streamAssistantReply()
    }

    func setModel(_ model: ModelDescriptor) {
        selectedModel = model
    }

    private func streamAssistantReply() async {
        isSending = true
        let assistant = ChatMessage(role: .assistant, text: "", isStreaming: true)
        messages.append(assistant)

        let chunks = [
            "Running fully on-device.",
            " Using quantized weights.",
            " Streaming tokens in real time."
        ]

        for chunk in chunks {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if let index = messages.lastIndex(where: { $0.id == assistant.id }) {
                messages[index].text.append(chunk)
            }
        }

        if let index = messages.lastIndex(where: { $0.id == assistant.id }) {
            messages[index].isStreaming = false
        }
        isSending = false
    }
}

struct DebugStats {
    let timeToFirstToken: String
    let tokensPerSecond: String
    let contextUsed: String
    let kvCacheMB: String
    let thermalState: String
    let memoryFootprint: String
}

// MARK: - Glass helper

extension View {
    func glassify() -> some View {
        glassify(in: Capsule())
    }

    func glassify<S: Shape>(in shape: S) -> some View {
        modifier(Glassify(shape: shape))
    }
}

struct Glassify<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

#Preview {
    ContentView()
}
