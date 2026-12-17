import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var mode: AgentMode = .uTron
    @State private var orbState: OrbState = .idle
    @State private var input = ""
    @State private var messages: [ChatMessage] = []
    @State private var isSending = false
    @State private var models: [APIModel] = []
    @State private var selectedModel = OpenAIClient.fallbackModel
    @State private var localError: String?

    private let client = OpenAIClient()

    private var accent: Color {
        switch mode {
        case .uTron: return .red
        case .chatGPT: return Color(red: 0.05, green: 0.85, blue: 0.72)
        case .together: return Color(red: 0.78, green: 0.18, blue: 1.0)
        }
    }

    /// True on iPad (and large Split View panes); false on iPhone.
    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    /// Keeps text and controls at a readable width on iPad instead of
    /// stretching them edge to edge.
    private var contentMaxWidth: CGFloat {
        isRegularWidth ? 840 : .infinity
    }

    private var horizontalPadding: CGFloat {
        isRegularWidth ? 32 : 20
    }

    var body: some View {
        GeometryReader { geometry in
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(
                colors: [accent.opacity(0.18), .black],
                center: .center,
                startRadius: 40,
                endRadius: isRegularWidth ? 760 : 520
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                personalBar
                agentSelector

                OrbView(state: orbState, mode: mode)
                    .frame(
                        maxWidth: isRegularWidth ? 620 : .infinity,
                        minHeight: orbHeight(in: geometry.size),
                        maxHeight: orbHeight(in: geometry.size)
                    )
                    .padding(.horizontal, 18)
                    .animation(.easeInOut(duration: 0.35), value: messages.isEmpty)

                Text(orbState.rawValue)
                    .font(.caption.weight(.bold))
                    .tracking(3)
                    .foregroundStyle(accent)

                if messages.isEmpty {
                    Text(authManager.isConnected
                         ? "Scrivi a \(mode.title)"
                         : "Collega ChatGPT Plus per iniziare")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.top, 12)
                    Spacer(minLength: 12)
                } else {
                    messageList
                }

                if let error = localError ?? authManager.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                }

                composer
            }
            .frame(maxWidth: contentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        }
        .sheet(item: $authManager.safariPresentation) { presentation in
            SafariView(url: presentation.url) {
                authManager.cancelSignIn()
            }
            .ignoresSafeArea()
        }
        .task(id: authManager.isConnected) {
            if authManager.isConnected {
                await loadModels()
            }
        }
        .onChange(of: input) { _, newValue in
            guard !isSending else { return }
            orbState = newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? .idle
                : .listening
        }
    }

    /// Larger core on iPad, compact core once the chat has messages,
    /// and never so tall that it crowds out the composer in landscape.
    private func orbHeight(in size: CGSize) -> CGFloat {
        if messages.isEmpty {
            return isRegularWidth
                ? min(540, max(360, size.height * 0.46))
                : min(350, max(240, size.height * 0.42))
        }
        return isRegularWidth
            ? min(300, max(210, size.height * 0.28))
            : min(215, max(150, size.height * 0.26))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("U_TRON")
                        .font(.system(size: isRegularWidth ? 38 : 30, weight: .black, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(.red)
                    Text("PERSONAL INTELLIGENCE SYSTEM")
                        .font(.caption2.weight(.bold))
                        .tracking(1.6)
                        .foregroundStyle(.white.opacity(0.78))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(authManager.isConnected ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(authManager.statusMessage.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(authManager.isConnected ? .green : .orange)
                    }
                }

                Spacer()

                Menu {
                    if authManager.isConnected {
                        Button("Aggiorna modelli", systemImage: "arrow.clockwise") {
                            Task { await loadModels() }
                        }
                        Button("Disconnetti ChatGPT", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                            authManager.signOut()
                            models = []
                        }
                    } else {
                        Button("Continua con ChatGPT", systemImage: "person.crop.circle") {
                            Task { await authManager.beginSignIn() }
                        }
                    }

                    if !models.isEmpty {
                        Picker("Modello", selection: $selectedModel) {
                            ForEach(models) { model in
                                Text(model.id).tag(model.id)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                }
                .accessibilityLabel("Impostazioni")
            }

            Rectangle()
                .fill(accent.opacity(0.75))
                .frame(height: 1)
                .padding(.top, 8)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, 10)
    }

    private var personalBar: some View {
        HStack {
            Image(systemName: "line.3.horizontal")
            Text("Personale")
                .font(.headline)
            Spacer()
            Text(selectedModel)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 12)
    }

    private var agentSelector: some View {
        HStack(spacing: 6) {
            ForEach(AgentMode.allCases) { candidate in
                Button {
                    mode = candidate
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: candidate == .together ? "sparkles" : "bolt.fill")
                            .font(.caption)
                        Text(candidate.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundStyle(mode == candidate ? .white : .white.opacity(0.58))
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(mode == candidate ? accent.opacity(0.32) : Color.white.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(mode == candidate ? accent : Color.white.opacity(0.12), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: isRegularWidth ? 720 : .infinity)
        .padding(.horizontal, 16)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(messages) { message in
                        HStack {
                            if message.role == .user { Spacer(minLength: 44) }
                            Text(message.text.isEmpty && message.role == .assistant ? "…" : message.text)
                                .font(.body)
                                .foregroundStyle(.white)
                                .textSelection(.enabled)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 18)
                                        .fill(message.role == .user
                                              ? accent.opacity(0.28)
                                              : Color.white.opacity(0.08))
                                )
                                .frame(
                                    maxWidth: isRegularWidth ? 620 : .infinity,
                                    alignment: message.role == .user ? .trailing : .leading
                                )
                            if message.role == .assistant { Spacer(minLength: 44) }
                        }
                        .id(message.id)
                    }
                }
                .frame(maxWidth: isRegularWidth ? 760 : .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: messages.last?.text) { _, _ in
                if let last = messages.last {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            if authManager.isConnected {
                Image(systemName: "plus.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.65))
                    .accessibilityHidden(true)

                TextField("Scrivi a \(mode.title)", text: $input, axis: .vertical)
                    .lineLimit(1...5)
                    .foregroundStyle(.white)
                    .submitLabel(.send)
                    .onSubmit { Task { await send() } }

                Button {
                    Task { await send() }
                } label: {
                    Image(systemName: isSending ? "hourglass" : "arrow.up")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(canSend ? accent : .white.opacity(0.35))
                        .frame(width: 38, height: 38)
                }
                .disabled(!canSend)
                .accessibilityLabel("Invia")
            } else {
                Button {
                    Task { await authManager.beginSignIn() }
                } label: {
                    HStack {
                        if authManager.isAuthenticating {
                            ProgressView().tint(.white)
                        }
                        Text(authManager.isAuthenticating ? "Accesso in corso…" : "Continua con ChatGPT")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.red.opacity(0.82)))
                }
                .disabled(authManager.isAuthenticating)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.white.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.14)))
        )
        .frame(maxWidth: isRegularWidth ? 760 : .infinity)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private var canSend: Bool {
        !isSending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func loadModels() async {
        do {
            let token = try await authManager.validAccessToken()
            let catalog = try await client.fetchModels(accessToken: token)
            models = catalog
            selectedModel = OpenAIClient.preferredModel(from: catalog)
            localError = nil
        } catch {
            localError = "Catalogo modelli non caricato: \(error.localizedDescription)"
        }
    }

    private func send() async {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isSending else { return }

        input = ""
        localError = nil
        authManager.errorMessage = nil
        isSending = true
        orbState = .thinking

        let userMessage = ChatMessage(role: .user, text: prompt)
        let assistantMessage = ChatMessage(role: .assistant, text: "")
        messages.append(userMessage)
        let history = messages
        messages.append(assistantMessage)

        do {
            try await stream(history: history, assistantID: assistantMessage.id, allowRefreshRetry: true)
            orbState = .idle
        } catch {
            localError = error.localizedDescription
            if let index = messages.firstIndex(where: { $0.id == assistantMessage.id }),
               messages[index].text.isEmpty {
                messages[index].text = "Non sono riuscito a completare la risposta."
            }
            orbState = .idle
        }
        isSending = false
    }

    private func stream(
        history: [ChatMessage],
        assistantID: UUID,
        allowRefreshRetry: Bool
    ) async throws {
        let token = try await authManager.validAccessToken()
        do {
            try await client.streamResponse(
                accessToken: token,
                model: selectedModel,
                mode: mode,
                history: history
            ) { delta in
                orbState = .responding
                if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                    messages[index].text += delta
                }
            }
        } catch let error as OpenAIClientError where error.isUnauthorized && allowRefreshRetry {
            _ = try await authManager.refreshAccessToken()
            try await stream(history: history, assistantID: assistantID, allowRefreshRetry: false)
        }
    }
}
