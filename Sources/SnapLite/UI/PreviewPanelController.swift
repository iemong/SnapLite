import AppKit
import SnapLiteCore

final class PreviewPanelController {
    private(set) var panel: NSPanel?
    private(set) var document: CaptureDocument?

    var onEdit: ((CaptureDocument) -> Void)?
    var onOCR: ((CaptureDocument) -> Void)?
    var onCopy: ((CaptureDocument) -> Bool)?

    func show(document: CaptureDocument) {
        panel?.close()
        self.document = document

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 350, height: 250),
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "SnapLite"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false

        let imageView = NSImageView()
        imageView.image = NSImage(cgImage: document.image, size: document.size)
        imageView.imageScaling = .scaleProportionallyUpOrDown

        let editButton = actionButton("編集", "pencil", target: self, action: #selector(editAction))
        let ocrButton = actionButton("OCR", "text.viewfinder", target: self, action: #selector(ocrAction))
        let copyButton = actionButton("コピー", "doc.on.doc", target: self, action: #selector(copyAction))

        let buttons = NSStackView(views: [editButton, ocrButton, copyButton])
        buttons.spacing = 8

        let root = panel.contentView!
        for view in [imageView, buttons] {
            root.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            imageView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            imageView.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),

            buttons.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
        ])

        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - 370, y: frame.minY + 20))
        }

        self.panel = panel
        NSApp.unhide(nil)
        panel.orderFrontRegardless()
    }

    func close() {
        panel?.close()
    }

    @objc private func editAction() {
        guard let document else {
            return
        }
        panel?.close()
        onEdit?(document)
    }

    @objc private func ocrAction() {
        guard let document else {
            return
        }
        onOCR?(document)
    }

    @objc private func copyAction() {
        guard let document else {
            return
        }
        if onCopy?(document) == true {
            panel?.close()
        }
    }
}
