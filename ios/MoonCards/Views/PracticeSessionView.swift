import SwiftUI

struct PracticeSessionView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var session: StudySession
    @State private var showingAnswer = false
    @State private var options: [ChoiceOption]?
    @State private var picked: ChoiceOption?
    @State private var editing: CardRecord?
    @State private var chatting: CardRecord?
    @State private var confirmingExit = false
    @State private var offset: CGFloat = 0
    @State private var exiting = false
    @State private var settling = false
    @State private var deckWidth: CGFloat = 360
    private let threshold: CGFloat = 90
    private let spring = Animation.interpolatingSpring(stiffness: 275, damping: 25)

    init(session: StudySession) { _session = State(initialValue: session) }

    private var card: CardRecord? { session.items.first.flatMap { store.card($0.cardUuid) } }
    private var canSwipe: Bool { showingAnswer && options == nil && !exiting }
    // At handoff the next sheet becomes the top sheet without a change of scale or position.
    private var dragProgress: CGFloat {
        if reduceMotion { return 0 }
        if exiting { return 0.5 }
        if settling { return -0.5 }
        return min(abs(offset) / threshold, 1) * 0.42
    }

    var body: some View {
        ZStack {
            StudyBackground()
            if session.items.isEmpty {
                SessionComplete(session: session) { dismiss() }
            } else if let item = session.items.first, let card {
                GeometryReader { proxy in
                    let compact = proxy.size.height < 490
                    VStack(spacing: compact ? 6 : 15) {
                        header
                        if compact {
                            HStack(spacing: 18) {
                                deck(card, item: item, compact: true)
                                footer(card, compact: true).frame(width: min(265, proxy.size.width * 0.39))
                            }
                        } else {
                            deck(card, item: item, compact: false)
                            footer(card, compact: false).frame(height: 103)
                        }
                    }
                    .padding(.horizontal, 18).padding(.vertical, compact ? 4 : 10)
                }
                .frame(maxWidth: 680, maxHeight: 920)
            }
        }
        .foregroundStyle(Color.ink)
        .onChange(of: store.cards.map(\.id), initial: true) { trimDeleted() }
        .onChange(of: card?.front, initial: true) { prepareChoices() }
        .onChange(of: card?.back) { prepareChoices() }
        .onChange(of: card?.tags) { prepareChoices() }
        .sheet(item: $editing) { CardEditor(card: $0) }
        .sheet(item: $chatting) { CardChatSheet(card: $0).presentationDetents([.medium, .large]) }
        .confirmationDialog("End practice?", isPresented: $confirmingExit, titleVisibility: .visible) {
            Button("End Session", role: .destructive) { dismiss() }
        } message: { Text("Your completed reviews are saved.") }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { confirmingExit = true } label: {
                Image(systemName: "xmark").font(.subheadline.bold())
                    .frame(width: 40, height: 40).background(Color.paper, in: Circle())
            }.accessibilityLabel("End session").disabled(exiting || picked?.correct == true)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(session.title).lineLimit(1).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(session.items.count) left").font(.caption.weight(.medium)).monospacedDigit()
                        .foregroundStyle(Color.muted)
                }
                ProgressView(value: Double(session.completed), total: Double(session.items.count + session.completed))
                    .tint(.accentColor).animation(.snappy, value: session.completed)
            }
        }
    }

    private func deck(_ card: CardRecord, item: StudySession.Item, compact: Bool) -> some View {
        GeometryReader { geometry in
            let peek: CGFloat = compact ? 5 : 11
            let height = max(1, geometry.size.height - 3 * peek - 3)
            let width = geometry.size.width
            ZStack(alignment: .top) {
                ForEach((1...3).reversed(), id: \.self) { layer in
                    let depth = CGFloat(layer) - dragProgress
                    if session.items.count > layer || (exiting && offset < 0 && session.items.count == layer) {
                        RoundedRectangle(cornerRadius: 29, style: .continuous)
                            .fill(Color.paper)
                            .overlay {
                                RoundedRectangle(cornerRadius: 29, style: .continuous)
                                    .fill(Color.accentColor.opacity(Double(depth) * 0.035))
                                    .strokeBorder(Color.rule)
                            }
                            .shadow(color: Color.black.opacity(0.055), radius: 6, y: 4)
                            .frame(width: width, height: height)
                            .scaleEffect(1 - depth * 0.048, anchor: .bottom)
                            .offset(y: depth * peek).accessibilityHidden(true)
                    }
                }

                VStack(spacing: compact ? 1 : 8) {
                    cardBar(card, item: item)
                    TagStrip(tags: card.tags)
                    if let options {
                        choiceContent(card, item: item, options: options).id(card.id)
                    } else {
                        twoSides(card, item: item).id(card.id)
                    }
                }
                .padding(.horizontal, compact ? 15 : 20).padding(.vertical, compact ? 7 : 16)
                .frame(width: width, height: height, alignment: .top)
                .panel(29)
                .shadow(color: .black.opacity(0.055), radius: 14, y: 8)
                .overlay { swipePill }
                .contentShape(Rectangle())
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset / 23)), anchor: .bottom)
                .scaleEffect(settling ? 0.976 : 1, anchor: .bottom)
                .offset(x: reduceMotion && exiting ? 0 : offset, y: settling ? peek / 2 : 0)
                .opacity(exiting ? 0 : 1)
                .allowsHitTesting(!exiting)
            }
            .onChange(of: width, initial: true) { deckWidth = width }
        }
    }

    private func cardBar(_ card: CardRecord, item: StudySession.Item) -> some View {
        HStack(spacing: 3) {
            Text(showingAnswer != item.reversed ? "Back" : "Front").overline().lineLimit(1)
                .minimumScaleFactor(0.65)
            Spacer(minLength: 1)
            Button { chatting = card } label: {
                Image(systemName: "sparkles").foregroundStyle(Color.pine)
                    .frame(width: 38, height: 38).background(Color.mist, in: Circle())
            }.accessibilityLabel("Ask AI")
            CopyButton(value: card.clipboardText).id(card.id)
            Button { editing = card } label: {
                Image(systemName: "pencil").frame(width: 36, height: 40).contentShape(Rectangle())
            }.accessibilityLabel("Edit card")
            Button { store.toggleFlag(card.id) } label: {
                Image(systemName: card.flagged ? "flag.fill" : "flag").foregroundStyle(card.flagged ? Color.orange : Color.muted)
                    .frame(width: 36, height: 40).contentShape(Rectangle()).contentTransition(.symbolEffect(.replace))
            }.accessibilityLabel(card.flagged ? "Unflag card" : "Flag card")
        }
        .buttonStyle(.plain).foregroundStyle(Color.muted).font(.body.weight(.medium))
        .disabled(picked?.correct == true).zIndex(5)
    }

    private func twoSides(_ card: CardRecord, item: StudySession.Item) -> some View {
        let prompt = item.reversed ? card.back : card.front
        let answer = item.reversed ? card.front : card.back
        return ZStack {
            face(prompt, clue: nil)
                .modifier(FlipFace(angle: showingAnswer ? -180 : 0, reduce: reduceMotion))
                .accessibilityHidden(showingAnswer).allowsHitTesting(!showingAnswer)
            face(answer, clue: prompt)
                .modifier(FlipFace(angle: showingAnswer ? 0 : 180, reduce: reduceMotion))
                .accessibilityHidden(!showingAnswer).allowsHitTesting(showingAnswer)
        }
        .contentShape(Rectangle()).onTapGesture(perform: flip)
        .accessibilityAction(named: "Flip card", flip)
    }

    private func face(_ content: String, clue: String?) -> some View {
        GeometryReader { geometry in
            let body = VStack(spacing: 19) {
                if let clue {
                    MarkdownText(clue, style: store.cardStyle, size: .callout, weight: .medium)
                        .foregroundStyle(Color.muted).lineLimit(3)
                    Capsule().fill(Color.rule).frame(width: 44, height: 2)
                }
                MarkdownText(content, style: store.cardStyle, size: content.count < 60 ? .largeTitle : .title2,
                             weight: clue == nil ? .semibold : .medium)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 5).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            .contentShape(Rectangle())
            .simultaneousGesture(swipe)
            ViewThatFits(in: .vertical) {
                body
                ScrollView { body }.scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func choiceContent(_ card: CardRecord, item: StudySession.Item, options: [ChoiceOption]) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                MarkdownText(item.reversed ? card.back : card.front, style: store.cardStyle, size: .title2, weight: .semibold)
                    .multilineTextAlignment(.center).padding(.vertical, 14)
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    let marked = picked != nil && (option.content == picked?.content || option.correct)
                    let color: Color = marked ? (option.correct ? .pine : .ember) : .muted
                    Button { pick(option) } label: {
                        HStack(spacing: 11) {
                            if marked {
                                Image(systemName: option.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundStyle(color).frame(width: 26)
                            } else {
                                Text(["A", "B", "C", "D"][index]).font(.caption.bold()).foregroundStyle(color)
                                    .frame(width: 26, height: 26).background(Color.paper, in: Circle())
                            }
                            MarkdownText(option.content, style: store.cardStyle, size: .callout, weight: .medium)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12).frame(maxWidth: .infinity, minHeight: 54)
                        .background(marked ? color.opacity(0.12) : Color.canvas, in: RoundedRectangle(cornerRadius: 15))
                        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(marked ? color : Color.rule) }
                    }.buttonStyle(.plain).disabled(picked != nil)
                }
            }.padding(.vertical, 4)
        }.scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private func footer(_ card: CardRecord, compact: Bool) -> some View {
        VStack(spacing: 10) {
            if options != nil {
                if let picked {
                    if picked.correct {
                        Label("Correct", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Color.pine)
                    } else {
                        Text("You’ll see this one again.").font(.footnote).foregroundStyle(Color.ember)
                        Button("Continue") { grade(.again) }.buttonStyle(PrimaryButton())
                    }
                } else {
                    Text("Choose an answer").overline()
                }
            } else if showingAnswer {
                let intervals = MoonCore.fsrsPreviewIntervals(card)
                Text("Swipe left for Again or right for Good").font(.caption).foregroundStyle(Color.muted)
                    .multilineTextAlignment(.center)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: compact ? 2 : 4), spacing: 7) {
                    ForEach(Rating.allCases, id: \.self) { grade in
                        Button { self.grade(grade) } label: {
                            VStack(spacing: 5) {
                                Text(grade.rawValue).font(.system(.subheadline, design: .rounded, weight: .bold))
                                Text(intervals[grade] ?? "").font(.caption.weight(.semibold)).monospacedDigit()
                            }
                            .lineLimit(1).minimumScaleFactor(0.68).foregroundStyle(grade.tint)
                            .frame(maxWidth: .infinity, minHeight: 68)
                            .background(grade.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 17))
                            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(grade.tint.opacity(0.18)) }
                        }.buttonStyle(.plain)
                    }
                }
            } else {
                Text("Tap the card to flip").font(.caption).foregroundStyle(Color.muted)
                Button(action: flip) { Label("Show Answer", systemImage: "arrow.turn.up.right") }
                    .buttonStyle(PrimaryButton())
            }
        }.disabled(exiting)
    }

    @ViewBuilder private var swipePill: some View {
        if abs(offset) > 5 && !exiting {
            let grade: Rating = offset < 0 ? .again : .good
            Label(grade.rawValue, systemImage: offset < 0 ? "arrow.counterclockwise" : "checkmark")
                .font(.headline.bold()).padding(.horizontal, 22).padding(.vertical, 12)
                .foregroundStyle(Color.paper).background(grade.tint, in: Capsule())
                .shadow(color: grade.tint.opacity(0.25), radius: 8, y: 5)
                .opacity(min(1, abs(offset) / threshold)).scaleEffect(min(1.1, 0.8 + abs(offset) / 350))
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 88).allowsHitTesting(false)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global).onChanged { value in
            let x = value.translation.width
            guard canSwipe, abs(x) > abs(value.translation.height) else { return }
            if abs(offset) < threshold && abs(x) >= threshold {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            }
            offset = x
        }.onEnded { _ in
            guard canSwipe else { return }
            if abs(offset) >= threshold { grade(offset < 0 ? .again : .good) }
            else { withAnimation(spring) { offset = 0 } }
        }
    }

    private func flip() {
        guard options == nil, !exiting else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: reduceMotion ? 0.12 : 0.34)) { showingAnswer.toggle() }
    }

    private func trimDeleted() {
        let ids = Set(store.cards.map(\.id))
        let old = session.items.first?.id
        session.items.removeAll { !ids.contains($0.cardUuid) }
        if old != session.items.first?.id {
            reset()
        }
    }

    private func prepareChoices() {
        guard let item = session.items.first, item.choice, let card else { options = nil; return }
        let tags = Set(session.tags)
        let pool = store.cards.filter { !tags.isDisjoint(with: $0.tags) }
        options = MoonCore.choiceBuildOptions(for: card, pool: pool, reversed: item.reversed)
        picked = nil
    }

    private func pick(_ option: ChoiceOption) {
        guard picked == nil else { return }
        picked = option
        UINotificationFeedbackGenerator().notificationOccurred(option.correct ? .success : .error)
        if option.correct {
            let id = card?.id
            let content = option.content
            Task {
                try? await Task.sleep(for: .milliseconds(550))
                if picked?.content == content && id == card?.id { grade(option.rating) }
            }
        }
    }

    private func grade(_ rating: Rating) {
        guard !exiting, let card else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        store.rate(card.id, grade: rating, mode: options == nil ? .flashcard : .choice)
        withAnimation(reduceMotion ? .easeOut(duration: 0.1) : .interpolatingSpring(stiffness: 230, damping: 29)) {
            exiting = true
            offset = (rating == .again ? -1 : 1) * deckWidth * 1.25
        }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 275))
            guard session.items.first?.cardUuid == card.id else { return }
            session.advance(rating)
            reset()
            if !reduceMotion && !session.items.isEmpty {
                settling = true
                await Task.yield()
                withAnimation(spring) { settling = false }
            }
        }
    }

    private func reset() {
        offset = 0
        showingAnswer = false
        exiting = false
        picked = nil
        prepareChoices()
    }
}

