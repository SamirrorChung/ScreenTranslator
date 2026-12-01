import Foundation

public struct TranslationExchange: Sendable, Equatable {
    public var at: Date
    public var model: String
    public var systemPrompt: String
    public var content: String
    public var response: String?
    public var error: String?

    public init(
        at: Date,
        model: String,
        systemPrompt: String,
        content: String,
        response: String?,
        error: String?
    ) {
        self.at = at
        self.model = model
        self.systemPrompt = systemPrompt
        self.content = content
        self.response = response
        self.error = error
    }
}

public enum TranslationLog {
    public static let didChange = Notification.Name("TranslatorCore.translationLogDidChange")

    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var latest: TranslationExchange?
    }

    private static let store = Store()

    public static var latest: TranslationExchange? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.latest
    }

    public static func record(
        model: String,
        systemPrompt: String,
        content: String,
        response: String?,
        error: String?
    ) {
        let exchange = TranslationExchange(
            at: Date(),
            model: model,
            systemPrompt: systemPrompt,
            content: content,
            response: response,
            error: error
        )
        store.lock.lock()
        store.latest = exchange
        store.lock.unlock()
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
