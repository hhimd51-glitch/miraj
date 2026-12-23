import SwiftUI

@main
struct PultApp: App {
    @StateObject private var finder = Finder()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack {
                Palette.body.ignoresSafeArea()
                if let box = finder.current {
                    RemoteView(box: box, finder: finder)
                        .id(box.address)            // мекенжайы өзгерсе, бет қайта ашылады
                        .ignoresSafeArea()
                } else {
                    SearchView(finder: finder)
                }
            }
            .preferredColorScheme(.dark)
            .onAppear { finder.search() }
            .onChange(of: phase) { now in
                if now == .active && finder.current == nil { finder.search() }
            }
        }
    }
}

enum Palette {
    static let body = Color(red: 20 / 255, green: 41 / 255, blue: 43 / 255)
    static let key = Color(red: 33 / 255, green: 64 / 255, blue: 63 / 255)
    static let ink = Color(red: 234 / 255, green: 242 / 255, blue: 236 / 255)
    static let soft = Color(red: 163 / 255, green: 189 / 255, blue: 184 / 255)
    static let lamp = Color(red: 242 / 255, green: 210 / 255, blue: 114 / 255)
}
