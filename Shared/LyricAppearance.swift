import SwiftUI
import UIKit
import CoreText
import AppIntents

enum LyricFace: String, Codable, CaseIterable, AppEnum {
    case system, rounded, serif, mono
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Font"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .system: "System", .rounded: "Rounded", .serif: "Serif", .mono: "Monospaced"
    ]
    var name: String {
        switch self { case .system: return "System"; case .rounded: return "Rounded"; case .serif: return "Serif"; case .mono: return "Monospaced" }
    }
    var design: UIFontDescriptor.SystemDesign {
        switch self { case .system: return .default; case .rounded: return .rounded; case .serif: return .serif; case .mono: return .monospaced }
    }
}

enum LyricInk: String, Codable, CaseIterable, AppEnum {
    case automatic, gold, mint, sky, rose
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Text colour"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Automatic", .gold: "Gold", .mint: "Mint", .sky: "Blue", .rose: "Pink"
    ]
    var name: String {
        switch self { case .automatic: return "Automatic"; case .gold: return "Gold"; case .mint: return "Mint"; case .sky: return "Blue"; case .rose: return "Pink" }
    }
    /// `dark` means the text sits on a dark background.
    func color(dark: Bool) -> UIColor {
        switch self {
        case .automatic: return dark ? .white : .black
        case .gold: return dark ? .systemYellow : UIColor(red: 0.48, green: 0.31, blue: 0, alpha: 1)
        case .mint: return dark ? .systemMint : UIColor(red: 0, green: 0.37, blue: 0.27, alpha: 1)
        case .sky: return dark ? .systemTeal : .systemBlue
        case .rose: return dark ? .systemPink : .systemRed
        }
    }
}

/// How many lyric lines are shown at once.
enum LyricLayout: String, Codable, CaseIterable, AppEnum {
    case single, lineAndNext, threeLines, verse
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Lyric layout"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .single: "Current line", .lineAndNext: "Current + next line", .threeLines: "Three lines", .verse: "Whole verse"
    ]
    var name: String {
        switch self {
        case .single: return "Current line"
        case .lineAndNext: return "Current + next line"
        case .threeLines: return "Three lines (previous, current, next)"
        case .verse: return "Whole verse"
        }
    }
}

/// What happens to a line that is longer than the card is wide.
enum LyricOverflow: String, Codable, CaseIterable, AppEnum {
    case wrap, shrink, pages
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Long lines"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .wrap: "Wrap text", .shrink: "One line, shrink to fit", .pages: "Split into timed pages"
    ]
    var name: String {
        switch self {
        case .wrap: return "Wrap onto more lines"
        case .shrink: return "Keep on one line, shrink to fit"
        case .pages: return "Split into timed pages"
        }
    }
}

/// What the Live Activity shows in the Dynamic Island while you use other apps.
enum IslandStyle: String, Codable, CaseIterable {
    case icons, hidden
    var name: String { self == .icons ? "Icons" : "Hidden" }
}

enum LyricAlign: String, Codable, CaseIterable {
    case leading, center
    var name: String { self == .leading ? "Left" : "Centre" }
    var text: TextAlignment { self == .leading ? .leading : .center }
    var horizontal: HorizontalAlignment { self == .leading ? .leading : .center }
    var frame: Alignment { self == .leading ? .leading : .center }
}

/// A colour that can be saved with the settings.
struct RGBA: Codable, Hashable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(_ color: Color) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        r = min(1, max(0, Double(red)))
        g = min(1, max(0, Double(green)))
        b = min(1, max(0, Double(blue)))
    }

    var color: Color { Color(red: r, green: g, blue: b) }
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

/// Shape of gradient backgrounds (presets and custom).
enum GradientType: String, Codable, CaseIterable {
    case linear, radial, angular
    var name: String {
        switch self { case .linear: return "Linear"; case .radial: return "Radial"; case .angular: return "Angular" }
    }
}

