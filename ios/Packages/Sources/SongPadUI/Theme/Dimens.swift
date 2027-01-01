import CoreGraphics

/// Corner radii tokens matching `Dimens.kt`.
public enum Radii: Sendable {
    public static let sm: CGFloat = 8
    public static let tag: CGFloat = 12
    public static let md: CGFloat = 16
    public static let card: CGFloat = 24
    public static let lg: CGFloat = 28
    public static let sheet: CGFloat = 32
    public static let pill: CGFloat = 999
}

/// Spacing scale tokens matching `Dimens.kt`.
public enum Spacing: Sendable {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 8
    public static let cardGap: CGFloat = 11
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
    public static let xxxl: CGFloat = 48
    public static let screen: CGFloat = 18
}

/// Component dimension constants matching `Dimens.kt`.
public enum Dimens: Sendable {
    /// Minimum interactive target enforced by tappable controls.
    public static let minTouchTarget: CGFloat = 48
    public static let recordFab: CGFloat = 70
    public static let recordFabLarge: CGFloat = 80
    public static let recordFabDetail: CGFloat = 62
    public static let recordFabCompact: CGFloat = 44
    public static let glassPillHeight: CGFloat = 56
    public static let ribbonHeight: CGFloat = 56
    public static let listItemMinHeight: CGFloat = 64
    public static let waveformHeight: CGFloat = 78
}
