import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import NotchyCore

/// Perch's colours and type. The closed notch stays black (it has to blend with the camera
/// housing); open, a theme can give the notch a coloured body and light, and its surfaces, text
/// and accents follow it.
struct NotchTheme: Equatable, Sendable {
    var accent: Color
    /// Where the accent runs to, for gradient fills (the send button, the input's edge).
    /// The same as `accent` for a flat theme.
    var accentEnd: Color? = nil
    /// Text and symbols drawn on the accent colour.
    var onAccent: Color
    var surface: Color
    var raised: Color
    var hairline: Color
    var primaryText: Color
    var secondaryText: Color
    var tertiaryText: Color
    /// The face replies are set in.
    var proseDesign: Font.Design
    /// Glow colours for the activity indicator, all within the agent's palette:
    /// thinking, reading, planning, writing, terminal.
    var activity: [Color] = []
    /// The open notch's body below the camera band. Black for a flat theme.
    var body: Color = .black
    /// Light washing the open notch's body (and the menu bar panel), as soft glows. None for a
    /// flat theme.
    var glow: [Color] = []

    /// The accent as a fill: a gradient where the theme has one.
    var accentFill: LinearGradient {
        LinearGradient(colors: [accent, accentEnd ?? accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The indicator's colour for what the agent is doing.
    func activityColor(_ kind: NotchActivity.Kind) -> Color {
        let palette = activity.count == 5 ? activity : Array(repeating: accent, count: 5)
        switch kind {
        case .thinking: return palette[0]
        case .reading: return palette[1]
        case .planning: return palette[2]
        case .writing, .responding: return palette[3]
        case .terminal: return palette[4]
        case .success: return accent
        case .failed, .limited: return Color(red: 1.0, green: 0.42, blue: 0.36)
        case .stopped: return secondaryText
        case .waiting: return Color(red: 1.0, green: 0.76, blue: 0.28) // Amber: needs you, in every theme.
        }
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255)
    }

    /// Perch's own world: a midnight body with violet, orchid and teal light, like the northern
    /// lights over the screen's edge. Text is lavender-white, checked for contrast on its surfaces.
    static let aurora: NotchTheme = {
        let violet = hex(0x8B78FF), teal = hex(0x2ED8C8)
        return NotchTheme(
            accent: violet, accentEnd: teal, onAccent: .white,
            surface: hex(0x1A2152).opacity(0.78), raised: hex(0x262E6B).opacity(0.85),
            hairline: hex(0xA8B4FF).opacity(0.16),
            primaryText: hex(0xEEF1FF), secondaryText: hex(0xB9C1EE), tertiaryText: hex(0x8D96CC),
            proseDesign: .default,
            // Thinking violet, reading sky, planning orchid, writing teal, running amber.
            activity: [hex(0xA593FF), hex(0x6FC3FF), hex(0xD38BFF), hex(0x3EE6C8), hex(0xFFC777)],
            body: hex(0x0B1026),
            glow: [hex(0x7C5CFF), hex(0xC86BFF), hex(0x22D3C5)])
    }()

    /// Near-black surfaces with soft white text, as in a dark Dynamic Island.
    static let neutral = NotchTheme(
        accent: Color(white: 0.92), onAccent: .black,
        surface: Color(white: 0.105), raised: Color(white: 0.14), hairline: .white.opacity(0.07),
        primaryText: .white.opacity(0.94), secondaryText: .white.opacity(0.7), tertiaryText: .white.opacity(0.54),
        proseDesign: .default,
        activity: [hex(0xFFC18F), hex(0xFF99A8), hex(0xC299FF), hex(0x82FF9E), hex(0xFFEB85)])

    /// Claude: terracotta accent, warm surfaces, cream text, replies in a serif.
    static let claude: NotchTheme = {
        let cream = Color(red: 0.965, green: 0.945, blue: 0.91)
        return NotchTheme(
            accent: Color(red: 0.851, green: 0.467, blue: 0.341), onAccent: .white,
            surface: Color(red: 0.135, green: 0.118, blue: 0.104), raised: Color(red: 0.19, green: 0.165, blue: 0.145),
            hairline: cream.opacity(0.08),
            primaryText: cream, secondaryText: cream.opacity(0.7), tertiaryText: cream.opacity(0.54),
            proseDesign: .serif,
            // Peach, terracotta, clay, amber, sand.
            activity: [hex(0xF4B48E), hex(0xD97757), hex(0xC9826B), hex(0xE9A25F), hex(0xEFCB93)])
    }()

    /// Codex: indigo accent from its mark, cool surfaces.
    static let codex: NotchTheme = {
        let ice = Color(red: 0.95, green: 0.96, blue: 1.0)
        return NotchTheme(
            accent: Color(red: 0.47, green: 0.50, blue: 1.0), onAccent: .white,
            surface: Color(red: 0.10, green: 0.105, blue: 0.14), raised: Color(red: 0.145, green: 0.15, blue: 0.2),
            hairline: ice.opacity(0.08),
            primaryText: ice.opacity(0.95), secondaryText: ice.opacity(0.7), tertiaryText: ice.opacity(0.54),
            proseDesign: .default,
            // Periwinkle, indigo, violet, sky, lavender.
            activity: [hex(0xA3ABFF), hex(0x7A80FF), hex(0xA98BFF), hex(0x6FB7FF), hex(0xC4C9FF)])
    }()

    static func forAgent(_ agentID: String?) -> NotchTheme {
        switch agentID {
        case "claude-code": .claude
        case "codex": .codex
        default: .neutral
        }
    }
}

private struct NotchThemeKey: EnvironmentKey {
    static let defaultValue = NotchTheme.aurora
}

extension EnvironmentValues {
    var notchTheme: NotchTheme {
        get { self[NotchThemeKey.self] }
        set { self[NotchThemeKey.self] = newValue }
    }
}

/// Hover state for small controls. A `@StateObject` rather than `@State`: from the macOS 27
/// SDK `@State` is a macro whose plugin ships only with Xcode, and NOTCHY builds with the
/// Command Line Tools.
final class HoverState: ObservableObject {
    @Published var isHovering = false
}

/// A small expand/collapse flag, for the same reason as `HoverState`.
final class ToggleState: ObservableObject {
    @Published var isOn = false
}

/// The agent's status light: a small glossy sphere. It breathes while the agent works.
struct StatusOrb: View {
    @Environment(\.notchTheme) private var theme
    var size: CGFloat = 12
    var isWorking = false
    /// Defaults to the theme's accent.
    var color: Color?

    private var tint: Color { color ?? theme.accent }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !isWorking)) { context in
            let phase = isWorking ? (sin(context.date.timeIntervalSinceReferenceDate * 3.2) + 1) / 2 : 1
            Circle()
                .fill(RadialGradient(
                    colors: [tint.opacity(0.98), tint.opacity(0.55), Color(white: 0.25)],
                    center: UnitPoint(x: 0.35, y: 0.3),
                    startRadius: 0,
                    endRadius: size * 0.75
                ))
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .frame(width: size, height: size)
                .shadow(color: tint.opacity(isWorking ? 0.25 + 0.45 * phase : 0.15), radius: isWorking ? 2 + 4 * phase : 2)
                .opacity(isWorking ? 0.7 + 0.3 * phase : 1)
        }
        .frame(width: size, height: size)
    }
}

