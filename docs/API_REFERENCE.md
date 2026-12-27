# 手機 App / 外部前端 API 串接說明

- **雲端後端 Base URL**：`https://tw-stock-analysis-1112932.onrender.com`
- **OpenAPI 規格檔**：`GET https://tw-stock-analysis-1112932.onrender.com/openapi.json`
- **CORS**：已全面開放（`Access-Control-Allow-Origin: *`），支援 `GET`、`POST`、`OPTIONS`。

> 若要把網頁直接包成手機 App（Capacitor / WebView），也可直接載入已靜態化的前端 `https://1112932.github.io/tw_stock_analysis/`（已內建 Render API 位址與 PWA `manifest.json`）。

---

## 建議手機 App 串接流程（純 REST Polling，不需 SSE）

手機端（Flutter / React Native / Swift / Kotlin）只需用一般 HTTP JSON 輪詢即可：

### 1. 搜尋股票／ETF
`GET /search?q=2330`

回傳範例：
```json
[
  {
    "stock_id": "2330",
    "name": "台積電",
    "industry": "半導體",
    "market": "上市",
    "asset_type": "stock"
  }
]
```

### 2. 建立分析任務
`POST /analyze`  
Header: `Content-Type: application/json`  
Body:
```json
{ "query": "2330", "language": "zh-TW" }
```
回傳 (`202 Accepted`)：
```json
{ "task_id": "dc332263463f4fc588c099f908aeeab8", "status": "queued" }
```

### 3. 輪詢分析結果（每 2 秒一次）
`GET /task/{task_id}`

- 進行中：`status` 為 `"queued"` 或 `"analyzing"`，`stage` 為 `1..5`。
- 完成：`status` 為 `"ready"`，完整分析資料在 `preview` 欄位中：
  - `preview.stock`：股票基本資訊、現價、漲跌幅、52 週高低價
  - `preview.health_score`：七維度評分與 `coverage`
  - `preview.fair_price`：本益比區間與估值情境
  - `preview.chart_price` / `preview.chart_revenue` / `preview.chart_eps`：直接回傳 `data:image/png;base64,...`，手機端可直接當圖片渲染
- 失敗：`status` 為 `"failed"`，原因在 `error` 欄位。

### 4. 按需產生與下載 PDF（選用）
1. `POST /task/{task_id}/report`（Body: `{ "language": "zh-TW" }`）
2. 繼續輪詢 `GET /task/{task_id}` 直到 `status` 變成 `"completed"`，取得 `filename`
3. 下載連結：`GET /download/{filename}`
