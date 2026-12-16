import AppKit
import Carbon
import SwiftData
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    private let context: ModelContext
    private var hotkeyHandler: EventHandlerRef?
    private var registrations: [UInt32: (ref: EventHotKeyRef, path: String)] = [:]
    private var nextID: UInt32 = 0
    private static let signature: OSType = 0x4B486F70 // KHop
    private static let keyCodes: [String: Int] = [
        "a": kVK_ANSI_A,
        "b": kVK_ANSI_B,
        "c": kVK_ANSI_C,
        "d": kVK_ANSI_D,
        "e": kVK_ANSI_E,
        "f": kVK_ANSI_F,
        "g": kVK_ANSI_G,
        "h": kVK_ANSI_H,
        "i": kVK_ANSI_I,
        "j": kVK_ANSI_J,
        "k": kVK_ANSI_K,
        "l": kVK_ANSI_L,
        "m": kVK_ANSI_M,
        "n": kVK_ANSI_N,
        "o": kVK_ANSI_O,
        "p": kVK_ANSI_P,
        "q": kVK_ANSI_Q,
        "r": kVK_ANSI_R,
        "s": kVK_ANSI_S,
        "t": kVK_ANSI_T,
        "u": kVK_ANSI_U,
        "v": kVK_ANSI_V,
        "w": kVK_ANSI_W,
        "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y,
        "z": kVK_ANSI_Z,
    ]
    private init() {
        context = KeyHopApp.sharedModelContainer.mainContext
    }
    func start() {
        guard hotkeyHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotkey = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotkey)
            guard result == noErr, hotkey.signature == HotkeyManager.signature,
                  let path = HotkeyManager.shared.registrations[hotkey.id]?.path else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
            return noErr
        }, 1, &spec, nil, &hotkeyHandler)
        guard status == noErr else {
            print("Failed to install hotkey handler: \(status)")
            return
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(reload), name: ModelContext.didSave, object: context
        )
        reload()
    }
    func stop() {
        NotificationCenter.default.removeObserver(self, name: ModelContext.didSave, object: context)
        clearRegistrations()
        if let hotkeyHandler {
            RemoveEventHandler(hotkeyHandler)
            self.hotkeyHandler = nil
        }
    }
    private func clearRegistrations() {
        for entry in registrations.values {
            UnregisterEventHotKey(entry.ref)
        }
        registrations.removeAll()
    }
    @objc private func reload() {
        let descriptor = FetchDescriptor<KeybindingsData>(sortBy: [SortDescriptor(\.order)])
        let bindings: [KeybindingsData]
        do {
            bindings = try context.fetch(descriptor)
        } catch {
            print("Failed to load keybindings: \(error)")
            return
        }
        clearRegistrations()
        var registered = Set<String>()
        for binding in bindings where binding.isEnabled && !binding.modifiers.isEmpty {
            guard let code = Self.keyCodes[binding.key.lowercased()],
                  binding.applicationPath.lowercased().hasSuffix(".app"),
                  binding.applicationPath != "Example.app",
                  registered.insert(binding.formattedKeybinding).inserted else { continue }
            var flags = 0
            if binding.withCommand { flags |= cmdKey }
            if binding.withOption { flags |= optionKey }
            if binding.withControl { flags |= controlKey }
            if binding.withShift { flags |= shiftKey }
            nextID &+= 1
            let id = EventHotKeyID(signature: Self.signature, id: nextID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(code), UInt32(flags), id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registrations[id.id] = (ref, binding.applicationPath)
            } else {
                print("Failed to register \(binding.formattedKeybinding): \(status)")
            }
        }
    }
}
