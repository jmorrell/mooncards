import SwiftUI

extension Color {
    private static func adaptive(_ light: UInt, _ dark: UInt) -> Color {
        Color(uiColor: UIColor { traits in
            let n = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255,
                           blue: CGFloat(n & 255) / 255, alpha: 1)
        })
    }
    static let canvas = adaptive(0xF5F7F5, 0x101412)
    static let paper = adaptive(0xFFFFFF, 0x1C211F)
    static let ink = adaptive(0x16261E, 0xF3F8F5)
    static let pine = adaptive(0x087440, 0x63DF95)
    static let mist = adaptive(0xE2F4E9, 0x193B2A)
    static let rule = adaptive(0xDEE5DF, 0x343D37)
    static let muted = adaptive(0x64736B, 0xA4B3A9)
    static let sunny = adaptive(0xF8BA44, 0xFFD36D)
    static let sea = adaptive(0x2869B2, 0x74B7FF)
    static let ember = adaptive(0xBD4248, 0xFF8B8B)
    static let honey = adaptive(0xA8630E, 0xFFBD69)
}

extension Rating {
    var tint: Color {
        switch self {
        case .again: .ember
        case .hard: .honey
        case .good: .pine
        case .easy: .sea
        }
    }
}

extension CardStyle {
    var design: Font.Design {
        switch self {
        case .sans: .default
        case .serif: .serif
        case .mono: .monospaced
        }
    }
}

struct MarkdownText: View {
    let source: String
    var style: CardStyle = .sans
    var size: Font.TextStyle = .body
    var weight: Font.Weight = .regular
    private let doc: MarkdownDoc

    init(_ source: String, style: CardStyle = .sans, size: Font.TextStyle = .body, weight: Font.Weight = .regular) {
        self.source = source
        self.style = style
        self.size = size
        self.weight = weight
        self.doc = MoonCore.parseMarkdown(source)
    }

    var body: some View {
        MarkdownBlocksView(blocks: doc.blocks, style: style, size: size, weight: weight)
            .foregroundStyle(Color.ink)
    }
}

private func safeHttpURL(_ raw: String) -> URL? {
    guard let url = URL(string: raw),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let host = url.host, !host.isEmpty else { return nil }
    return url
}

private func markdownPlainText(_ nodes: [MarkdownInline]) -> String {
    nodes.map { node in
        switch node {
        case .text(let value): value
        case .strong(let children), .em(let children), .strike(let children):
            markdownPlainText(children)
        case .code(let value): value
        case .link(_, let children): markdownPlainText(children)
        case .image(let alt, _): alt
        case .lineBreak: "\n"
        }
    }.joined()
}

private func markdownInlineText(_ nodes: [MarkdownInline], size: Font.TextStyle) -> Text {
    nodes.reduce(Text(verbatim: "")) { partial, node in
        partial + markdownInlineNodeText(node, size: size)
    }
}

private func markdownInlineNodeText(_ node: MarkdownInline, size: Font.TextStyle) -> Text {
    switch node {
    case .text(let value):
        return Text(value)
    case .strong(let children):
        return markdownInlineText(children, size: size).bold()
    case .em(let children):
        return markdownInlineText(children, size: size).italic()
    case .strike(let children):
        return markdownInlineText(children, size: size).strikethrough()
    case .code(let value):
        return Text(value)
            .font(.system(size, design: .monospaced))
            .foregroundColor(Color.pine)
    case .link(let url, let children):
        if let target = safeHttpURL(url) {
            var attributed = AttributedString(markdownPlainText(children))
            attributed.link = target
            attributed.foregroundColor = Color.accentColor
            return Text(attributed).underline()
        }
        return markdownInlineText(children, size: size)
    case .image(let alt, _):
        return Text(alt)
    case .lineBreak:
        return Text("\n")
    }
}

private enum MarkdownInlineSegment: Identifiable {
    case text(Int, [MarkdownInline])
    case image(Int, alt: String, url: String)

    var id: Int {
        switch self {
        case .text(let id, _), .image(let id, _, _): id
        }
    }
}