private struct FlipFace: AnimatableModifier {
    var angle: Double
    let reduce: Bool
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }
    func body(content: Content) -> some View {
        content.rotation3DEffect(.degrees(reduce ? 0 : angle), axis: (0, 1, 0), perspective: 0.4)
            .opacity(reduce ? 1 - abs(angle) / 180 : abs(angle) < 90 ? 1 : 0)
    }
}

private struct SessionComplete: View {
    let session: StudySession
    let done: () -> Void
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let finishedAt = session.finishedAt ?? .now
        let seconds = max(1, Int(finishedAt.timeIntervalSince(session.started).rounded()))
        ScrollView {
            VStack(spacing: 24) {
                ZStack {
                    ForEach(0..<10, id: \.self) { i in
                        Glint().fill(i.isMultiple(of: 2) ? Color.sunny : Color.accentColor)
                            .frame(width: 11, height: 17).offset(y: i.isMultiple(of: 3) ? -83 : -68)
                            .rotationEffect(.degrees(36 * Double(i)))
                    }
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 84))
                        .foregroundStyle(Color.accentColor).background(Color.paper, in: Circle())
                }
                .scaleEffect(appeared || reduceMotion ? 1 : 0.45).frame(height: 175)
                Text("Session complete").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("\(session.completed) cards · \(seconds / 60)m \(seconds % 60)s").foregroundStyle(Color.muted)
                HStack {
                    ForEach(Rating.allCases, id: \.self) { rating in
                        VStack(spacing: 6) {
                            Text("\(session.ratings[rating, default: 0])").font(.title.bold()).foregroundStyle(rating.tint)
                            Text(rating.rawValue).font(.caption.weight(.medium))
                        }.frame(maxWidth: .infinity)
                    }
                }.padding(20).panel()
                Button("Back to Practice", action: done).buttonStyle(PrimaryButton())
            }.frame(maxWidth: 500).padding(22).padding(.top, 45).frame(maxWidth: .infinity)
        }.onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(duration: 0.65, bounce: 0.4)) { appeared = true }
        }
    }
}
