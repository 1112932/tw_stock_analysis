import SwiftUI

@main
struct TWStockLabApp: App {
    @AppStorage("twstock.apiBaseUrl")
    private var apiBaseUrl: String = "https://tw-stock-analysis-1112932.onrender.com"

    @AppStorage("twstock.language")
    private var language: String = "zh-TW"

    var body: some Scene {
        WindowGroup {
            ContentView(
                apiBaseUrl: $apiBaseUrl,
                language: $language
            )
        }
    }
}
