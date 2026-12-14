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

    init(_ source: String, style: CardStyle = .sans, size: Font.TextStyle = .body, weight: Font.Weight = .regular) {
        self.source = source
        self.style = style
        self.size = size
        self.weight = weight
    }

    var body: some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let value = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
        Text(value)
            .font(.system(size, design: style.design, weight: weight))
            .lineSpacing(3)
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
