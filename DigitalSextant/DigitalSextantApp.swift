import SwiftUI

@main
struct DigitalSextantApp: App {
    @StateObject private var session = SightSessionViewModel()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                StarPickerView(session: session)
            }
        }
    }
}
