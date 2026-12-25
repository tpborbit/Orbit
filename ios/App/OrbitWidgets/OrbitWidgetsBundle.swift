import SwiftUI
import WidgetKit

/// Orbit's widgets. They are written in native/orbit-native/…/Widgets, which the app compiles too (its self-test
/// draws them).
@main
struct OrbitWidgetsBundle: WidgetBundle {
    var body: some Widget {
        OrbitTodayWidget()
        OrbitPlanWidget()
        OrbitExamWidget()
        OrbitCardsWidget()
        OrbitContinueWidget()
        OrbitFocusWidget()
        OrbitWeekWidget()
    }
}