/// Direction of linear gradients.
enum GradientDirection: String, Codable, CaseIterable {
    case diagonalDown, topToBottom, leftToRight, diagonalUp
    var name: String {
        switch self {
        case .diagonalDown: return "↘︎"
        case .topToBottom: return "↓"
        case .leftToRight: return "→"
        case .diagonalUp: return "↗︎"
        }
    }
    var points: (start: UnitPoint, end: UnitPoint) {
        switch self {
        case .diagonalDown: return (.topLeading, .bottomTrailing)
        case .topToBottom: return (.top, .bottom)
        case .leftToRight: return (.leading, .trailing)
        case .diagonalUp: return (.bottomLeading, .topTrailing)
        }
    }
}

/// Background of every lyric and Now Playing card.
enum CardBackground: String, Codable, CaseIterable, AppEnum {
    case system, glass, frost
    case midnight, ocean, forest, plum, graphite, crimson, customColor
    case aurora, sunset, lagoon, berry, ember, dusk, customGradient

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Card background"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .system: "System", .glass: "Glass", .frost: "Frost",
        .midnight: "Midnight", .ocean: "Ocean", .forest: "Forest", .plum: "Plum", .graphite: "Graphite", .crimson: "Crimson",
        .customColor: "Custom colour",
        .aurora: "Aurora", .sunset: "Sunset", .lagoon: "Lagoon", .berry: "Berry", .ember: "Ember", .dusk: "Dusk",
        .customGradient: "Custom gradient"
    ]

    /// The five choices of the "Type" control.
    enum Kind: String, CaseIterable {
        case system, glass, frost, solid, gradient
        var name: String {
            switch self { case .system: return "System"; case .glass: return "Glass"; case .frost: return "Frost"; case .solid: return "Colour"; case .gradient: return "Gradient" }
        }
        var usesMaterial: Bool { self == .system || self == .glass || self == .frost }
    }

    var kind: Kind {
        switch self {
        case .system: return .system
        case .glass: return .glass
        case .frost: return .frost
        case .midnight, .ocean, .forest, .plum, .graphite, .crimson, .customColor: return .solid
        default: return .gradient
        }
    }

    static func presets(_ kind: Kind) -> [CardBackground] {
        switch kind {
        case .solid: return [.midnight, .ocean, .forest, .plum, .graphite, .crimson]
        case .gradient: return [.aurora, .sunset, .lagoon, .berry, .ember, .dusk]
        default: return []
        }
    }

    var name: String {
        switch self {
        case .system: return "System"
        case .glass: return "Glass"
        case .frost: return "Frost"
        case .midnight: return "Midnight"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .plum: return "Plum"
        case .graphite: return "Graphite"
        case .crimson: return "Crimson"
        case .customColor: return "Custom"
        case .aurora: return "Aurora"
        case .sunset: return "Sunset"
        case .lagoon: return "Lagoon"
        case .berry: return "Berry"
        case .ember: return "Ember"
        case .dusk: return "Dusk"
        case .customGradient: return "Custom"
        }
    }

    /// Preset colours (custom ones live in LyricAppearance).
    var preset: [RGBA] {
        switch self {
        case .system, .glass, .frost, .customColor, .customGradient: return []
        case .midnight: return [RGBA(0.06, 0.09, 0.17)]
        case .ocean: return [RGBA(0.02, 0.23, 0.40)]
        case .forest: return [RGBA(0.05, 0.25, 0.17)]
        case .plum: return [RGBA(0.28, 0.10, 0.33)]
        case .graphite: return [RGBA(0.16, 0.17, 0.19)]
        case .crimson: return [RGBA(0.42, 0.06, 0.12)]
        case .aurora: return [RGBA(0.05, 0.38, 0.42), RGBA(0.25, 0.12, 0.47)]
        case .sunset: return [RGBA(0.85, 0.33, 0.20), RGBA(0.45, 0.10, 0.40)]
        case .lagoon: return [RGBA(0.00, 0.47, 0.60), RGBA(0.03, 0.18, 0.37)]
        case .berry: return [RGBA(0.62, 0.10, 0.38), RGBA(0.22, 0.07, 0.36)]
        case .ember: return [RGBA(0.55, 0.20, 0.02), RGBA(0.22, 0.04, 0.04)]
        case .dusk: return [RGBA(0.19, 0.24, 0.48), RGBA(0.62, 0.32, 0.45)]
        }
    }
}