/// A round dark button with an SF Symbol, as in the notch's header.
struct CircleIconLabel: View {
    @Environment(\.notchTheme) private var theme
    let systemImage: String
    var size: CGFloat = 28
    var hovering = false
    var selected = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(selected ? theme.onAccent : .white.opacity(hovering ? 0.95 : 0.72))
            .frame(width: size, height: size)
            .background(Circle().fill(selected ? theme.accent : (hovering ? theme.accent.opacity(0.28) : .white.opacity(0.09))))
            .contentShape(Circle())
            .animation(.easeOut(duration: 0.15), value: hovering)
            .animation(.easeOut(duration: 0.15), value: selected)
    }
}

struct CircleIconButton: View {
    let systemImage: String
    let help: String
    var isSelected = false
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            CircleIconLabel(systemImage: systemImage, hovering: hover.isHovering, selected: isSelected)
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .help(help)
        .accessibilityLabel(Text(help.components(separatedBy: "  ").first ?? help))
    }
}

/// A borderless symbol button for the input bar (microphone, attach).
struct BareIconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(hover.isHovering ? 0.95 : 0.6))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .help(help)
        .accessibilityLabel(Text(help.components(separatedBy: "  ").first ?? help))
    }
}

/// A small text button with a symbol, for "Copy" and "Regenerate".
struct SmallActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: .medium))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.white.opacity(hover.isHovering ? 0.9 : 0.45))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

/// "Copy" that briefly says "Copied".
struct CopyButton: View {
    let text: () -> String
    @StateObject private var copied = ToggleState()

