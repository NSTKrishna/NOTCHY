import AppKit
import QuartzCore
import SwiftUI

// The closed notch shows its activity for as long as an agent works, often for hours. Looping
// effects drawn by SwiftUI (TimelineView) re-run the view and re-render through the main thread on
// every frame. These two are Core Animation layers instead: the loop runs in the system's render
// server, and NOTCHY does no work per frame.

extension CAAnimation {
    /// For anything that loops for hours. Left alone, a loop is redrawn at the display's full rate
    /// (120 times a second on a MacBook Pro), which small, slow movement doesn't need and the
    /// system's compositor pays for.
    func easeOffDisplay() {
        preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
    }
}

// MARK: - Pixel grid

/// A 3×3 grid of pixels with the centre left out, each flickering on its own beat.
struct PixelGrid: View {
    let color: Color
    var size: CGFloat = 14

    var body: some View {
        PixelGridLayer(color: NSColor(color), size: size)
            .frame(width: size, height: size)
            // A soft glow behind the grid, drawn once.
            .background(RoundedRectangle(cornerRadius: size / 4).fill(color.opacity(0.35)).blur(radius: 3.5))
            .allowsHitTesting(false)
    }
}

private struct PixelGridLayer: NSViewRepresentable {
    let color: NSColor
    let size: CGFloat

    func makeNSView(context: Context) -> PixelGridView { PixelGridView() }

    func updateNSView(_ view: PixelGridView, context: Context) {
        view.configure(color: color, size: size)
    }
}

final class PixelGridView: NSView {
    /// Each pixel's place in the two-second cycle, so they don't flicker in step.
    private static let delays: [Double] = [0.1, 0.8, 0.3, 0.9, 0, 0.4, 0.7, 0.2, 0.6]
    private var cells: [CALayer] = []
    private var size: CGFloat = 0
    private var color: NSColor?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(color: NSColor, size: CGFloat) {
        if size != self.size || cells.isEmpty { build(size: size) }
        guard color != self.color else { return }
        let first = self.color == nil
        self.color = color
        CATransaction.begin()
        // A new kind of work fades the grid to its colour, as the label does.
        CATransaction.setAnimationDuration(first ? 0 : 0.6)
        CATransaction.setDisableActions(first)
        for cell in cells { cell.backgroundColor = color.cgColor }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Back on screen: make sure every pixel is still animating.
        if window != nil { cells.forEach(Self.addFlicker) }
    }

    private func build(size: CGFloat) {
        self.size = size
        cells.forEach { $0.removeFromSuperlayer() }
        cells = []
        guard let layer else { return }
        let cell = (size - 2) / 3
        for row in 0..<3 {
            for column in 0..<3 where !(row == 1 && column == 1) {
                let pixel = CALayer()
                pixel.frame = CGRect(x: CGFloat(column) * (cell + 1), y: CGFloat(row) * (cell + 1), width: cell, height: cell)
                pixel.cornerRadius = 0.5
                pixel.backgroundColor = color?.cgColor
                pixel.setValue(Self.delays[row * 3 + column], forKey: "flickerDelay")
                layer.addSublayer(pixel)
                Self.addFlicker(to: pixel)
                cells.append(pixel)
            }
        }
    }

    /// Dim, rise, hold bright, fall: one second each way, eased.
    private static func addFlicker(to pixel: CALayer) {
        guard pixel.animation(forKey: "flicker") == nil else { return }
        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [0.1, 0.1, 1, 1, 0.1, 0.1]
        flicker.keyTimes = [0, 0.075, 0.425, 0.575, 0.925, 1]
        flicker.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 5)
        flicker.duration = 2
        flicker.repeatCount = .infinity
        flicker.timeOffset = pixel.value(forKey: "flickerDelay") as? Double ?? 0
        flicker.isRemovedOnCompletion = false
        flicker.easeOffDisplay()
        pixel.add(flicker, forKey: "flicker")
    }
}

// MARK: - Shimmer

/// Text with a band of the theme colour sweeping through it.
struct ShimmerLabel: View {
    let text: String
    let color: Color
    var size: CGFloat = 14.5

    var body: some View {
        ShimmerTextLayer(text: text, color: NSColor(color), size: size)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityLabel(text)
    }
}

private struct ShimmerTextLayer: NSViewRepresentable {
    let text: String
    let color: NSColor
    let size: CGFloat

    func makeNSView(context: Context) -> ShimmerTextView { ShimmerTextView() }

    func updateNSView(_ view: ShimmerTextView, context: Context) {
        view.configure(text: text, color: color, size: size)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ShimmerTextView, context: Context) -> CGSize? {
        nsView.configure(text: text, color: color, size: size)
        return nsView.intrinsicContentSize
    }
}