/// A gradient of the chosen type and direction.
struct GradientFill: View {
    let colors: [Color]
    let type: GradientType
    let direction: GradientDirection
    var body: some View {
        switch type {
        case .linear:
            LinearGradient(colors: colors, startPoint: direction.points.start, endPoint: direction.points.end)
        case .radial:
            EllipticalGradient(colors: colors, center: .center)
        case .angular:
            AngularGradient(colors: colors + [colors.first ?? .black], center: .center)
        }
    }
}

/// Fills a card (widget container, Live Activity, preview) with the chosen background.
struct CardBackdrop: View {
    let style: LyricAppearance
    var body: some View {
        switch style.background {
        case .system:
            Rectangle().fill(.background)
        case .glass:
            Rectangle().fill(.ultraThinMaterial)
        case .frost:
            ZStack {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(Color.white.opacity(0.45))
            }
        default:
            let colors = style.fill.map(\.color)
            if colors.count > 1 {
                GradientFill(colors: colors, type: style.gradientType, direction: style.gradientDirection)
            } else {
                Rectangle().fill(colors.first ?? .black)
            }
        }
    }
}

struct LyricAppearance: Codable, Hashable {
    var points = 18
    var face = LyricFace.system
    var ink = LyricInk.automatic
    // Positive means show the cue earlier than the timestamp in the LRC.
    var advanceMS = 0
    var layout = LyricLayout.lineAndNext
    var overflow = LyricOverflow.wrap
    var align = LyricAlign.leading
    var background = CardBackground.system
    var showTitle = true
    var island = IslandStyle.icons
    var customColor = RGBA(0.10, 0.20, 0.35)
    var gradientColors = [RGBA(0.95, 0.45, 0.20), RGBA(0.55, 0.15, 0.55)]
    var gradientType = GradientType.linear
    var gradientDirection = GradientDirection.diagonalDown
    static let key = "lyrics.appearance.v1"

    init() {}

