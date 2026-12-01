import Foundation
import TranslatorCore

struct OcrLineRecord: Sendable {
    var text: String
    var confidence: Double
}

struct OcrExchange: Sendable {
    var at: Date
    var lines: [OcrLineRecord]
    var engine: String
}

enum OcrLog {
    static let didChange = Notification.Name("ScreenTranslator.ocrLogDidChange")

    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var latest: OcrExchange?
    }

    private static let store = Store()

    static var latest: OcrExchange? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.latest
    }

    static func record(lines: [RecognizedLine]) {
        let exchange = OcrExchange(
            at: Date(),
            lines: lines.map { OcrLineRecord(text: $0.text, confidence: $0.confidence) },
            engine: "Vision"
        )
        store.lock.lock()
        store.latest = exchange
        store.lock.unlock()
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