final class ShimmerTextView: NSView {
    /// Holds the moving gradient, masked to the letters (the mask stays put while the band moves).
    private let container = CALayer()
    private let gradient = CAGradientLayer()
    private let letters = CATextLayer()
    private var textSize = CGSize.zero
    private var key = ""
    private var color: NSColor?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(container)
        container.mask = letters
        container.addSublayer(gradient)
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.locations = (0...10).map { NSNumber(value: Double($0) / 10) }
        letters.isWrapped = false
        letters.truncationMode = .none
        letters.alignmentMode = .left
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { textSize }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(text: String, color: NSColor, size: CGFloat) {
        let key = "\(size)|\(text)"
        if key != self.key {
            self.key = key
            let font = NSFont.systemFont(ofSize: size, weight: .semibold)
            let string = NSAttributedString(string: text, attributes: [.font: font, .kern: 0.1,
                                                                        .foregroundColor: NSColor.white])
            let measured = string.size()
            textSize = CGSize(width: ceil(measured.width) + 1, height: ceil(measured.height))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            letters.string = string
            layoutLayers()
            CATransaction.commit()
            invalidateIntrinsicContentSize()
            restartSweep()
        }
        if color != self.color {
            let first = self.color == nil
            self.color = color
            let white = NSColor.white.cgColor, soft = NSColor.white.withAlphaComponent(0.7).cgColor
            CATransaction.begin()
            CATransaction.setAnimationDuration(first ? 0 : 0.6)
            CATransaction.setDisableActions(first)
            gradient.colors = [white, soft, color.cgColor, white, soft, color.cgColor, white, soft, color.cgColor, white, soft]
            CATransaction.commit()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutLayers()
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        letters.contentsScale = window?.backingScaleFactor ?? 2
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        letters.contentsScale = window?.backingScaleFactor ?? 2
        if window != nil, gradient.animation(forKey: "sweep") == nil { restartSweep() }
    }

    private func layoutLayers() {
        let bounds = CGRect(origin: .zero, size: textSize)
        container.frame = bounds
        letters.frame = bounds
        // Three label-widths of gradient, slid two widths across over three seconds.
        gradient.frame = CGRect(x: 0, y: 0, width: max(textSize.width, 1) * 3, height: textSize.height)
    }

    private func restartSweep() {
        gradient.removeAnimation(forKey: "sweep")
        let sweep = CABasicAnimation(keyPath: "transform.translation.x")
        sweep.fromValue = 0
        sweep.toValue = -max(textSize.width, 1) * 2
        sweep.duration = 3
        sweep.repeatCount = .infinity
        sweep.isRemovedOnCompletion = false
        sweep.easeOffDisplay()
        gradient.add(sweep, forKey: "sweep")
    }
}

// MARK: - Spinner

/// A small loader for the compact closed notch: a faint ring with a bright arc turning on it.
struct ActivitySpinner: View {
    let color: Color
    var size: CGFloat = 12
    /// The ring's thickness; by default it goes with the size.
    var lineWidth: CGFloat?

    var body: some View {
        SpinnerLayer(color: NSColor(color), size: size, lineWidth: lineWidth ?? max(1.6, size / 6.5))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }
}

private struct SpinnerLayer: NSViewRepresentable {
    let color: NSColor
    let size: CGFloat
    let lineWidth: CGFloat

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }

    func updateNSView(_ view: SpinnerView, context: Context) {
        view.configure(color: color, size: size, lineWidth: lineWidth)
    }
}

final class SpinnerView: NSView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private var size: CGFloat = 0
    private var lineWidth: CGFloat = 0
    private var color: NSColor?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for ring in [track, arc] {
            ring.fillColor = nil
            ring.lineCap = .round
            layer?.addSublayer(ring)
        }
        arc.strokeEnd = 0.28
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(color: NSColor, size: CGFloat, lineWidth line: CGFloat) {
        if size != self.size || line != lineWidth {
            self.size = size
            lineWidth = line
            let bounds = CGRect(x: 0, y: 0, width: size, height: size)
            let path = CGPath(ellipseIn: bounds.insetBy(dx: line / 2, dy: line / 2), transform: nil)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for ring in [track, arc] {
                ring.frame = bounds
                ring.path = path
                ring.lineWidth = line
            }
            CATransaction.commit()
            spin()
        }
        guard color != self.color else { return }
        let first = self.color == nil
        self.color = color
        CATransaction.begin()
        CATransaction.setAnimationDuration(first ? 0 : 0.4)
        CATransaction.setDisableActions(first)
        track.strokeColor = color.withAlphaComponent(0.22).cgColor
        arc.strokeColor = color.cgColor
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, arc.animation(forKey: "spin") == nil { spin() }
    }

    private func spin() {
        arc.removeAnimation(forKey: "spin")
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi // Clockwise on screen.
        spin.duration = 0.9
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        spin.easeOffDisplay()
        arc.add(spin, forKey: "spin")
    }
}