    // Settings saved by older versions miss the newer fields: keep what exists.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = LyricAppearance()
        points = (try? c.decodeIfPresent(Int.self, forKey: .points)) ?? base.points
        face = (try? c.decodeIfPresent(LyricFace.self, forKey: .face)) ?? base.face
        ink = (try? c.decodeIfPresent(LyricInk.self, forKey: .ink)) ?? base.ink
        advanceMS = (try? c.decodeIfPresent(Int.self, forKey: .advanceMS)) ?? base.advanceMS
        layout = (try? c.decodeIfPresent(LyricLayout.self, forKey: .layout)) ?? base.layout
        overflow = (try? c.decodeIfPresent(LyricOverflow.self, forKey: .overflow)) ?? base.overflow
        align = (try? c.decodeIfPresent(LyricAlign.self, forKey: .align)) ?? base.align
        background = (try? c.decodeIfPresent(CardBackground.self, forKey: .background)) ?? base.background
        showTitle = (try? c.decodeIfPresent(Bool.self, forKey: .showTitle)) ?? base.showTitle
        island = (try? c.decodeIfPresent(IslandStyle.self, forKey: .island)) ?? base.island
        customColor = (try? c.decodeIfPresent(RGBA.self, forKey: .customColor)) ?? base.customColor
        let saved = (try? c.decodeIfPresent([RGBA].self, forKey: .gradientColors)) ?? base.gradientColors
        gradientColors = saved.count >= 2 ? Array(saved.prefix(3)) : base.gradientColors
        gradientType = (try? c.decodeIfPresent(GradientType.self, forKey: .gradientType)) ?? base.gradientType
        gradientDirection = (try? c.decodeIfPresent(GradientDirection.self, forKey: .gradientDirection)) ?? base.gradientDirection
    }

    /// Colours of a colour or gradient card.
    var fill: [RGBA] {
        switch background {
        case .customColor: return [customColor]
        case .customGradient: return gradientColors
        default: return background.preset
        }
    }

    /// Whether text on this card should be light. `systemDark` is the current colour scheme.
    func isDark(systemDark: Bool) -> Bool {
        switch background {
        case .system, .glass: return systemDark
        case .frost: return false
        default:
            let colors = fill
            guard !colors.isEmpty else { return true }
            return colors.map(\.luminance).reduce(0, +) / Double(colors.count) < 0.6
        }
    }

    /// Tint for the Live Activity on the Lock Screen (the system draws it over its own material).
    var activityTint: Color? {
        switch background {
        case .system: return nil
        case .glass: return Color.black.opacity(0.18)
        case .frost: return Color.white.opacity(0.62)
        default: return (fill.first?.color ?? .black).opacity(0.92)
        }
    }

    /// Gradients need a drawn background; the Lock Screen tint only takes one colour.
    var drawsInActivity: Bool { background.kind == .gradient }

    static func load(from store: UserDefaults) -> Self {
        guard let data = store.data(forKey: key) else { return .init() }
        return decode(data)
    }

    static func decode(_ data: Data?) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else { return .init() }
        return value
    }

    var design: Font.Design {
        switch face {
        case .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    var size: CGFloat { CGFloat(min(32, max(12, points))) }

    var withoutTitle: Self {
        var copy = self
        copy.showTitle = false
        return copy
    }

    var swiftFont: Font { .system(size: size, weight: .semibold, design: design) }

    func font(scale: CGFloat = 1) -> UIFont {
        let size = self.size * scale
        let base = UIFont.systemFont(ofSize: size, weight: .semibold)
        return UIFont(descriptor: base.fontDescriptor.withDesign(face.design) ?? base.fontDescriptor, size: size)
    }
}

/// Lyric lines that always fit their card. Instead of cutting a line off with "…",
/// it first drops the surrounding lines, then shrinks the text.
struct LyricLinesView: View {
    let lines: [String]
    let focus: Int
    let style: LyricAppearance
    let dark: Bool

    private var ink: Color { Color(uiColor: style.ink.color(dark: dark)) }
    private var faint: Color { (dark ? Color.white : Color.black).opacity(0.58) }

    var body: some View {
        let all = lines.isEmpty ? ["♪"] : lines
        let at = min(max(0, focus), all.count - 1)
        let around = Array(all[max(0, at - 1)...min(all.count - 1, at + 1)])
        let aroundFocus = at > 0 ? 1 : 0
        ViewThatFits(in: .vertical) {
            stack(all, focus: at, shrink: false)
            if all.count > 3 { stack(around, focus: aroundFocus, shrink: false) }
            if all.count > 1 { stack([all[at]], focus: 0, shrink: false) }
            stack([all[at]], focus: 0, shrink: true)
        }
        .frame(maxWidth: .infinity, alignment: style.align.frame)
    }

    @ViewBuilder
    private func stack(_ shown: [String], focus: Int, shrink: Bool) -> some View {
        VStack(alignment: style.align.horizontal, spacing: 3) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, text in
                line(text, current: index == focus, shrink: shrink)
            }
        }
    }

    @ViewBuilder
    private func line(_ text: String, current: Bool, shrink: Bool) -> some View {
        let single = style.overflow == .shrink
        Text(verbatim: text)
            .font(current ? style.swiftFont : .system(size: max(11, style.size * 0.72), weight: .medium, design: style.design))
            .foregroundStyle(current ? ink : faint)
            .multilineTextAlignment(style.align.text)
            .lineLimit(single ? 1 : nil)
            .minimumScaleFactor(single || shrink ? 0.3 : 1)
            .allowsTightening(true)
            .fixedSize(horizontal: false, vertical: !(single || shrink))
            .frame(maxWidth: .infinity, alignment: style.align.frame)
    }
}

