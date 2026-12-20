import AppKit
import SwiftUI
import NotchyCore

/// An agent's pet, doing what the agent is doing: busy while it works, asking when it needs you,
/// pleased or sorry when it's finished. An agent without one shows its logo.
struct AgentPet: View {
    let agent: DetectedAgent
    var mood: PetMood = .idle
    var size: CGFloat = 28
    /// Off while it can't be seen, so nothing moves for nobody. Turning it on, it says hello.
    var isAwake = true
    var greets = false

    var body: some View {
        ZStack {
            switch PetLibrary.shared.entry(for: agent) {
            case let .pet(art):
                PetLayer(art: art, mood: mood, size: size, isAwake: isAwake, greets: greets)
                    .transition(.opacity)
            case .missing:
                AgentIcon(agent: agent, size: size * 0.86)
            case nil:
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: agent) { await PetLibrary.shared.load(agent) }
    }
}

private struct PetLayer: NSViewRepresentable {
    let art: PetArt
    let mood: PetMood
    let size: CGFloat
    let isAwake: Bool
    let greets: Bool

    func makeNSView(context: Context) -> PetView { PetView() }

    func updateNSView(_ view: PetView, context: Context) {
        view.configure(art: art, mood: mood, size: size, isAwake: isAwake, greets: greets)
    }

    static func dismantleNSView(_ view: PetView, coordinator: ()) { view.stop() }
}

/// A pet on Core Animation layers, like the notch's loaders: what loops, loops in the system's
/// render server. At rest nothing is animating at all; a gesture is played every few seconds.
final class PetView: NSView {
    private var art: PetArt?
    private var mood: PetMood?
    private var size: CGFloat = 0
    private var isAwake = false
    private var greets = false
    private var actor: (any PetActor)?
    /// Holds the pet, hung from its feet so it squashes and leans from the ground.
    private let stage = CALayer()
    private var gestures: Task<Void, Never>?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        stage.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(stage)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(art: PetArt, mood: PetMood, size: CGFloat, isAwake: Bool, greets: Bool) {
        self.greets = greets
        let rebuilt = art != self.art || size != self.size
        if rebuilt {
            self.art = art
            self.size = size
            build()
        }
        let woke = isAwake && !self.isAwake
        guard rebuilt || woke || isAwake != self.isAwake || mood != self.mood else { return }
        let isFirst = self.mood == nil || rebuilt
        let changed = mood != self.mood
        self.mood = mood
        self.isAwake = isAwake
        perform(isNew: changed && !isFirst, greeting: woke && greets)
    }

    func stop() {
        gestures?.cancel()
        gestures = nil
        actor?.rest()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stop()
        } else if mood != nil {
            perform(isNew: false, greeting: greets && isAwake)
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard art != nil, size > 0 else { return }
        build()
        perform(isNew: false, greeting: false)
    }

    private func build() {
        guard let art else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.sublayers?.forEach { $0.removeFromSuperlayer() }
        stage.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        stage.position = CGPoint(x: size / 2, y: 0)
        actor = switch art {
        case let .sprites(sprites): SpriteActor(sprites, stage: stage, size: size, scale: window?.backingScaleFactor ?? 2)
        case let .pixels(pet): PixelActor(pet, stage: stage, size: size)
        }
        CATransaction.commit()
    }

    /// Takes up the current mood: a loop for one that lasts, otherwise once and then at rest.
    private func perform(isNew: Bool, greeting: Bool) {
        gestures?.cancel()
        gestures = nil
        guard let actor, let mood else { return }
        actor.rest()
        actor.pose(mood)
        guard isAwake, window != nil, !NotchMotion.isReduced else { return }
        if isNew { squash() }
        if mood.loops {
            actor.loop(mood)
        } else if mood != .idle {
            if isNew { actor.play(mood) }
        } else {
            if greeting { actor.greet() }
            gestures = Task { [weak self] in
                var count = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Double.random(in: 4...8)), tolerance: .seconds(1))
                    guard !Task.isCancelled, let self else { return }
                    count += 1
                    if self.window?.occlusionState.contains(.visible) == true { self.actor?.gesture(count) }
                }
            }
        }
    }

    /// A soft squash and stretch between moods, so one runs into the next.
    private func squash() {
        for (key, values) in [("transform.scale.y", [0.82, 1.08, 0.98, 1]), ("transform.scale.x", [1.12, 0.95, 1.01, 1])] {
            let animation = PetMotion.keyframes(key, values, at: [0, 0.4, 0.72, 1], duration: 0.42)
            stage.add(animation, forKey: "squash." + key)
        }
    }
}

/// How one kind of pet acts out a mood.
@MainActor
private protocol PetActor: AnyObject {
    /// Stops whatever is moving.
    func rest()
    /// How it looks in this mood while still.
    func pose(_ mood: PetMood)
    func loop(_ mood: PetMood)
    func play(_ mood: PetMood)
    func greet()
    /// Something small while idle; `count` goes up each time.
    func gesture(_ count: Int)
}