    var body: some View {
        SmallActionButton(title: copied.isOn ? "Copied" : "Copy",
                          systemImage: copied.isOn ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(), forType: .string)
            copied.isOn = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                copied.isOn = false
            }
        }
    }
}

/// A faint grain, so dark surfaces read as material rather than flat fill.
enum GrainTexture {
    @MainActor static let image: NSImage = {
        let size = 96
        var pixels = [UInt8](repeating: 0, count: size * size)
        var seed: UInt32 = 0x9E3779B9
        for index in pixels.indices {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            pixels[index] = UInt8(truncatingIfNeeded: seed)
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8,
                            bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return NSImage(cgImage: image, size: NSSize(width: size / 2, height: size / 2))
    }()
}

struct GrainOverlay: View {
    var opacity: Double = 0.07

    var body: some View {
        Image(nsImage: GrainTexture.image)
            .resizable(resizingMode: .tile)
            .opacity(opacity)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}

/// Lays children out left to right, wrapping onto new lines: for attachment chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(subviews, width: bounds.width) {
            var x = alignment == .trailing ? bounds.maxX - line.width : bounds.minX
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = [Line()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = lines[lines.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if lines[lines.count - 1].width + extra > width, !lines[lines.count - 1].indices.isEmpty {
                lines.append(Line())
            }
            let isFirst = lines[lines.count - 1].indices.isEmpty
            lines[lines.count - 1].indices.append(index)
            lines[lines.count - 1].width += isFirst ? size.width : size.width + spacing
            lines[lines.count - 1].height = max(lines[lines.count - 1].height, size.height)
        }
        return lines.filter { !$0.indices.isEmpty }
    }
}

/// An attached file in the composer or a sent message: pictures as a square preview, other files
/// as a card with their icon, name and kind. A remove button sits in the corner when it can be removed.
struct AttachmentTile: View {
    @Environment(\.notchTheme) private var theme
    let url: URL
    var side: CGFloat = 54
    var onRemove: (() -> Void)?
    @StateObject private var hover = HoverState()

    var body: some View {
        let thumbnail = FileThumbnails.thumbnail(for: url)
        let corner = RoundedRectangle(cornerRadius: side > 44 ? 11 : 8, style: .continuous)
        Group {
            if thumbnail.isPicture {
                Image(nsImage: thumbnail.image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipShape(corner)
            } else {
                HStack(spacing: 8) {
                    Image(nsImage: thumbnail.image)
                        .resizable()
                        .frame(width: side * 0.56, height: side * 0.56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(url.lastPathComponent)
                            .font(.system(size: side > 44 ? 12 : 11, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(FileThumbnails.kind(of: url))
                            .font(.system(size: side > 44 ? 10.5 : 10))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: 150, alignment: .leading)
                }
                .padding(.leading, 8)
                .padding(.trailing, onRemove == nil ? 10 : 22)
                .frame(height: side)
                .background(corner.fill(Color.white.opacity(0.07)))
            }
        }
        .overlay(corner.strokeBorder(Color.white.opacity(hover.isHovering ? 0.22 : 0.1)))
        .overlay(alignment: .topTrailing) {
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 7.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.black.opacity(hover.isHovering ? 0.85 : 0.6)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.25)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(4)
                .help("Remove")
            }
        }
        .contentShape(corner)
        .onHover { hover.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
        .help(url.path)
    }
}

/// Small previews for attached files: the picture itself for images, the Finder icon otherwise.
@MainActor
enum FileThumbnails {
    struct Thumbnail {
        let image: NSImage
        let isPicture: Bool
    }

    private static var cache: [URL: Thumbnail] = [:]

    static func thumbnail(for url: URL) -> Thumbnail {
        if let cached = cache[url] { return cached }
        var result = Thumbnail(image: NSWorkspace.shared.icon(forFile: url.path), isPicture: false)
        // A downscaled copy, decoded once (and turned upright), rather than a full-size image per tile.
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: 240,
           ] as CFDictionary) {
            result = Thumbnail(image: NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height)),
                               isPicture: true)
        }
        cache[url] = result
        return result
    }

    /// "PDF document · 2 MB", "Folder".
    static func kind(of url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey, .fileSizeKey, .isDirectoryKey])
        let kind = values?.localizedTypeDescription ?? (url.pathExtension.isEmpty ? "File" : url.pathExtension.uppercased())
        guard values?.isDirectory != true, let size = values?.fileSize else { return kind }
        return kind + " · " + ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}
