import SwiftUI
import UIKit

struct ContentView: View {
    @Binding var apiBaseUrl: String
    @Binding var language: String

    @State private var query: String = "2330"
    @State private var isLoading: Bool = false
    @State private var statusText: String = "輸入台股代號或名稱開始分析"
    @State private var snapshot: TaskSnapshot?
    @State private var errorMessage: String?

    var body: some View {
        TabView {
            researchTab
                .tabItem {
                    Label("研究", systemImage: "chart.line.uptrend.xyaxis")
                }

            WebPortalView(urlString: "https://1112932.github.io/tw_stock_analysis/")
                .ignoresSafeArea(edges: .bottom)
                .tabItem {
                    Label("完整網頁", systemImage: "safari")
                }

            settingsTab
                .tabItem {
                    Label("設定", systemImage: "gearshape")
                }
        }
    }

    private var researchTab: some View {
        NavigationStack {
            List {
                Section("股票／ETF 查詢") {
                    HStack {
                        TextField("例如：2330、0050、8436", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("分析") {
                            Task { await runAnalysis() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isLoading || query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(statusText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if let stock = snapshot?.preview?.stock {
                    Section("分析摘要") {
                        LabeledContent("名稱", value: "\(stock.stock_id ?? "") \(stock.name ?? "")")
                        if let market = stock.market {
                            LabeledContent("市場", value: market)
                        }
                        if let price = stock.current_price {
                            LabeledContent("參考價", value: String(format: "%.2f", price))
                        }
                        if let pct = stock.day_change_pct {
                            LabeledContent("漲跌幅", value: String(format: "%.2f%%", pct))
                        }
                        if let cov = snapshot?.preview?.health_score?.coverage {
                            LabeledContent("資料覆蓋率", value: "\(Int((cov * 100).rounded()))%")
                        }
                    }
                }

                if let dataUrl = snapshot?.preview?.chart_price,
                   let image = decodeBase64Image(dataUrl) {
                    Section("股價走勢圖") {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .cornerRadius(8)
                    }
                }
            }
            .navigationTitle("台股投資研究室")
        }
    }

    private var settingsTab: some View {
        NavigationStack {
            Form {
                Section("分析服務") {
                    TextField("HTTPS 伺服器網址", text: $apiBaseUrl)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("重設為預設雲端後端") {
                        apiBaseUrl = "https://tw-stock-analysis-1112932.onrender.com"
                    }
                }

                Section("語言") {
                    Picker("Language", selection: $language) {
                        Text("繁體中文").tag("zh-TW")
                        Text("English").tag("en")
                    }
                }
            }
            .navigationTitle("設定")
        }
    }

    @MainActor
    private func runAnalysis() async {
        isLoading = true
        errorMessage = nil
        statusText = "正在連線至雲端分析服務…"
        defer { isLoading = false }

        do {
            let client = try TWStockAPIClient(rawBaseURL: apiBaseUrl)
            let started = try await client.startAnalysis(query: query.trimmingCharacters(in: .whitespaces), language: language)
            while true {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                let current = try await client.getTask(taskId: started.task_id)
                snapshot = current
                statusText = current.message ?? "分析中…"
                if current.status == "ready" || current.status == "completed" {
                    break
                }
                if current.status == "failed" || current.status == "cancelled" {
                    errorMessage = current.error ?? current.message ?? "分析未完成"
                    break
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func decodeBase64Image(_ dataUrl: String) -> UIImage? {
        guard let comma = dataUrl.firstIndex(of: ",") else { return nil }
        let base64 = String(dataUrl[dataUrl.index(after: comma)...])
        guard let data = Data(base64Encoded: base64) else { return nil }
        return UIImage(data: data)
    }
}
