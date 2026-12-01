import Foundation

public enum TranslationError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidEndpoint
    case emptySource
    case badStatus(Int)
    case emptyResponse
    case unreachable

    public var description: String {
        switch self {
        case .invalidEndpoint:
            "Ollama 位址不正確"
        case .emptySource:
            "沒有可翻譯的文字"
        case .badStatus(let code):
            "Ollama 回應錯誤（\(code)）"
        case .emptyResponse:
            "Ollama 沒有回傳譯文"
        case .unreachable:
            "無法連上 Ollama"
        }
    }
}

public enum TranslationText {
    static func systemPrompt(for source: SourceLanguage) -> String {
        let hint: String
        switch source {
        case .auto:
            hint = "先自行判斷來源語言。"
        case .japanese:
            hint = "來源語言是日文。"
        case .english:
            hint = "來源語言是英文。"
        case .simplifiedChinese:
            hint = "來源語言是簡體中文，請轉成繁體中文。"
        case .traditionalChinese:
            hint = "來源語言已是繁體中文，請整理成自然的繁體中文。"
        }
        return """
        你是螢幕字幕翻譯。把使用者的文字譯成繁體中文。
        \(hint)
        只輸出譯文。不要解釋、不要加引號、不要保留原文。
        輸入有幾行，輸出就有幾行，順序相同。
        """
    }

    public static func normalizeLine(_ text: String) -> String {
        let collapsed = text.replacingOccurrences(
            of: "[ \\t\\u{3000}]+",
            with: " ",
            options: .regularExpression
        )
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Maps small kana vowels onto their full-size forms so OCR flicker does not look like a new sentence.
    /// Small ya, yu, yo, and sokuon stay as they are.
    public static func foldVowelSize(_ text: String) -> String {
        guard text.contains(where: { vowelFolds[$0] != nil }) else { return text }
        return String(text.map { vowelFolds[$0] ?? $0 })
    }

    private static let vowelFolds: [Character: Character] = [
        "ぁ": "あ", "ぃ": "い", "ぅ": "う", "ぇ": "え", "ぉ": "お",
        "ァ": "ア", "ィ": "イ", "ゥ": "ウ", "ェ": "エ", "ォ": "オ",
        "ｧ": "ｱ", "ｨ": "ｲ", "ｩ": "ｳ", "ｪ": "ｴ", "ｫ": "ｵ",
    ]

    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            var lines = text.components(separatedBy: "\n")
            if lines.first?.hasPrefix("```") == true {
                lines.removeFirst()
            }
            if lines.last?.trimmingCharacters(in: .whitespaces) == "```" {
                lines.removeLast()
            }
            text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let wrappers = [("\"", "\""), ("「", "」"), ("『", "』")]
        for (open, close) in wrappers where text.hasPrefix(open) && text.hasSuffix(close) && text.count > open.count + close.count {
            text = String(text.dropFirst(open.count).dropLast(close.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for prefix in ["譯文：", "譯文:", "翻譯：", "翻譯:"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}

public struct OllamaClient: TextTranslating {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func translate(
        _ text: String,
        sourceLanguage: SourceLanguage,
        model: String,
        endpoint: URL
    ) async throws -> String {
        let prompt = TranslationText.systemPrompt(for: sourceLanguage)
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            TranslationLog.record(model: model, systemPrompt: prompt, content: text, response: nil, error: TranslationError.emptySource.description)
            throw TranslationError.emptySource
        }

        let url = endpoint.appendingPathComponent("api/chat")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = ChatRequest(
            model: model,
            stream: false,
            think: false,
            keepAlive: "30m",
            messages: [
                .init(role: "system", content: prompt),
                .init(role: "user", content: source),
            ],
            options: .init(temperature: 0.1, numPredict: 256)
        )
        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: nil, error: TranslationError.unreachable.description)
            throw TranslationError.unreachable
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: nil, error: TranslationError.unreachable.description)
            throw TranslationError.unreachable
        }
        guard let http = response as? HTTPURLResponse else {
            TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: nil, error: TranslationError.unreachable.description)
            throw TranslationError.unreachable
        }
        guard http.statusCode == 200 else {
            let error = TranslationError.badStatus(http.statusCode)
            TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: String(data: data, encoding: .utf8), error: error.description)
            throw error
        }
        let payload = String(data: data, encoding: .utf8)
        let decoded: ChatResponse
        do {
            decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        } catch {
            TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: payload, error: TranslationError.emptyResponse.description)
            throw TranslationError.emptyResponse
        }
        let content = decoded.message.content
        let cleaned = TranslationText.clean(content)
        guard !cleaned.isEmpty else {
            TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: content, error: TranslationError.emptyResponse.description)
            throw TranslationError.emptyResponse
        }
        TranslationLog.record(model: model, systemPrompt: prompt, content: source, response: content, error: nil)
        return cleaned
    }
}

private struct ChatRequest: Encodable {
    var model: String
    var stream: Bool
    var think: Bool
    var keepAlive: String
    var messages: [Message]
    var options: Options

    struct Message: Encodable {
        var role: String
        var content: String
    }

    struct Options: Encodable {
        var temperature: Double
        var numPredict: Int
    }

    enum CodingKeys: String, CodingKey {
        case model
        case stream
        case think
        case keepAlive = "keep_alive"
        case messages
        case options
    }
}

private struct ChatResponse: Decodable {
    struct Message: Decodable {
        var content: String
    }

    var message: Message
}

private extension ChatRequest.Options {
    enum CodingKeys: String, CodingKey {
        case temperature
        case numPredict = "num_predict"
    }
}
