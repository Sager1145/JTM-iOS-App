import Foundation

// RailStyleSheet.swift (S2, CONTRACT-AMENDMENT-3-SHEET §S2). Which stylesheet's tables apply at a content scale.
//
// Evidence (RE analysis/recon2/R-37-SHEET-SCALE.md §2.2): `StylesheetVendor::stylesheetWithName` → `block_invoke_2`
// @ 0x1cbf54224 builds the file name as `default` + (`(double)S > 1.9` ? `@<S>x` : ``) + `.styl`, constant
// 0x3ffe666666666666 = 1.9 @ 0x1cbf542c0, `fcmp` / `b.le` @ 0x1cbf542cc, where S is the float `StyleLogic+0x78`
// (`ldr s8,[x19,#0x78]` @ 0x1cad472bc) written by `setContentsScale:` (store @ 0x1cad2cb80), which also resets
// StyleLogic and reloads the sheet. On macOS: S > 1.9 → default-65117@2x.styl, else default-58550.styl. Both sheets have
// identical record ids, match trees and conditional lists (6,885/6,885 leaf sets); only values differ
// (RE analysis/consolidation/S2-SHEET-1X.md). For S ≥ 2.6 VectorKit tries @<S>x and @2.6x first and then
// ⌈S⌉, ⌈S⌉−1, …; only @2x exists, so every S > 1.9 ends at the Retina sheet.

/// Source table names compiled into `Resources/Style/style.pack` (`StylePack`, `tools/build_style_pack.py`).
public enum RailStyleResources {
    /// VectorKit's scale threshold (exclusive): above it the `@2x` sheet loads.
    public static let retinaThreshold = 1.9

    /// `(double)(float)S > 1.9`, the comparison VectorKit makes on its float content scale.
    public static func isRetina(contentScale: Double) -> Bool {
        Double(Float(contentScale)) > retinaThreshold
    }

    /// Line zoom stops, their Increase Contrast conditionals (A6), station icon styles and text styles (R-40) for
    /// `contentScale`: > 1.9 → `style-zoom-stops` / `style-increase-contrast` / `station-icon-styles` / `text-styles`
    /// (default-65117@2x), else the `-1x` tables (default-58550).
    public static func sheet(forContentScale contentScale: Double)
        -> (stops: String, contrast: String, icons: String, text: String) {
        isRetina(contentScale: contentScale)
            ? ("style-zoom-stops", "style-increase-contrast", "station-icon-styles", "text-styles")
            : ("style-zoom-stops-1x", "style-increase-contrast-1x", "station-icon-styles-1x", "text-styles-1x")
    }
}

/// The three tables decoded from one stylesheet (immutable, shared by the builders).
public struct RailStyleSheet: Sendable {
    public let lineStyles: RailStyleTable
    public let iconStyles: StationIconStyleTable
    public let textStyles: TextStyleTable
    public init(lineStyles: RailStyleTable, iconStyles: StationIconStyleTable, textStyles: TextStyleTable) {
        self.lineStyles = lineStyles; self.iconStyles = iconStyles; self.textStyles = textStyles
    }
}
