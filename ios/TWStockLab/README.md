# TW Stock Lab iOS App (SwiftUI)

此資料夾提供完整的 **Swift / SwiftUI** iOS App 原始碼，可直接放進 Mac 上的 Xcode 編譯打包成 iOS App：

- [TWStockLabApp.swift](./TWStockLabApp.swift)：App 進入點，預設連線至 `https://tw-stock-analysis-1112932.onrender.com`。
- [APIClient.swift](./APIClient.swift)：串接 `/healthz`、`/search`、`/analyze`、`/task/{task_id}`，並自動清除網址前後空白與結尾 `/`。
- [ContentView.swift](./ContentView.swift)：原生 SwiftUI 研究分頁、設定分頁與 Base64 圖表顯示。
- [WebPortalView.swift](./WebPortalView.swift)：內嵌 `WKWebView` 分頁，直接載入 `https://1112932.github.io/tw_stock_analysis/`（含完整小教室與雙語介面）。

## 在 Mac 上用 Xcode 建立與執行步驟

1. 在 Mac 打開 Xcode → **File → New → Project → iOS → App**（Interface 選 **SwiftUI**、Language 選 **Swift**，名稱填 `TWStockLab`）。
2. 將本資料夾的 4 個 `.swift` 檔案覆蓋／加入該 Xcode 專案的 Target。
3. 選擇 iPhone 模擬器或連接你的 iPhone，按 **Cmd + R** 即可執行與打包。
