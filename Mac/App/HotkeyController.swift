import AppKit
import Carbon.HIToolbox

final class HotkeyController {
    private let model: AppModel
    private var handler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []
    private let signature = OSType(0x5354_524E)

    init(model: AppModel) {
        self.model = model
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyEventHandler,
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
        guard status == noErr else {
            Task { @MainActor in
                model.noteHotkeyFailure("Shift+A、Shift+S、Shift+D、Shift+R")
            }
            return
        }

        var failed: [String] = []
        register(id: 1, keyCode: UInt32(kVK_ANSI_A), label: "Shift+A", failed: &failed)
        register(id: 2, keyCode: UInt32(kVK_ANSI_S), label: "Shift+S", failed: &failed)
        register(id: 3, keyCode: UInt32(kVK_ANSI_D), label: "Shift+D", failed: &failed)
        register(id: 4, keyCode: UInt32(kVK_ANSI_R), label: "Shift+R", failed: &failed)
        if !failed.isEmpty {
            let labels = failed.joined(separator: "、")
            Task { @MainActor in
                model.noteHotkeyFailure(labels)
            }
        }
    }

    deinit {
        for hotKey in hotKeys {
            UnregisterEventHotKey(hotKey)
        }
        if let handler {
            RemoveEventHandler(handler)
        }
    }

    fileprivate func handle(_ id: UInt32) {
        let model = model
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                Self.perform(id, model: model)
            }
        } else {
            Task { @MainActor in
                Self.perform(id, model: model)
            }
        }
    }

    @MainActor
    private static func perform(_ id: UInt32, model: AppModel) {
        switch id {
        case 1:
            model.selectRegion()
        case 2:
            model.toggleRunning()
        case 3:
            LogWindowController.showLatest()
        case 4:
            model.refresh()
        default:
            break
        }
    }

    private func register(id: UInt32, keyCode: UInt32, label: String, failed: inout [String]) {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            UInt32(shiftKey),
            EventHotKeyID(signature: signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            failed.append(label)
            return
        }
        hotKeys.append(ref)
    }
}

private func hotKeyEventHandler(
    _ next: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    if status != noErr { return status }
    let controller = Unmanaged<HotkeyController>.fromOpaque(userData).takeUnretainedValue()
    controller.handle(hotKeyID.id)
    return noErr
}