/// The lyric card used by the Live Activity, the widgets and the in-app preview.
struct LyricCardContent: View {
    let state: LyricActivity.ContentState
    let style: LyricAppearance
    var stale = false
    /// Fill the whole card (widgets, preview). The Live Activity grows with its text instead.
    var fill = false
    @Environment(\.colorScheme) var scheme

    var body: some View {
        let dark = style.isDark(systemDark: scheme == .dark)
        let shown: [String] = stale ? ["Waiting for sync… tap ⟳"] : state.visible.lines
        let focus: Int = stale ? 0 : state.visible.focus
        VStack(alignment: style.align.horizontal, spacing: 4) {
            if style.showTitle {
                HStack(spacing: 4) {
                    Image(systemName: "quote.bubble")
                    Text(verbatim: [state.title, state.artist ?? ""].filter { !$0.isEmpty }.joined(separator: " — "))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle((dark ? Color.white : Color.black).opacity(0.62))
                .frame(maxWidth: .infinity, alignment: style.align.frame)
            }
            LyricLinesView(lines: shown, focus: focus, style: style, dark: dark)
        }
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .top)
        .accessibilityElement(children: .combine)
    }
}

// Split at typographic line breaks, retaining grapheme clusters even for
// unspaced scripts. Each page occupies part of the original LRC cue interval.
extension LyricPlan {
    func presented(style: LyricAppearance, width: CGFloat, rows: Int) -> Self {
        let advance = Double(style.advanceMS) / 1000
        guard style.overflow == .pages else {
            // Only apply the timing correction; the view wraps or shrinks.
            let shifted = lines.map { LyricLine(at: max(0, $0.at - advance), text: $0.text) }
            return .init(title: title, lines: shifted, duration: duration, position: position, measured: measured,
                         playing: playing, artist: artist, source: source)
        }
        let font = style.font()
        var paged: [LyricLine] = []
        for (index, line) in lines.enumerated() {
            let start = line.at - advance
            let end = min(duration, (index + 1 < lines.count ? lines[index + 1].at - advance : duration))
            guard end > 0, end > start else { continue }
            let text = line.text as NSString
            var pages: [String] = []
            let attr = NSAttributedString(string: line.text, attributes: [.font: font])
            let typesetter = CTTypesetterCreateWithAttributedString(attr as CFAttributedString)
            var cursor = 0
            while cursor < text.length {
                var wrapped: [String] = []
                for _ in 0..<max(1, rows) where cursor < text.length {
                    let suggested = CTTypesetterSuggestLineBreak(typesetter, cursor, Double(max(24, width)))
                    let count = max(suggested, text.rangeOfComposedCharacterSequence(at: cursor).length)
                    let slice = text.substring(with: NSRange(location: cursor, length: count))
                    wrapped.append(slice.trimmingCharacters(in: .whitespaces))
                    cursor += count
                }
                pages.append(wrapped.joined(separator: "\n"))
            }
            if pages.isEmpty { pages = [""] }
            for (page, body) in pages.enumerated() {
                let t = start + (end - start) * Double(page) / Double(pages.count)
                let next = start + (end - start) * Double(page + 1) / Double(pages.count)
                if next > 0 { paged.append(.init(at: max(0, t), text: body)) }
            }
        }
        return .init(title: title, lines: paged, duration: duration, position: position, measured: measured,
                     playing: playing, artist: artist, source: source)
    }

    func nextBoundary(after now: Date) -> Date? {
        guard playing else { return nil }
        let second = seconds(at: now)
        guard second < duration else { return nil }
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].at <= second + 0.001 { low = mid + 1 } else { high = mid }
        }
        let next = low < lines.count ? min(duration, lines[low].at) : duration
        return measured.addingTimeInterval(next - position)
    }
}
