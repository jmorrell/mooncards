import SwiftUI

struct AuthView: View {
    @Environment(AppStore.self) private var store
    @State var server: String
    @State private var username = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var key = ""
    @State private var useKey = false
    @State private var expanded = false
    @FocusState private var field: Field?
    enum Field { case username, password, confirmation, key, server }

    private var setup: Bool { store.initialized == false }
    private var busy: Bool { store.checking || store.signingIn }
    private var needsCheck: Bool {
        store.initialized == nil || (try? APIClient.validatedURL(server)) != store.snapshot.server
    }

    private var canSubmit: Bool {
        if needsCheck { return !server.trimmed.isEmpty }
        if useKey { return !key.trimmed.isEmpty }
        if setup {
            return (2...64).contains(username.trimmed.utf16.count) && password.utf16.count >= 6 && password == confirmation
        }
        return !username.trimmed.isEmpty && !password.isEmpty
    }

    var body: some View {
        ZStack {
            StudyBackground()
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 26) {
                        VStack(spacing: 10) {
                            DeckMark(size: 87).padding(.bottom, 6)
                            Text("Moon Cards").font(.system(size: 39, weight: .bold, design: .rounded)).tracking(-1.5)
                            Text(setup ? "Create the owner account for this server." : "Sign in to study your cards anywhere.")
                                .font(.subheadline).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                        }

                        VStack(spacing: 16) {
                            credentials
                            if setup {
                                Text("Use 2–64 characters for your username and at least 6 for your password.")
                                    .font(.footnote).foregroundStyle(Color.muted)
                            }
                            if setup && !confirmation.isEmpty && password != confirmation {
                                Text("Passwords don’t match.").font(.footnote).foregroundStyle(Color.ember)
                            }
                            if let error = store.authError {
                                Label(error, systemImage: "exclamationmark.circle").font(.footnote)
                                    .foregroundStyle(Color.ember).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Button(action: submit) {
                                if busy { ProgressView().tint(.white) }
                                else { Text(needsCheck ? "Check Server" : setup ? "Create Account" : "Sign In") }
                            }
                            .buttonStyle(PrimaryButton())
                            .disabled(busy || !canSubmit)
                            if !setup {
                                Button(useKey ? "Use username and password" : "Sign in with an API key") {
                                    withAnimation(.snappy) { useKey.toggle() }
                                    store.authError = nil
                                    field = useKey ? .key : .username
                                }.font(.subheadline.weight(.medium)).foregroundStyle(Color.pine)
                            }
                        }

                        DisclosureGroup(isExpanded: $expanded) {
                            VStack(spacing: 10) {
                                TextField("https://", text: $server)
                                    .keyboardType(.URL).textContentType(.URL).focused($field, equals: .server)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                                    .font(.callout.monospaced()).padding(14).panel(14)
                                    .onSubmit { check() }
                                HStack {
                                    Button("Reset") { server = APIClient.defaultURL.absoluteString }
                                    Spacer()
                                    Button("Check Server", action: check).bold().disabled(busy)
                                }.foregroundStyle(Color.pine)
                            }.padding(.top, 10)
                        } label: {
                            HStack {
                                Image(systemName: "server.rack")
                                Text("Server").fontWeight(.medium)
                                Spacer()
                                Text(store.snapshot.server.host() ?? "").lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .font(.footnote).foregroundStyle(Color.muted).tint(Color.muted)
                    }
                    .frame(maxWidth: 390)
                    .padding(.horizontal, 26).padding(.vertical, 30)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .foregroundStyle(Color.ink)
        .onChange(of: setup) { if setup { useKey = false } }
    }

    private var credentials: some View {
        VStack(spacing: 0) {
            if useKey && !setup {
                entry("key") {
                    SecureField("API key", text: $key).focused($field, equals: .key).onSubmit(submit)
                }
            } else {
                entry("person") {
                    TextField("Username", text: $username).textContentType(.username)
                        .focused($field, equals: .username).submitLabel(.next).onSubmit { field = .password }
                }
                Divider().padding(.leading, 43)
                entry("lock") {
                    SecureField("Password", text: $password)
                        .textContentType(setup ? .newPassword : .password)
                        .focused($field, equals: .password).submitLabel(setup ? .next : .go)
                        .onSubmit { if setup { field = .confirmation } else { submit() } }
                }
                if setup {
                    Divider().padding(.leading, 43)
                    entry("checkmark.shield") {
                        SecureField("Confirm password", text: $confirmation).textContentType(.newPassword)
                            .focused($field, equals: .confirmation).onSubmit(submit)
                    }
                }
            }
        }
        .padding(.horizontal, 16).panel()
        .textInputAutocapitalization(.never).autocorrectionDisabled()
    }

    private func entry<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(Color.muted)
            content().frame(minHeight: 58)
        }
    }

    private func check() {
        field = nil
        Task { await store.checkServer(server) }
    }

    private func submit() {
        guard !busy && canSubmit else { return }
        field = nil
        if needsCheck { check(); return }
        Task { await store.signIn(username: username, password: password, key: useKey && !setup ? key : nil) }
    }
}
