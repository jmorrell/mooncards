import SwiftUI

struct CardEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let original: CardRecord?
    @State private var draft: CardRecord
    @State private var tagText = ""
    @State private var notesOpen = false
    @State private var deleteConfirmation = false
    @State private var discardConfirmation = false
    @FocusState private var focus: Field?
    private enum Field { case front, back, tags, context }

    init(card: CardRecord? = nil) {
        original = card
        _draft = State(initialValue: card ?? CardRecord(front: "", back: ""))
        _notesOpen = State(initialValue: card?.context?.isEmpty == false)
    }

    private var changed: Bool {
        if let original { return draft != original || !tagText.isEmpty }
        return !draft.front.isEmpty || !draft.back.isEmpty || !(draft.context ?? "").isEmpty ||
            !draft.tags.isEmpty || !tagText.isEmpty || draft.flagged
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Front") {
                    TextField("Question or phrase", text: $draft.front, axis: .vertical)
                        .lineLimit(3...10).focused($focus, equals: .front)
                }
                Section {
                    TextField("Answer", text: $draft.back, axis: .vertical)
                        .lineLimit(4...12).focused($focus, equals: .back)
                } header: { Text("Back") } footer: {
                    Text("Use **bold** or *italics* to emphasize key words.").font(.caption)
                }
                Section("Tags") {
                    if !draft.tags.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(draft.tags, id: \.self) { tag in
                                    Button { draft.tags.removeAll { $0 == tag } } label: {
                                        Label("#\(tag)", systemImage: "xmark.circle.fill")
                                            .font(.caption.weight(.semibold)).foregroundStyle(Color.pine)
                                            .padding(9).background(Color.mist, in: Capsule())
                                    }.buttonStyle(.plain).accessibilityLabel("Remove \(tag)")
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                    HStack {
                        TextField("Add tags separated by commas", text: $tagText)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focus, equals: .tags).submitLabel(.done).onSubmit(addTags)
                            .onChange(of: tagText) { if tagText.hasSuffix(",") { addTags() } }
                        Button("Add tag", systemImage: "plus.circle.fill", action: addTags)
                            .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(tagText.trimmed.isEmpty)
                    }
                }
                Section {
                    Toggle(isOn: $draft.flagged) {
                        Label("Flag", systemImage: draft.flagged ? "flag.fill" : "flag").tint(.orange)
                    }.tint(.orange)
                    DisclosureGroup(isExpanded: $notesOpen) {
                        TextField("Add a region, example, or reason for studying this card",
                                  text: Binding(get: { draft.context ?? "" }, set: { draft.context = $0 }),
                                  axis: .vertical)
                            .lineLimit(3...10).focused($focus, equals: .context)
                    } label: { Label("Context for AI", systemImage: "sparkles") }
                }
                if original != nil {
                    Section {
                        Button("Delete Card", role: .destructive) { deleteConfirmation = true }
                    }
                }
            }
            .navigationTitle(original == nil ? "New Card" : "Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(changed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { discardConfirmation = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        addTags()
                        store.save(draft, creating: original == nil)
                        dismiss()
                    }.disabled(draft.front.trimmed.isEmpty || draft.back.trimmed.isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .confirmationDialog("Delete this card?", isPresented: $deleteConfirmation, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { store.delete([draft.id]); dismiss() }
            }
            .confirmationDialog("Discard your changes?", isPresented: $discardConfirmation, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
            }
            .onAppear { if original == nil { focus = .front } }
        }
    }

    private func addTags() {
        draft.tags = MoonCore.normalizeTags(draft.tags + tagText.components(separatedBy: ","))
        tagText = ""
    }
}
