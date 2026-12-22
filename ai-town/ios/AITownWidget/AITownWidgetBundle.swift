import SwiftUI
import WidgetKit

@main
struct AITownWidgetBundle: WidgetBundle {
    var body: some Widget {
        TownSmallWidget()
        TownMediumWidget()
        TownLargeWidget()
        QuotaReviewWidget()
        WaitingCircularWidget()
        QuotaCircularWidget()
        NextRectangularWidget()
        TownLiveActivity()
    }
}
