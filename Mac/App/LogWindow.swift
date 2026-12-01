import AppKit
import TranslatorCore

@MainActor
final class LogWindowController: NSObject {
    private static var current: LogWindowController?
    private let window: NSWindow
    private let ocrHeader = NSTextField(labelWithString: "")
    private let ocrBox = LogWindowController.makeTextView()
    private let header = NSTextField(labelWithString: "")
    private let promptBox = LogWindowController.makeTextView()
    private let contentBox = LogWindowController.makeTextView()
    private let responseBox = LogWindowController.makeTextView()
    private var observers: [NSObjectProtocol] = []

    static func showLatest() {
        let controller = current ?? LogWindowController()
        current = controller
        controller.render()
        controller.window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "紀錄"
        window.isReleasedWhenClosed = false
        window.level = .normal
        window.delegate = self
        window.contentView = makeContent()
        place(window)
        observers.append(NotificationCenter.default.addObserver(
            forName: OcrLog.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: TranslationLog.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        })
        render()
    }

    private func render() {
        renderOcr(OcrLog.latest)
        renderTranslation(TranslationLog.latest)
    }

    private func renderOcr(_ exchange: OcrExchange?) {
        guard let exchange else {
            ocrHeader.stringValue = "還沒有辨識過。"
            ocrHeader.textColor = .secondaryLabelColor
            ocrBox.string = ""
            return
        }
        let when = Self.stamp.string(from: exchange.at)
        if exchange.lines.isEmpty {
            ocrHeader.stringValue = "\(when)  ·  \(exchange.engine)沒有辨識到文字"
            ocrHeader.textColor = .systemOrange
            ocrBox.string = ""
            return
        }
        ocrHeader.stringValue = "\(when)  ·  \(exchange.engine)  ·  \(exchange.lines.count) 行"
        ocrHeader.textColor = .secondaryLabelColor
        ocrBox.string = exchange.lines
            .map { String(format: "%.2f  %@", $0.confidence, $0.text) }
            .joined(separator: "\n")
    }

    private func renderTranslation(_ exchange: TranslationExchange?) {
        guard let exchange else {
            header.stringValue = "還沒有送出過翻譯。"
            header.textColor = .secondaryLabelColor
            promptBox.string = ""
            contentBox.string = ""
            responseBox.string = ""
            return
        }
        let when = Self.stamp.string(from: exchange.at)
        if let error = exchange.error, !error.isEmpty {
            header.stringValue = "\(when)  ·  \(exchange.model)  ·  \(error)"
            header.textColor = .systemOrange
        } else {
            header.stringValue = "\(when)  ·  \(exchange.model)"
            header.textColor = .secondaryLabelColor
        }
        promptBox.string = exchange.systemPrompt
        contentBox.string = exchange.content
        responseBox.string = exchange.response ?? ""
    }

    private func makeContent() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        add(section: "辨識", header: ocrHeader, box: ocrBox, to: stack, height: 110)
        add(section: "翻譯", header: header, box: promptBox, to: stack, height: 90, caption: "系統提示")
        add(section: nil, header: nil, box: contentBox, to: stack, height: 90, caption: "原文")
        add(section: nil, header: nil, box: responseBox, to: stack, height: 120, caption: "回應")
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func add(
        section: String?,
        header: NSTextField?,
        box: NSTextView,
        to stack: NSStackView,
        height: CGFloat,
        caption: String? = nil
    ) {
        if let section {
            let title = NSTextField(labelWithString: section)
            title.font = .boldSystemFont(ofSize: 13)
            stack.addArrangedSubview(title)
        }
        if let caption {
            let label = NSTextField(labelWithString: caption)
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            stack.addArrangedSubview(label)
        }
        if let header {
            header.font = .systemFont(ofSize: 12)
            header.lineBreakMode = .byWordWrapping
            header.maximumNumberOfLines = 2
            header.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        }
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = box
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        stack.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
    }

    private static func makeTextView() -> NSTextView {
        let view = NSTextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textContainerInset = NSSize(width: 4, height: 4)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        return view
    }

    private func place(_ window: NSWindow) {
        let size = window.frame.size
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        window.setFrame(NSRect(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        ), display: false)
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()
}

extension LogWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        if LogWindowController.current === self {
            LogWindowController.current = nil
        }
    }
}