private func markdownSegments(_ nodes: [MarkdownInline]) -> [MarkdownInlineSegment] {
    var segments: [MarkdownInlineSegment] = []
    var pending: [MarkdownInline] = []
    var index = 0
    func flush() {
        guard !pending.isEmpty else { return }
        segments.append(.text(index, pending))
        index += 1
        pending.removeAll()
    }
    for node in nodes {
        if case .image(let alt, let url) = node {
            flush()
            segments.append(.image(index, alt: alt, url: url))
            index += 1
        } else {
            pending.append(node)
        }
    }
    flush()
    return segments
}

private struct MarkdownParagraphView: View {
    let nodes: [MarkdownInline]
    let style: CardStyle
    let size: Font.TextStyle
    let weight: Font.Weight

    private var hasImages: Bool {
        nodes.contains { node in
            if case .image = node { return true }
            return false
        }
    }

    var body: some View {
        if hasImages {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(markdownSegments(nodes)) { segment in
                    switch segment {
                    case .text(_, let run):
                        markdownInlineText(run, size: size)
                            .font(.system(size, design: style.design, weight: weight))
                            .lineSpacing(3)
                    case .image(_, let alt, let url):
                        MarkdownImageView(alt: alt, url: url, style: style, size: size, weight: weight)
                    }
                }
            }
        } else {
            markdownInlineText(nodes, size: size)
                .font(.system(size, design: style.design, weight: weight))
                .lineSpacing(3)
        }
    }
}

private struct MarkdownImageView: View {
    let alt: String
    let url: String
    let style: CardStyle
    let size: Font.TextStyle
    let weight: Font.Weight

    var body: some View {
        if let target = safeHttpURL(url) {
            AsyncImage(url: target) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 340, maxHeight: 240, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                case .failure:
                    placeholder(systemImage: "photo")
                case .empty:
                    ProgressView()
                @unknown default:
                    placeholder(systemImage: "photo")
                }
            }
        } else {
            placeholder(systemImage: "photo")
        }
    }

    private func placeholder(systemImage: String) -> some View {
        Label(alt.isEmpty ? "Image" : alt, systemImage: systemImage)
            .font(.system(size, design: style.design, weight: weight))
            .foregroundStyle(Color.muted)
            .padding(.vertical, 4)
    }
}

private struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]
    let style: CardStyle
    let size: Font.TextStyle
    let weight: Font.Weight

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
    }

    private func headingStyle(_ level: Int) -> Font.TextStyle {
        switch level {
        case 1: .title
        case 2: .title2
        case 3: .title3
        case 4: .headline
        case 5: .subheadline
        default: .body
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .paragraph(let children):
            MarkdownParagraphView(nodes: children, style: style, size: size, weight: weight)

        case .heading(let level, let children):
            markdownInlineText(children, size: headingStyle(level))
                .font(.system(headingStyle(level), design: style.design, weight: .bold))
                .lineSpacing(2)

        case .codeBlock(let lang, let code):
            VStack(alignment: .leading, spacing: 4) {
                if let lang, !lang.isEmpty {
                    Text(lang)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.muted)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Color.ink)
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.rule.opacity(0.8))
            }

        case .blockquote(let inner):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.pine.opacity(0.65))
                    .frame(width: 3)
                AnyView(MarkdownBlocksView(blocks: inner, style: style, size: size, weight: weight))
            }
            .padding(.vertical, 2)

        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•")
                            .font(.system(size, design: style.design, weight: .bold))
                            .foregroundStyle(Color.pine)
                        markdownInlineText(item, size: size)
                            .font(.system(size, design: style.design, weight: weight))
                            .lineSpacing(2)
                    }
                }
            }

        case .orderedList(let start, let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(start + offset).")
                            .font(.system(size, design: .rounded, weight: .semibold))
                            .foregroundStyle(Color.pine)
                        markdownInlineText(item, size: size)
                            .font(.system(size, design: style.design, weight: weight))
                            .lineSpacing(2)
                    }
                }
            }

        case .table(let headers, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach(Array(headers.enumerated()), id: \.offset) { _, cell in
                            markdownInlineText(cell, size: size)
                                .font(.system(size, design: style.design, weight: .bold))
                        }
                    }
                    Divider()
                        .gridCellUnsizedAxes(.horizontal)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(0..<headers.count, id: \.self) { column in
                                if column < row.count {
                                    markdownInlineText(row[column], size: size)
                                        .font(.system(size, design: style.design, weight: weight))
                                } else {
                                    Text("")
                                }
                            }
                        }
                    }
                }
                .padding(10)
            }
            .background(Color.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.rule.opacity(0.8))
            }

        case .horizontalRule:
            Rectangle()
                .fill(Color.rule)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }
}

