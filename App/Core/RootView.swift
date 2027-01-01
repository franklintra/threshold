import SwiftUI
import ThresholdKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        Group {
            if !model.isLoaded {
                Palette.ground.ignoresSafeArea()
            } else if !model.isOnboarded || ProcessInfo.processInfo.environment["THRESHOLD_DEMO"] == "onboarding" {
                OnboardingView()
            } else {
                TabView(selection: $router.tab) {
                    Tab("Home", systemImage: "square.grid.3x3.fill", value: Router.Tab.home) { HomeView() }
                    Tab("Calendar", systemImage: "calendar", value: Router.Tab.calendar) { CalendarView() }
                    Tab("Map", systemImage: "globe.europe.africa.fill", value: Router.Tab.map) { CountryMapView() }
                    Tab("Limits", systemImage: "gauge.with.needle", value: Router.Tab.limits) { LimitsView() }
                }
                .sheet(item: $router.sheet) { sheet in
                    switch sheet {
                    case .day(let day): DayView(day: day)
                    case .review: ReviewView()
                    case .settings: SettingsView()
                    case .ruleCatalog: RuleCatalogView()
                    case .ruleEditor(let rule): RuleEditorView(rule: rule)
                    case .rule(let id): RuleDetailView(id: id)
                    case .export: ExportView()
                    }
                }
            }
        }
    }
}
