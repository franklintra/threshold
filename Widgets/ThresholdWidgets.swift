import SwiftUI
import WidgetKit

@main
struct ThresholdWidgets: WidgetBundle {
    var body: some Widget {
        LimitWidget()
        YearWidget()
        PresenceWidget()
        TodayControl()
    }
}