struct Glint: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for point in [CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.midX, y: rect.maxY),
                      CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.midX, y: rect.minY)] {
            path.addQuadCurve(to: point, control: center)
        }
        return path
    }
}

struct DeckMark: View {
    var size: CGFloat = 88
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.14)
                .fill(Color.green.opacity(0.28).gradient)
                .rotationEffect(.degrees(-21))
                .offset(x: -size * 0.12, y: size * 0.06)
            RoundedRectangle(cornerRadius: size * 0.14)
                .fill(LinearGradient(colors: [.accentColor, Color(red: 0.02, green: 0.48, blue: 0.27)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { Glint().fill(.white).frame(width: size * 0.44, height: size * 0.51) }
                .rotationEffect(.degrees(10))
                .offset(x: size * 0.12)
                .shadow(color: .green.opacity(0.18), radius: 7, y: 6)
            Glint().fill(Color.sunny).frame(width: size * 0.23, height: size * 0.26)
                .offset(x: size * 0.68, y: -size * 0.4)
            Glint().fill(Color.pine).frame(width: size * 0.14, height: size * 0.16)
                .offset(x: -size * 0.71, y: -size * 0.32)
        }
        .frame(width: size * 0.72, height: size * 0.94)
        .frame(width: size * 1.6, height: size * 1.2)
        .accessibilityHidden(true)
    }
}

struct StudyBackground: View {
    var body: some View {
        LinearGradient(colors: [.mist.opacity(0.85), .canvas, .canvas], startPoint: .top, endPoint: .bottom)
            .background(Color.canvas).ignoresSafeArea()
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 55)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color.accentColor, Color(red: 0.04, green: 0.55, blue: 0.26)],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color.accentColor.opacity(0.21), radius: 10, y: 5)
            }
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct PaperPanel: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.paper)
                .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.rule.opacity(0.8)) }
                .shadow(color: .black.opacity(0.035), radius: 7, y: 3)
        }
    }
}

extension View {
    func panel(_ radius: CGFloat = 22) -> some View { modifier(PaperPanel(radius: radius)) }

    func overline() -> some View {
        font(.system(.caption, design: .rounded, weight: .bold))
            .tracking(1.35).foregroundStyle(Color.muted).textCase(.uppercase)
    }
}

struct TagStrip: View {
    let tags: [String]
    var body: some View {
        if !tags.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(tags, id: \.self) { tag in
                        Text("#\(tag)").font(.caption.weight(.semibold)).foregroundStyle(Color.pine)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(Color.mist, in: Capsule())
                    }
                }
            }.scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CopyButton: View {
    let value: String
    var label = "Copy for LLM"
    var showLabel = false
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = value
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            copied = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
                if showLabel { Text(copied ? "Copied" : label) }
            }
            .frame(minWidth: 34, minHeight: 38).contentShape(Rectangle())
        }
        .accessibilityLabel(copied ? "Copied" : label)
        .overlay(alignment: .bottom) {
            if copied && !showLabel {
                Label("Copied", systemImage: "checkmark").font(.caption.bold()).fixedSize()
                    .padding(8).foregroundStyle(.white).background(Color.black.opacity(0.86), in: Capsule())
                    .offset(y: 28).allowsHitTesting(false)
            }
        }
        .zIndex(copied ? 10 : 0)
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.3)); copied = false } catch {}
        }
    }
}

struct LastSyncLabel: View {
    let timestamp: String?
    var body: some View {
        if let time = Wire.date(timestamp) {
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                Text(time.formatted(.relative(presentation: .named)))
            }
        }
        else { Text("Never") }
    }
}
