import SwiftUI

/// Shared text styles. AppTypographyPolicy owns the Dynamic Type bounds.
enum RailTextRole {
    case secondary
    case tertiary
    case cardTitle
}

/// SF Symbol sizes shared by controls and inline icons.
enum RailGlyph {
    case control
    case mapControl
    case inline
}

extension View {
    @ViewBuilder
    func railText(_ role: RailTextRole) -> some View {
        switch role {
        case .secondary: font(.subheadline).foregroundStyle(.secondary)
        case .tertiary: font(.caption).foregroundStyle(.secondary)
        case .cardTitle: font(.headline)
        }
    }

    @ViewBuilder
    func railGlyph(_ g: RailGlyph) -> some View {
        switch g {
        case .control: font(.system(size: RailSize.glyph, weight: .semibold))
        case .mapControl: font(.system(size: RailSize.mapGlyph, weight: .semibold))
        case .inline: font(.system(size: RailSize.glyph, weight: .regular))
        }
    }
}
