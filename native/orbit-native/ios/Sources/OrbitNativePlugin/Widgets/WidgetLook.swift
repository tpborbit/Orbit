#if !targetEnvironment(macCatalyst)
import SwiftUI
import WidgetKit

/// The widgets' look: Orbit's Paper page with its folder tab (or a plain page in the other styles), light and dark.
@available(iOS 17.0, *)
struct OWTheme {
    var look = OWLook()
    var dark = false
    var full = true // false: iPadOS tints the Home Screen, or the Lock Screen: no colours of our own

    var bg: Color { look.night ? Color(ow: "#0f0f12") : look.paper ? Color(ow: dark ? "#212020" : "#faf8f4") : Color(ow: dark ? "#1c1c1e" : "#ffffff") }
    var ink: Color { full ? Color(ow: look.paper ? (dark ? "#f1ede7" : "#2b211b") : dark ? "#f2f2f4" : "#1d1d1f") : .primary }
    var sub: Color { full ? Color(ow: look.paper ? (dark ? "#a69d94" : "#6f635a") : dark ? "#a1a1a8" : "#6a6a70") : .secondary }
    var line: Color { full ? Color(ow: look.paper ? (dark ? "#45403b" : "#d9d2c7") : dark ? "#434347" : "#d6d6db") : .secondary.opacity(0.4) }
    var soft: Color { full ? Color(ow: look.paper ? (dark ? "#302d2b" : "#efebe3") : dark ? "#2d2d30" : "#eeeef1") : .primary.opacity(0.15) }
    var accent: Color { full ? Color(ow: dark ? look.accentDark : look.accent) : .primary }
    var onAccent: Color { OWTheme.light(dark ? look.accentDark : look.accent) ? Color(ow: "#211a16") : .white }
    var rose: Color { full ? Color(ow: dark ? "#4a2a28" : "#f6dedb") : .primary.opacity(0.15) }
    var roseInk: Color { full ? Color(ow: dark ? "#f0a79c" : "#96342b") : .primary }

    func title(_ size: CGFloat) -> Font { look.paper ? .system(size: size, weight: .medium, design: .serif).italic() : .system(size: size, weight: .bold) }

    static func rgb(_ hex: String) -> (Double, Double, Double) {
        let n = UInt32(hex.replacingOccurrences(of: "#", with: "").prefix(6), radix: 16) ?? 0x888888
        return (Double(n >> 16 & 255) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255)
    }
    /// dark letters read better on it
    static func light(_ hex: String) -> Bool { let c = rgb(hex); return 0.299 * c.0 + 0.587 * c.1 + 0.114 * c.2 > 0.56 }
}

@available(iOS 17.0, *)
extension Color {
    init(ow hex: String) { let c = OWTheme.rgb(hex); self.init(red: c.0, green: c.1, blue: c.2) }
}

enum OWTab: Int {
    case today = 0, cards, tasks, exam, plain
}

enum OWSize { case small, medium, large, wide }

/// one widget: the tab hanging from the top edge, and its page under it
@available(iOS 17.0, *)
struct OWPage<Content: View>: View {
    let t: OWTheme
    let tab: OWTab
    let name: String
    @ViewBuilder let content: () -> Content

    private var hex: String { t.look.tabs.indices.contains(tab.rawValue) ? t.look.tabs[tab.rawValue] : "#e0d8cb" }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name.uppercased())
                .font(.system(size: 9, weight: .bold)).kerning(0.9)
                .foregroundStyle(!t.full ? Color.primary : t.look.paper ? (OWTheme.light(hex) ? Color(ow: "#2b211b") : Color(ow: "#f6efe6")) : t.accent)
                .padding(.horizontal, 11)
                .frame(height: 20)
                .background(UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8, style: .continuous).fill(!t.full ? Color.primary.opacity(0.15) : t.look.paper ? Color(ow: hex) : t.accent.opacity(0.16)))
                .accessibilityHidden(true)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 9)
        }
        .padding(.horizontal, 17)
        .padding(.bottom, 14)
        .foregroundStyle(t.ink)
    }
}

/// small capitals over a thin line, as on Orbit's pages
@available(iOS 17.0, *)
struct OWHead: View {
    let t: OWTheme
    let left: String
    var right = ""
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text(left.uppercased())
                Spacer(minLength: 0)
                Text(right.uppercased()).monospacedDigit()
            }
            .font(.system(size: 10, weight: .semibold)).kerning(0.9)
            .lineLimit(1)
            .foregroundStyle(t.sub)
            Rectangle().fill(t.full ? t.ink : Color.primary).frame(height: 0.75)
        }
    }
}

/// as many rows as fit (iPads have widgets of different sizes)
@available(iOS 17.0, *)
struct OWRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let height: CGFloat
    @ViewBuilder let row: (Item) -> Row
    var body: some View {
        GeometryReader { g in
            let n = max(1, Int((g.size.height + 2) / height))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items.prefix(n)) { x in row(x).frame(maxWidth: .infinity, alignment: .leading).frame(height: height) }
            }
        }
    }
}

@available(iOS 17.0, *)
struct OWRing<Inside: View>: View {
    let t: OWTheme
    var part: Double
    var width: CGFloat = 8
    @ViewBuilder let inside: () -> Inside
    var body: some View {
        ZStack {
            Circle().stroke(t.soft, lineWidth: width)
            if part > 0.001 {
                Circle().trim(from: 0, to: min(1, part)).stroke(t.accent, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90)).widgetAccentable()
            }
            inside()
        }
        .padding(width / 2)
    }
}

/// the filled button (and the quiet one): the same everywhere
@available(iOS 17.0, *)
struct OWButtonLook: View {
    let t: OWTheme
    let text: String
    var symbol = ""
    var quiet = false
    var body: some View {
        HStack(spacing: 6) {
            if !symbol.isEmpty { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
            Text(text).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(!t.full ? Color.primary : quiet ? t.ink : t.onAccent)
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(!t.full ? Color.primary.opacity(0.18) : quiet ? t.soft : t.accent))
        .contentShape(Rectangle())
    }
}

/// a tap that opens Orbit somewhere
enum OWLink {
    static func to(_ place: String, _ id: String = "") -> URL {
        var c = URLComponents()
        c.scheme = "com.ponpaul.orbit"
        c.host = "open"
        c.path = "/" + place
        if !id.isEmpty { c.queryItems = [URLQueryItem(name: "id", value: id)] }
        return c.url ?? URL(string: "com.ponpaul.orbit://open/today")!
    }
}
#endif