@MainActor
private enum PetMotion {
    static func keyframes(_ key: String, _ values: [Double], at times: [Double], duration: Double,
                          repeats: Bool = false) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: $0) }
        animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: max(values.count - 1, 1))
        animation.duration = duration
        if repeats {
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            animation.easeOffDisplay()
        }
        return animation
    }
}

// MARK: - Sprites

/// A Codex pet: plays rows of its sheet.
private final class SpriteActor: PetActor {
    private let sprite = CALayer()
    private let frames: PetSprites.Frames

    init(_ sprites: PetSprites, stage: CALayer, size: CGFloat, scale: CGFloat) {
        frames = sprites.frames(height: Int((size * scale).rounded()))
        let width = size * PetSheet.cell.width / PetSheet.cell.height
        sprite.frame = CGRect(x: (size - width) / 2, y: 0, width: width, height: size)
        sprite.contentsGravity = .resizeAspect
        sprite.contentsScale = scale
        sprite.actions = ["contents": NSNull()]
        stage.addSublayer(sprite)
    }

    func rest() { sprite.removeAnimation(forKey: "frames") }

    func pose(_ mood: PetMood) {
        sprite.contents = switch mood {
        case .idle, .happy: frames[.idle]?.first
        case .working: frames[.running]?.first
        case .waiting: frames[.waiting]?.first
        case .sad: frames[.failed]?.last
        }
    }

    func loop(_ mood: PetMood) { run(PetSheet.rows(for: mood), repeats: true) }
    func play(_ mood: PetMood) { run(PetSheet.rows(for: mood), repeats: false) }
    func greet() { run([.waving], repeats: false) }
    func gesture(_ count: Int) { run([count % 5 == 0 ? .waving : .idle], repeats: false) }

    private func run(_ rows: [PetSheet.Row], repeats: Bool) {
        let timeline = PetSheet.timeline(rows)
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = timeline.frames.compactMap { frames[$0.row]?[$0.column] }
        animation.keyTimes = timeline.keyTimes.map { NSNumber(value: $0) }
        animation.calculationMode = .discrete
        animation.duration = timeline.duration
        // Frames last a tenth of a second or more: no need to redraw at the display's full rate.
        animation.easeOffDisplay()
        if repeats {
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
        }
        sprite.add(animation, forKey: "frames")
    }
}

// MARK: - Pixels

/// Claude's pet: its body, eyes and legs, each moved on its own. Distances are in the drawing's
/// units, where a block is about 4 wide and 9 tall.
private final class PixelActor: PetActor {
    private let pet = CALayer()
    private let torso = CALayer()
    private let eyes = CAShapeLayer()
    private var legs: [CAShapeLayer] = []

    init(_ drawing: PixelPet, stage: CALayer, size: CGFloat) {
        let color = Color(hex: drawing.color).map { NSColor($0).cgColor } ?? NSColor.orange.cgColor
        let scale = size / max(drawing.size.width, drawing.size.height)
        pet.bounds = CGRect(origin: .zero, size: drawing.size)
        pet.anchorPoint = CGPoint(x: 0.5, y: 0)
        // Standing on the same line as the other pets' feet, a little off the ground.
        pet.position = CGPoint(x: size / 2, y: (size - drawing.size.height * scale) * 0.4)
        pet.setValue(scale, forKeyPath: "transform.scale")
        stage.addSublayer(pet)

        for block in drawing.legs {
            let leg = CAShapeLayer()
            // Reaching up into the body, so no gap opens while it bobs.
            leg.path = CGPath(rect: CGRect(x: block.minX, y: block.minY, width: block.width, height: block.height + 5), transform: nil)
            leg.fillColor = color
            pet.addSublayer(leg)
            legs.append(leg)
        }
        torso.bounds = pet.bounds
        torso.anchorPoint = CGPoint(x: 0.5, y: 0.25)
        torso.position = CGPoint(x: drawing.size.width / 2, y: drawing.size.height * 0.25)
        pet.addSublayer(torso)

        let body = CAShapeLayer(), shape = CGMutablePath()
        (drawing.body + drawing.eyes).forEach { shape.addRect($0.insetBy(dx: -0.05, dy: -0.05)) }
        body.path = shape.normalized(using: .winding) // One outline, so no seams show between blocks.
        body.fillColor = color
        torso.addSublayer(body)

        let sockets = CGMutablePath(), around = drawing.eyes.dropFirst().reduce(drawing.eyes[0]) { $0.union($1) }
        drawing.eyes.forEach { sockets.addRect($0.offsetBy(dx: -around.minX, dy: -around.minY)) }
        eyes.path = sockets
        eyes.fillColor = NSColor.black.cgColor
        eyes.bounds = CGRect(origin: .zero, size: around.size)
        eyes.position = CGPoint(x: around.midX, y: around.midY)
        torso.addSublayer(eyes)
    }

    func rest() { ([pet, torso, eyes] + legs).forEach { $0.removeAllAnimations() } }

