import SwiftUI

@main
struct keywaseApp: App {

    var body: some Scene {

        Window("Keywase", id: "main-editor") {
            ContentView()
                .frame(
                    minWidth: 1100,
                    minHeight: 700
                )
        }
        .defaultSize(
            width: 1400,
            height: 850
        )
    }
}
