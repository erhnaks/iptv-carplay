import SwiftUI

struct AddPlaylistView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var username = ""
    @State private var password = ""
    @State private var xtream = false
    @State private var submitted = false
    @State private var choice = false
    @State private var pending: PlaylistInput?
    @State private var originalM3U: PlaylistConnection?
    @FocusState private var focused: Field?
    private enum Field { case address, username, password }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "link.circle.fill").font(.system(size: 48)).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("Make yourself at home.").font(.system(.largeTitle, design: .rounded, weight: .bold))
                        Text("Add the connection details from your TV provider. We’ll take care of the library.").font(.body).foregroundStyle(.secondary)
                    }.padding(.top, 12)
                    VStack(alignment: .leading, spacing: 18) {
                        Picker("Connection type", selection: $xtream) {
                            Text("M3U").tag(false)
                            Text("Xtream").tag(true)
                        }.pickerStyle(.segmented).accessibilityIdentifier("sourceType")
                        Text(xtream ? "Use your server address, username, and password." : "Have a playlist link? Paste the full address below.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(xtream ? "Server URL" : "Playlist URL").font(.subheadline.weight(.semibold))
                                Spacer()
                                PasteButton(payloadType: String.self) { values in
                                    if let value = values.first { input = value.trimmingCharacters(in: .whitespacesAndNewlines) }
                                }.buttonBorderShape(.capsule).controlSize(.small)
                                    .accessibilityIdentifier("pastePlaylist")
                            }
                            TextField(xtream ? "https://provider.com:8080" : "https://provider.com/playlist.m3u", text: $input)
                                .keyboardType(.URL).textContentType(.URL)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($focused, equals: .address).submitLabel(xtream ? .next : .go)
                                .onSubmit { if xtream { focused = .username } else { submit() } }
                                .padding(14).background(HarborStyle.canvas, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel(xtream ? "Server URL" : "Playlist URL")
                                .accessibilityIdentifier("playlistURL")
                        }
                        if xtream {
                            credentialField(title: "Username") {
                                TextField("Username", text: $username)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                                    .focused($focused, equals: .username).submitLabel(.next)
                                    .onSubmit { focused = .password }
                                    .accessibilityIdentifier("xtreamUsername")
                            }
                            credentialField(title: "Password") {
                                SecureField("Password", text: $password)
                                    .focused($focused, equals: .password).submitLabel(.go).onSubmit(submit)
                                    .accessibilityIdentifier("xtreamPassword")
                            }
                            Text("You can also paste a full provider link containing your username and password; leave these fields empty.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(20).background(HarborStyle.card, in: RoundedRectangle(cornerRadius: 24))
                        .disabled(model.loading)
                    if let message = model.errorMessage, submitted {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Let’s check that connection", systemImage: "exclamationmark.circle.fill").font(.headline).foregroundStyle(.red)
                            Text(verbatim: message).font(.subheadline).foregroundStyle(.secondary)
                            if let originalM3U {
                                Button("Try original M3U playlist") { start(originalM3U) }
                                    .buttonStyle(.bordered).accessibilityIdentifier("fallbackM3U")
                            }
                        }.padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(HarborStyle.card, in: RoundedRectangle(cornerRadius: 18))
                    }
                    Button(action: submit) {
                        HStack {
                            if model.loading { ProgressView().tint(.white) }
                            Text(model.loading ? "Connecting to your library…" : "Open my library")
                            Spacer()
                            if !model.loading { Image(systemName: "arrow.right") }
                        }.font(.headline).padding(.vertical, 10)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loading)
                        .accessibilityIdentifier("connectPlaylist")
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Connection details are stored securely in this iPhone’s Keychain.", systemImage: "lock.shield").font(.footnote).foregroundStyle(.secondary)
                        Text("Harbor is a player. A playlist or provider account is required; no content is included.").font(.footnote).foregroundStyle(.secondary)
                        if input.lowercased().hasPrefix("http://") {
                            Text("HTTPS is recommended. HTTP connections send playlist addresses and stream data without transport encryption.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding(.horizontal, 6)
                }.padding(22).frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
            .background(HarborStyle.canvas).scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add playlist").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if submitted { model.cancelImport() }
                        model.errorMessage = nil
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(model.loading)
            .alert("Use Xtream instead?", isPresented: $choice, presenting: pending) { draft in
                Button("Use Xtream") {
                    guard let connection = draft.suggestedXtream else { return }
                    originalM3U = draft.m3u
                    start(connection)
                }.accessibilityIdentifier("useDetectedXtream")
                Button("Keep M3U") {
                    originalM3U = nil
                    start(draft.m3u)
                }.accessibilityIdentifier("keepOriginalM3U")
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("This link contains Xtream sign-in details. Xtream can provide separate live, movie, and series libraries with provider categories and episode lists. Your provider must support its API. You can keep the original M3U playlist instead.") }
            .onChange(of: model.loading) { old, new in
                if old && !new && submitted && model.errorMessage == nil { dismiss() }
            }
            .onChange(of: xtream) { _, _ in
                model.errorMessage = nil; submitted = false; originalM3U = nil
            }
            .onChange(of: input) { _, _ in
                originalM3U = nil
                if !model.loading { model.errorMessage = nil }
            }
            .onAppear { model.errorMessage = nil }
        }
    }

    private func credentialField<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            content().padding(14).background(HarborStyle.canvas, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func start(_ connection: PlaylistConnection) {
        focused = nil
        submitted = true
        model.connect(connection)
    }

    private func submit() {
        guard !model.loading else { return }
        focused = nil
        if xtream {
            submitted = true; originalM3U = nil
            model.connectXtream(server: input, username: username, password: password)
        } else {
            do {
                let draft = try PlaylistInput(input)
                if draft.suggestedXtream != nil { pending = draft; choice = true }
                else { originalM3U = nil; start(draft.m3u) }
            } catch {
                submitted = true
                model.errorMessage = AppModel.message(for: error)
            }
        }
    }
}
