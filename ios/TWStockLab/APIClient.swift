import Foundation

struct StockSearchItem: Codable, Identifiable {
    let stock_id: String
    let name: String
    let industry: String?
    let market: String?
    let asset_type: String?

    var id: String { stock_id }
}

struct AnalyzeStartResponse: Codable {
    let task_id: String
    let status: String
}

struct TaskSnapshot: Codable {
    let task_id: String
    let status: String
    let stage: Int?
    let stage_total: Int?
    let message: String?
    let filename: String?
    let error: String?
    let preview: AnalysisPreview?
}

struct AnalysisPreview: Codable {
    let stock: StockSummary?
    let health_score: HealthScore?
    let chart_price: String?
    let chart_revenue: String?
    let chart_eps: String?
}

struct StockSummary: Codable {
    let stock_id: String?
    let name: String?
    let market: String?
    let industry: String?
    let current_price: Double?
    let day_change_pct: Double?
}

struct HealthScore: Codable {
    let coverage: Double?
}

enum APIClientError: LocalizedError {
    case invalidServerURL
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "請在設定填入有效的 HTTPS 或區域網路伺服器網址。"
        case .serverError(let message):
            return message
        }
    }
}

final class TWStockAPIClient {
    static func normalizeBaseURL(_ raw: String) -> URL? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        if scheme == "https" {
            return url
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host.hasPrefix("192.168.") || host.hasPrefix("10.")) {
            return url
        }
        return nil
    }

    private let baseURL: URL

    init(rawBaseURL: String) throws {
        guard let url = Self.normalizeBaseURL(rawBaseURL) else {
            throw APIClientError.invalidServerURL
        }
        self.baseURL = url
    }

    func checkHealth() async throws -> Bool {
        let url = baseURL.appendingPathComponent("healthz")
        let (_, response) = try await URLSession.shared.data(from: url)
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    func search(query: String) async throws -> [StockSearchItem] {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("search"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components?.url else {
            throw APIClientError.invalidServerURL
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        try Self.validateHTTP(response: response, data: data)
        return try JSONDecoder().decode([StockSearchItem].self, from: data)
    }

    func startAnalysis(query: String, language: String = "zh-TW") async throws -> AnalyzeStartResponse {
        var request = URLRequest(url: baseURL.appendingPathComponent("analyze"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(["query": query, "language": language])

        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validateHTTP(response: response, data: data)
        return try JSONDecoder().decode(AnalyzeStartResponse.self, from: data)
    }

    func getTask(taskId: String) async throws -> TaskSnapshot {
        let url = baseURL.appendingPathComponent("task").appendingPathComponent(taskId)
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validateHTTP(response: response, data: data)
        return try JSONDecoder().decode(TaskSnapshot.self, from: data)
    }

    private static func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = json["error"] as? String {
                throw APIClientError.serverError(err)
            }
            throw APIClientError.serverError("請求失敗（HTTP \(http.statusCode)）")
        }
    }
}
