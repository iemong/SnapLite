import AppKit

final class SelectionWindow: NSWindow {
    override var canBecomeKey: Bool {
        true
    }
}

final class RegionSelectionView: NSView {
    var selection: CGRect = .zero
    var recording = false
    var locked = false
    var onSelection: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    private var anchor: CGPoint?

    override var acceptsFirstResponder: Bool {
        true
    }

    override func resetCursorRects() {
        if !recording {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if !recording {
            let shade = NSBezierPath(rect: bounds)
            if !selection.isEmpty {
                shade.appendRect(selection)
            }
            shade.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.46).setFill()
            shade.fill()
        }

        guard !selection.isEmpty else {
            return
        }

        (recording ? NSColor.systemRed : NSColor.white).setStroke()
        let border = NSBezierPath(rect: selection)
        border.lineWidth = 2
        border.stroke()

        if !recording {
            for x in [selection.minX, selection.maxX] {
                for y in [selection.minY, selection.maxY] {
                    NSColor.white.setFill()
                    NSBezierPath(
                        roundedRect: CGRect(x: x - 4, y: y - 4, width: 8, height: 8),
                        xRadius: 2,
                        yRadius: 2
                    ).fill()
                }
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard !recording, !locked else {
            return
        }
        anchor = convert(event.locationInWindow, from: nil)
        selection = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor, !recording, !locked else {
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        selection = CGRect(
            x: min(anchor.x, point.x),
            y: min(anchor.y, point.y),
            width: abs(point.x - anchor.x),
            height: abs(point.y - anchor.y)
        )
        .intersection(bounds)
        .integral
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        anchor = nil
        onSelection?(selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }
}
