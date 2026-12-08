import AppKit

func actionButton(
    _ title: String,
    _ symbol: String,
    target: AnyObject,
    action: Selector
) -> NSButton {
    let button = NSButton(title: title, target: target, action: action)
    button.bezelStyle = .rounded
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    button.imagePosition = .imageLeading
    button.setAccessibilityLabel(title)
    return button
}

func showError(_ message: String, detail: String = "") {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = message
    alert.informativeText = detail
    alert.alertStyle = .warning
    alert.runModal()
}
