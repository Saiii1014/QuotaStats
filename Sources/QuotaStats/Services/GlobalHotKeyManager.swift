import AppKit
import Carbon.HIToolbox
import Foundation

/// 免輔助使用權限（Zero-Accessibility-Prompt）的 macOS 原生全域快捷鍵管理器（預設 ⌥⌘Q）
@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onToggleRequested: (() -> Void)?

    private init() {}

    func setEnabled(_ enabled: Bool) {
        if enabled {
            registerDefaultHotKeyIfNeeded()
        } else {
            unregister()
        }
    }

    private func registerDefaultHotKeyIfNeeded() {
        guard hotKeyRef == nil else { return }

        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ -> OSStatus in
                    guard let event else { return OSStatus(eventNotHandledErr) }
                    var hkID = EventHotKeyID()
                    let err = GetEventParameter(
                        event,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hkID
                    )
                    if err == noErr && hkID.id == 1 {
                        Task { @MainActor in
                            GlobalHotKeyManager.shared.onToggleRequested?()
                        }
                    }
                    return noErr
                },
                1,
                &eventType,
                nil,
                &eventHandlerRef
            )
            if status != noErr {
                return
            }
        }

        // 註冊 ⌥⌘Q (Option + Command + Q)
        let hotKeyID = EventHotKeyID(signature: OSType(0x5153_5453), id: 1) // 'QSTS'
        let modifiers = UInt32(cmdKey | optionKey)
        let keyCode = UInt32(kVK_ANSI_Q)

        var ref: EventHotKeyRef?
        let regStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if regStatus == noErr {
            hotKeyRef = ref
        }
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}
