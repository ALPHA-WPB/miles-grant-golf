import Foundation

/// Switches for features that are turned off for now but kept in the code, so turning one back on is one line.
public enum FeatureFlags {
    /// Club selection (owner, 2026-12-20: "for now, disable club selection", too hard to use).
    /// Off: the Watch shows and says no club on the shot result, and the iPhone never shows its club picker after a
    /// shot, even if Club tracking was turned on before. Shots are saved with no club. Set to true to bring it all back.
    public static let clubSelection = false
}
