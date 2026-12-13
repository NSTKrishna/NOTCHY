import SwiftUI

/// Building blocks for the Settings window: a dark, translucent sidebar layout with rounded
/// cards of rows, in the style of a modern macOS utility.
enum SettingsStyle {
    static let card = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.07)
    static let separator = Color.white.opacity(0.07)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.35)
    static let rowHeight: CGFloat = 50
}

/// A rounded card holding rows, with hairlines between them.
struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content()) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    row
                    if index < rows.count - 1 {
                        Rectangle().fill(SettingsStyle.separator).frame(height: 1).padding(.leading, 20)
                    }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(SettingsStyle.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(SettingsStyle.cardStroke))
    }
}

/// A row: title (and an optional line under it) on the left, a control on the right.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var badge: String?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(title).font(.system(size: 13.5, weight: .medium))
                    if let badge { SettingsBadge(text: badge) }
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(SettingsStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 20)
        .frame(minHeight: SettingsStyle.rowHeight)
        .padding(.vertical, subtitle == nil ? 0 : 6)
    }
}

/// A small grey heading above a card, like "Behavior".
struct SettingsSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(SettingsStyle.secondary)
            .padding(.leading, 20)
            .padding(.top, 10)
    }
}

/// Grey explanatory text under a card.
struct SettingsFootnote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(SettingsStyle.tertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A blue "NEW"-style pill.
struct SettingsBadge: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.accentColor))
    }
}

/// A compact pop-up menu showing the current choice and a chevron, as on the right of a row.
struct SettingsMenu<Value: Hashable & Identifiable>: View {
    let options: [Value]
    let selection: Binding<Value>
    let title: (Value) -> String

    var body: some View {
        Menu {
            Picker("", selection: selection) {
                ForEach(options) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text(title(selection.wrappedValue))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.9))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// A rounded-square icon tile, as in the sidebar.
struct SettingsIconTile: View {
    let systemImage: String
    var size: CGFloat = 26
    var tint: Color = .white

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(.white.opacity(0.1))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(.white.opacity(0.08)))
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: size, height: size)
    }
}

/// A key cap, for the Shortcuts page.
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 8)
            .frame(minWidth: 26, minHeight: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }
}