    func pose(_ mood: PetMood) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        // Squeezed with a smile; slumped and looking at the ground when something went wrong.
        eyes.setValue(mood == .happy ? 0.4 : 1, forKeyPath: "transform.scale.y")
        eyes.setValue(mood == .sad ? -4.5 : mood == .waiting ? 1.2 : mood == .happy ? 1.5 : 0, forKeyPath: "transform.translation.y")
        torso.setValue(mood == .sad ? 0.82 : 1, forKeyPath: "transform.scale.y")
        CATransaction.commit()
    }

    func loop(_ mood: PetMood) {
        if mood == .waiting {
            // Two hops for attention, then a look up at you.
            hop([4, 3], duration: 2.2, span: 0.4, repeats: true)
            blink(at: 0.8, duration: 2.2, repeats: true)
            return
        }
        // On the go: legs in step, the body bobbing with them, eyes following its work, and every
        // so often a jump.
        step(duration: 0.56, repeats: true)
        torso.add(PetMotion.keyframes("transform.translation.y", [0, 1.8, 0, 1.8, 0], at: [0, 0.25, 0.5, 0.75, 1],
                                      duration: 0.56, repeats: true), forKey: "bob")
        pet.add(PetMotion.keyframes("transform.translation.x", [0, -1.6, -1.6, 1.6, 1.6, 0], at: [0, 0.1, 0.45, 0.55, 0.9, 1],
                                      duration: 4.48, repeats: true), forKey: "sway")
        eyes.add(PetMotion.keyframes("transform.translation.x", [0, -2.2, -2.2, 2.2, 2.2, 0], at: [0, 0.06, 0.42, 0.5, 0.92, 1],
                                     duration: 4.48, repeats: true), forKey: "look")
        blink(at: 0.46, duration: 4.48, repeats: true)
        pet.add(PetMotion.keyframes("transform.translation.y", [0, 0, 6, 0, 0], at: [0, 0.86, 0.91, 0.96, 1],
                                    duration: 8.96, repeats: true), forKey: "hop")
    }

    func play(_ mood: PetMood) {
        if mood == .happy {
            hop([7, 6, 4], duration: 1.3, span: 1, repeats: false)
        } else {
            pet.add(PetMotion.keyframes("transform.translation.x", [0, -2.5, 2.5, -1.6, 1, 0], at: [0, 0.2, 0.45, 0.65, 0.85, 1],
                                        duration: 0.6), forKey: "shake")
        }
    }

    func greet() {
        hop([5], duration: 0.42, span: 1, repeats: false)
        pet.add(PetMotion.keyframes("transform.rotation.z", [0, 0.11, -0.11, 0.07, 0], at: [0, 0.25, 0.55, 0.8, 1],
                                    duration: 0.85), forKey: "wiggle")
    }

    func gesture(_ count: Int) {
        switch count % 4 {
        case 1: blink(at: 0.1, duration: 0.5, repeats: false)
        case 2:
            eyes.add(PetMotion.keyframes("transform.translation.x", [0, -2.6, -2.6, 2.6, 2.6, 0], at: [0, 0.1, 0.42, 0.55, 0.88, 1],
                                         duration: 1.9), forKey: "look")
        case 3:
            torso.add(PetMotion.keyframes("transform.scale.y", [1, 0.93, 1.04, 1], at: [0, 0.4, 0.75, 1], duration: 1.1), forKey: "stretch")
            blink(at: 0.3, duration: 1.1, repeats: false)
        default: step(duration: 0.5, repeats: false)
        }
    }

    // MARK: Moves

    /// Jumps of these heights one after another, over the first `span` of the time.
    private func hop(_ heights: [Double], duration: Double, span: Double, repeats: Bool) {
        var values = [0.0], times = [0.0]
        for (index, height) in heights.enumerated() {
            let each = span / Double(heights.count), start = each * Double(index)
            values += [height, 0]
            times += [start + each / 2, start + each]
        }
        if span < 1 { values.append(0); times.append(1) }
        pet.add(PetMotion.keyframes("transform.translation.y", values, at: times, duration: duration, repeats: repeats), forKey: "hop")
    }

    /// Every other leg, then the rest.
    private func step(duration: Double, repeats: Bool) {
        for (index, leg) in legs.enumerated() {
            let values: [Double] = index.isMultiple(of: 2) ? [0, 3.4, 0, 0, 0] : [0, 0, 0, 3.4, 0]
            leg.add(PetMotion.keyframes("transform.translation.y", values, at: [0, 0.25, 0.5, 0.75, 1],
                                        duration: duration, repeats: repeats), forKey: "step")
        }
    }

    /// Shut and open again within a fifth of a second, starting at `moment` of the time.
    private func blink(at moment: Double, duration: Double, repeats: Bool) {
        let half = 0.09 / duration
        eyes.add(PetMotion.keyframes("transform.scale.y", [1, 1, 0.1, 1, 1], at: [0, moment, moment + half, moment + half * 2, 1],
                                     duration: duration, repeats: repeats), forKey: "blink")
    }
}
