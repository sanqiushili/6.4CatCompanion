import AppKit

final class DraggableContentView: NSView {
    var onClick: (() -> Void)?
    var onDragEnded: (() -> Void)?

    private var startMouseLocation: NSPoint = .zero
    private var startWindowOrigin: NSPoint = .zero
    private var didDrag = false

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        startMouseLocation = NSEvent.mouseLocation
        startWindowOrigin = window?.frame.origin ?? .zero
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }

        let currentLocation = NSEvent.mouseLocation
        let deltaX = currentLocation.x - startMouseLocation.x
        let deltaY = currentLocation.y - startMouseLocation.y
        window.setFrameOrigin(NSPoint(x: startWindowOrigin.x + deltaX, y: startWindowOrigin.y + deltaY))
        didDrag = didDrag || abs(deltaX) > 2 || abs(deltaY) > 2
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            onDragEnded?()
        } else {
            onClick?()
        }
    }
}
