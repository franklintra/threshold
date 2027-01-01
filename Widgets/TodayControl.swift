import AppIntents
import SwiftUI
import WidgetKit

/// Opens the present day from Control Center, the lock screen or the Action button.
struct TodayControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "today") {
            ControlWidgetButton(action: OpenScreenIntent(.today)) { Label("Today", systemImage: "square.grid.3x3.fill") }
        }
        .displayName("Today")
        .description("Opens the present day in Threshold.")
    }
}
