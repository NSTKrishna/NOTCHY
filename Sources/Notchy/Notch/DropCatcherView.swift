import AppKit

/// A transparent layer over the notch's SwiftUI content that takes files dragged onto it.
///
/// It only claims the pointer while something is being dragged (`isAcceptingDrags`); the rest of
/// the time `hitTest` returns nil, so clicks, typing and scrolling reach the SwiftUI views below.
/// Handling drops here, rather than in SwiftUI, also keeps a file dropped onto the input from
/// being typed into it as a path.
final class DropCatcherView: NSView {
    /// Set by the window controller while a drag that carries files or pictures is in progress.
    var isAcceptingDrags = false

    var onTargetChange: ((Bool) -> Void)?
    /// Reads the dragged items; returns whether anything could be taken.
    var onDrop: ((NSPasteboard) -> Bool)?

    static let acceptedTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .png, .tiff, NSPasteboard.PasteboardType("public.jpeg"), NSPasteboard.PasteboardType("public.image")]
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Self.acceptedTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        isAcceptingDrags ? super.hitTest(point) : nil
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onTargetChange?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onTargetChange?(false)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onTargetChange?(false)
        return onDrop?(sender.draggingPasteboard) ?? false
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onTargetChange?(false)
    }
}
