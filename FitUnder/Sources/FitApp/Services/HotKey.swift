import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut (Carbon RegisterEventHotKey: no Accessibility permission needed).
@MainActor
public final class HotKey {
    private static var instances: [UInt32: HotKey] = [:]
    private static var handlerInstalled = false
    private static var nextID: UInt32 = 1

    private var ref: EventHotKeyRef?
    private let id: UInt32
    private let action: () -> Void

    /// ⌃⌥Space, the launcher's default.
    public static let launcherKeyCode = UInt32(kVK_Space)
    public static let launcherModifiers = UInt32(controlKey | optionKey)

    /// Returns nil if the shortcut is already taken by another app.
    public init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        Self.installHandlerIfNeeded()
        id = Self.nextID
        Self.nextID += 1
        self.action = action
        let hotKeyID = EventHotKeyID(signature: OSType(0x4649_5455), id: id) // 'FITU'
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, ref != nil else { return nil }
        Self.instances[id] = self
    }

    public func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        Self.instances[id] = nil
    }

    fileprivate static func fire(_ id: UInt32) {
        instances[id]?.action()
    }

    private static func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, nil, nil)
    }
}

/// C callback: reads which hot key fired and hops to the main actor.
private let hotKeyCallback: EventHandlerUPP = { _, event, _ in
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard status == noErr else { return status }
    let id = hotKeyID.id
    Task { @MainActor in HotKey.fire(id) }
    return noErr
}
