import SwiftUI

private typealias SetupSource = PlaylistSetupDraft.Source

private extension SetupSource {
    var detail: LocalizedStringKey {
        self == .m3u ? "One playlist link from your provider." : "Server address, username and password."
    }
}

struct PlaylistSetupView: View {
    @ObservedObject var model: AppModel
    var canCancel: Bool
    let editing: PlaylistConnection?
    @State private var draft: PlaylistSetupDraft
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, canCancel: Bool = true, editing: PlaylistConnection? = nil) {
        self.model = model
        self.canCancel = canCancel
        self.editing = editing
        _draft = State(initialValue: PlaylistSetupDraft(connection: editing))
    }

    var body: some View {
        NavigationStack {
            PlaylistSetupForm(model: model, draft: $draft, editing: editing) { dismiss() }
                .navigationTitle(editing == nil ? "Add playlist" : "Edit playlist").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if canCancel {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { model.cancelImport(); model.errorMessage = nil; dismiss() }
                        }
                    }
                }
        }.interactiveDismissDisabled(model.loading)
            .onDisappear { if canCancel { model.errorMessage = nil } }
    }
}

private struct PlaylistSetupForm: View {
    @ObservedObject var model: AppModel
    @Binding var draft: PlaylistSetupDraft
    let editing: PlaylistConnection?
    var onImported: () -> Void
    private var source: SetupSource { draft.source }
    private var name: String { draft.name }
    private var input: String { draft.input }
    private var username: String { draft.username }
    private var password: String { draft.password }
    @State private var submitted = false
    @State private var choice = false
    @State private var pending: PlaylistInput?
    @State private var originalM3U: PlaylistConnection?
    @State private var nameError = false
    @State private var showPassword = false
    @State private var passwordFocused = false
    @FocusState private var focused: Field?
    private enum Field { case name, address, username }

    var body: some View {
        Group {
            if model.loading && submitted {
                ImportProgressView(progress: model.importProgress, name: name) {
                    model.cancelImport(); submitted = false
                }
            } else {
                form
            }
        }
        .alert("Use Xtream instead?", isPresented: $choice, presenting: pending) { draft in
            Button("Use Xtream") {
                guard let connection = draft.suggestedXtream else { return }
                originalM3U = draft.m3u
                start(connection)
            }.accessibilityIdentifier("useDetectedXtream")
            Button("Keep M3U") { originalM3U = nil; start(draft.m3u) }
                .accessibilityIdentifier("keepOriginalM3U")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This link contains Xtream sign-in details. Xtream can provide separate live, movie, and series libraries with provider categories and episode lists. Your provider must support its API. You can keep the original M3U playlist instead.")
        }
        .onChange(of: model.loading) { old, new in
            if old && !new && submitted && model.errorMessage == nil && model.importProgress.stage == .complete {
                submitted = false
                onImported()
            }
        }
        .onChange(of: focused) { _, field in
            if field != nil { passwordFocused = false }
        }
        .onChange(of: source) { _, _ in resetError() }
        .onChange(of: input) { _, _ in resetError() }
        .onChange(of: username) { _, _ in resetError() }
        .onChange(of: password) { _, _ in resetError() }
        .onAppear { model.errorMessage = nil }
    }

