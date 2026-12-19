import SwiftUI

@main
struct ExistApp: App {
    @State private var model = ConstellationModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                // exist://constellation (from the widget): the app always opens on the
                // constellation; just bring the camera back to the whole view.
                .onOpenURL { _ in model.returnHome(now: .now) }
        }
    }
}
