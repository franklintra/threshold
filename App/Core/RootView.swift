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
            } else if !model.isOnboarded {
                OnboardingView()
            } else if let gallery {
                gallery
            } else {
                TabView(selection: $router.tab) {
                    Tab("Home", systemImage: "square.grid.3x3.fill", value: Router.Tab.home) { HomeView() }
                    Tab("Calendar", systemImage: "calendar", value: Router.Tab.calendar) { CalendarView() }
                    Tab("Map", systemImage: "globe.europe.africa.fill", value: Router.Tab.map) { CountryMapView() }
                    if Features.limits { Tab("Limits", systemImage: "gauge.with.needle", value: Router.Tab.limits) { LimitsView() } }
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

    /// The pages of the debug build that hold no screen of the app.
    private var gallery: AnyView? {
        #if DEBUG
        switch Demo.screen {
        case "widgets": return AnyView(WidgetGallery(page: Demo.argument))
        case "controls": return AnyView(ControlGallery(showsAlert: Demo.argument == "alert"))
        default: break
        }
        #endif
        return nil
    }
}