    private var form: some View {
        Form {
            Section {
                Picker("Connection type", selection: $draft.source) {
                    ForEach(SetupSource.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("sourceType")
            } footer: {
                Text(source.detail)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

            Section {
                TextField("e.g. My living room", text: $draft.name)
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .focused($focused, equals: .name).submitLabel(.next)
                    .onSubmit { focused = .address }.padding(.vertical, 6)
                    .accessibilityIdentifier("playlistName")
                if nameError { Text("Enter a playlist name.").font(.footnote).foregroundStyle(.red) }
            } header: { Text("Playlist name") }

            Section {
                field(source == .xtream ? "Server URL" : "Playlist URL") {
                    TextField(source == .xtream ? "https://provider.com:8080" : "https://provider.com/playlist.m3u", text: $draft.input)
                        .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .multilineTextAlignment(.leading).environment(\.layoutDirection, .leftToRight)
                        .focused($focused, equals: .address).submitLabel(source == .xtream ? .next : .done)
                        .onSubmit { if source == .xtream { focused = .username } else { focused = nil } }
                        .accessibilityLabel(source == .xtream ? "Server URL" : "Playlist URL")
                        .accessibilityIdentifier("playlistURL")
                }
                if source == .xtream {
                    field("Username") {
                        TextField("Provider username", text: $draft.username)
                            .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .environment(\.layoutDirection, .leftToRight).focused($focused, equals: .username)
                            .submitLabel(.next).onSubmit {
                                focused = nil
                                passwordFocused = true
                            }
                            .accessibilityIdentifier("xtreamUsername")
                    }
                    field("Password") {
                        HStack(spacing: 12) {
                            PasswordInput(text: $draft.password, secure: !showPassword,
                                          focused: passwordFocused,
                                          focusChanged: { active in
                                              if active { focused = nil }
                                              passwordFocused = active
                                          }, onSubmit: { passwordFocused = false })
                                .frame(maxWidth: .infinity, minHeight: 24)
                            Button {
                                showPassword.toggle()
                                focused = nil
                                passwordFocused = true
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(.secondary).frame(minWidth: 44, minHeight: 44)
                            }.buttonStyle(.plain)
                                .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                        }
                    }
                }
            } header: { Text(verbatim: source.title) }
            footer: {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Connection details are stored securely in this iPhone’s Keychain.", systemImage: "lock.shield")
                    if input.lowercased().hasPrefix("http://") {
                        Text("HTTPS is recommended. HTTP connections send playlist addresses and stream data without transport encryption.")
                    }
                }
            }

            if let error = model.errorMessage, submitted {
                Section {
                    Label("Let’s check that connection", systemImage: "exclamationmark.circle.fill")
                        .font(.headline).foregroundStyle(.red)
                    Text(verbatim: error).font(.subheadline).foregroundStyle(.secondary)
                    if let originalM3U {
                        Button("Try original M3U playlist") { start(originalM3U) }
                            .accessibilityIdentifier("fallbackM3U")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background(HarborStyle.canvas)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            primaryButton(editing == nil ? "Add playlist" : "Save changes", identifier: "connectPlaylist", action: submit)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20).padding(.vertical, 12).background(HarborStyle.canvas)
        }
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            content().font(.body)
        }.padding(.vertical, 4)
    }

    private func resetError() {
        originalM3U = nil
        if model.errorMessage != nil { model.errorMessage = nil }
        submitted = false
        nameError = false
    }

    private func start(_ connection: PlaylistConnection) {
        focused = nil
        passwordFocused = false
        submitted = true
        var named = connection
        named.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if editing != nil {
            if model.updateConnection(named) { submitted = false; onImported() }
        } else {
            model.connect(named)
        }
    }

    private func submit() {
        guard !(model.loading && submitted) else { return }
        focused = nil
        passwordFocused = false
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { nameError = true; focused = .name; return }
        do {
            if source == .xtream {
                originalM3U = nil
                start(try draft.xtreamConnection(editing: editing))
            } else {
                // Renaming an already saved M3U never changes its mode or exact URL.
                if let editing, !editing.isXtream, input == editing.url.absoluteString {
                    originalM3U = nil
                    start(editing)
                    return
                }
                let draft = try PlaylistInput(input)
                if draft.suggestedXtream != nil { pending = draft; choice = true }
                else { originalM3U = nil; start(draft.m3u) }
            }
        } catch {
            submitted = true
            model.errorMessage = AppModel.message(for: error)
        }
    }
}

/// Keep one native text field mounted while toggling secure entry. Replacing a
/// SecureField with a TextField can make iOS treat reveal as completed sign-in.
private struct PasswordInput: UIViewRepresentable {
    @Binding var text: String
    let secure: Bool
    let focused: Bool
    let focusChanged: (Bool) -> Void
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.placeholder = String(localized: "Provider password")
        field.textContentType = .password
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = .done
        field.textAlignment = .left
        field.semanticContentAttribute = .forceLeftToRight
        field.adjustsFontForContentSizeCategory = true
        field.accessibilityIdentifier = "xtreamPassword"
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        field.font = .preferredFont(forTextStyle: .body)
        field.textColor = .label
        if field.isSecureTextEntry != secure {
            let selection = field.selectedTextRange
            field.isSecureTextEntry = secure
            field.text = text
            if let selection { field.selectedTextRange = selection }
        } else if field.text != text { field.text = text }
        if focused && !field.isFirstResponder { field.becomeFirstResponder() }
        else if !focused && field.isFirstResponder { field.resignFirstResponder() }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PasswordInput
        init(_ parent: PasswordInput) { self.parent = parent }
        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }
        func textFieldDidBeginEditing(_ textField: UITextField) {
            if !parent.focused { parent.focusChanged(true) }
        }
        func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.focused { parent.focusChanged(false) }
        }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onSubmit()
            return false
        }
    }
}

private struct ImportProgressView: View {
    let progress: ImportProgress
    let name: String
    let cancel: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heading("Import playlist", detail: "Keep Harbor open while we prepare your library.")
                Text(verbatim: name).font(.title3.bold())
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(ImportProgress.Stage.allCases.filter { $0 != .complete }, id: \.rawValue) { stage in
                        HStack(spacing: 14) {
                            if stage.rawValue < progress.stage.rawValue {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 24)
                            } else if stage == progress.stage {
                                ProgressView().frame(width: 24)
                            } else {
                                Image(systemName: "circle").foregroundStyle(.tertiary).frame(width: 24)
                            }
                            Text(stage.title).font(.subheadline.weight(stage == progress.stage ? .semibold : .regular))
                                .foregroundStyle(stage.rawValue <= progress.stage.rawValue ? .primary : .secondary)
                        }
                    }
                    if progress.stage == .downloading && progress.receivedBytes > 0 {
                        VStack(alignment: .leading, spacing: 8) {
                            if let total = progress.expectedBytes {
                                ProgressView(value: Double(progress.receivedBytes), total: Double(max(total, progress.receivedBytes)))
                            }
                            Text(String(format: String(localized: "%@ downloaded"), ByteCountFormatter.string(fromByteCount: progress.receivedBytes, countStyle: .file)))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }.setupCard()
                Text("Large libraries can take a little longer. You can cancel and try again.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Cancel import", action: cancel).frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("cancelImport")
            }.padding(20).frame(maxWidth: 580).frame(maxWidth: .infinity)
        }
    }
}

private extension ImportProgress.Stage {
    var title: LocalizedStringKey {
        switch self {
        case .connecting: "Checking connection"
        case .downloading: "Fetching your playlist"
        case .reading: "Reading your channels"
        case .organizing: "Organising your library"
        case .saving: "Saving securely"
        case .complete: "Playlist imported"
        }
    }
}

private func heading(_ title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
    VStack(alignment: .leading, spacing: 12) {
        Text(title).font(.system(.title, design: .rounded, weight: .bold)).fixedSize(horizontal: false, vertical: true)
        Text(detail).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private func primaryButton(_ title: LocalizedStringKey, identifier: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(.headline).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 24)
    }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 16))
        .controlSize(.large).accessibilityIdentifier(identifier)
}

private extension View {
    func setupCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(HarborStyle.card, in: RoundedRectangle(cornerRadius: 24))
    }
}
