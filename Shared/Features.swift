/// Parts of the app that are built but not shown.
enum Features {
    /// The limits: their tab, their catalog, the step of the welcome, the alerts and the numbers on Home. Hidden for now.
    /// To bring them back, return true, and add `LimitWidget` to `ThresholdWidgets`, `DaysLeftIntent` to `ThresholdShortcuts` and `limits` to `AppScreen`.
    static var limits: Bool { false }
}
