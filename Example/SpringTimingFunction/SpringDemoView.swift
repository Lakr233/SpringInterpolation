import AppKit
import QuartzCore
import SpringInterpolation

class SpringDemoView: NSView {
    static let presets: [(String, SpringTimingFunction)] = [
        ("Interface", .interface), ("Drag", .drag), ("Gentle", .gentle), ("Bouncy", .bouncy), ("Stiff", .stiff),
    ]

    let box = NSView()
    let curve = SpringCurveView()
    lazy var damping = NSSlider(value: 0.75, minValue: 0.1, maxValue: 2, target: self, action: #selector(sync))
    lazy var duration = NSSlider(value: 0.5, minValue: 0.1, maxValue: 2, target: self, action: #selector(sync))
    let dampText = NSTextField(labelWithString: "")
    let durText = NSTextField(labelWithString: "")
    let popup = NSPopUpButton()
    let stack = NSStackView()

    var link: CADisplayLink?
    var started: CFTimeInterval = 0
    var reversed = false
    var span: (CGFloat, CGFloat) {
        reversed ? (max(50, bounds.width - 70), 50) : (50, max(50, bounds.width - 70))
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let bg: [(NSView, NSColor, CGFloat)] = [(self, .windowBackgroundColor, 0), (box, .systemBlue, 8), (curve, .controlBackgroundColor, 8)]
        for (v, c, r) in bg {
            v.wantsLayer = true
            v.layer?.backgroundColor = c.cgColor
            v.layer?.cornerRadius = r
        }
        curve.layer?.borderWidth = 1
        curve.layer?.borderColor = NSColor.separatorColor.cgColor

        popup.addItems(withTitles: Self.presets.map(\.0))
        popup.target = self
        popup.action = #selector(pick)

        let btns = NSStackView(views: [
            NSButton(title: "Animate", target: self, action: #selector(start)),
            NSButton(title: "Reset", target: self, action: #selector(reset)),
        ])
        btns.spacing = 12
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        ([popup, dampText, damping, durText, duration, btns] as [NSView]).forEach(stack.addArrangedSubview)
        [dampText, durText].forEach { stack.setCustomSpacing(4, after: $0) }
        let w: (NSView, CGFloat) -> NSLayoutConstraint = { $0.widthAnchor.constraint(equalToConstant: $1) }
        NSLayoutConstraint.activate(
            [w(popup, 150)]
                + btns.arrangedSubviews.map { w($0, 100) }
                + [damping, duration].map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) },
        )
        [box, curve, stack].forEach(addSubview)
        sync()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    override func viewWillMove(toWindow window: NSWindow?) {
        super.viewWillMove(toWindow: window)
        guard window == nil else { return }
        stop()
    }

    override func layout() {
        super.layout()
        let p: CGFloat = 20, w = max(0, bounds.width - p * 2), h = bounds.height * 0.4
        curve.frame = .init(x: p, y: bounds.height - p - h, width: w, height: h)
        box.frame = .init(x: link == nil ? span.0 : box.frame.origin.x, y: curve.frame.minY - 85, width: 50, height: 50)
        stack.frame = .init(x: p, y: p, width: w, height: max(0, box.frame.minY - p * 3))
    }

    @objc func sync() {
        let d = damping.doubleValue, t = duration.doubleValue
        curve.timing = .init(dampingRatio: d, duration: t)
        curve.needsDisplay = true
        dampText.stringValue = String(format: "Damping Ratio: %.2f", d)
        durText.stringValue = String(format: "Duration: %.2fs", t)
    }

    @objc func pick() {
        let i = popup.indexOfSelectedItem
        guard Self.presets.indices.contains(i) else { return }
        let p = Self.presets[i].1
        damping.doubleValue = p.configuration.dampingRatio
        duration.doubleValue = p.duration
        sync()
    }

    @objc func start() {
        guard link == nil else { return }
        started = CACurrentMediaTime()
        if abs(box.frame.origin.x - span.0) >= 1 {
            reversed.toggle()
        }
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc func reset() {
        stop()
        box.frame.origin.x = span.0
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc func tick(_: CADisplayLink) {
        guard link != nil else { return }
        let t = min(1, (CACurrentMediaTime() - started) / curve.timing.duration), (a, b) = span
        box.frame.origin.x = a + (b - a) * CGFloat(curve.timing.value(at: t))
        curve.progress = t
        curve.needsDisplay = true
        guard t >= 1 else { return }
        stop()
        reversed.toggle()
    }
}

class SpringCurveView: NSView {
    var timing: SpringTimingFunction = .interface
    var progress: Double = 0

    override func draw(_ rect: NSRect) {
        super.draw(rect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 30, dy: 30)
        guard !r.isEmpty else { return }
        let pt: (Double, Double) -> CGPoint = { .init(x: r.minX + r.width * CGFloat($0), y: r.minY + r.height * CGFloat($1) / 2) }
        func stroke(_ c: NSColor, _ pts: [CGPoint], width: CGFloat = 1, dash: [CGFloat] = []) {
            ctx.setStrokeColor(c.cgColor)
            ctx.setLineWidth(width)
            ctx.setLineDash(phase: 0, lengths: dash)
            ctx.strokeLineSegments(between: pts)
        }
        stroke(.separatorColor, (0 ... 10).map { Double($0) / 10 }.flatMap { [pt($0, 0), pt($0, 2), pt(0, $0 * 2), pt(1, $0 * 2)] }, width: 0.5)
        stroke(.labelColor, [pt(0, 0), pt(1, 0), pt(0, 0), pt(0, 2)])
        ctx.setStrokeColor(NSColor.systemBlue.cgColor)
        ctx.setLineWidth(2)
        ctx.addLines(between: (0 ... 200).map { Double($0) / 200 }.map { pt($0, timing.value(at: $0)) })
        ctx.strokePath()
        stroke(.systemGray.withAlphaComponent(0.5), [pt(0, 0), pt(1, 1)], dash: [4, 4])
        stroke(.systemRed.withAlphaComponent(0.3), [pt(0, 1), pt(1, 1)])
        if progress > 0, progress < 1 {
            let p = pt(progress, timing.value(at: progress))
            ctx.setFillColor(NSColor.systemRed.cgColor)
            ctx.fillEllipse(in: .init(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
        }
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor]
        for (s, x, y) in [
            ("0", r.minX - 10, r.minY - 15), ("1", r.minX - 10, r.midY - 5),
            ("2", r.minX - 10, r.maxY - 5), ("Time", r.maxX - 20, r.minY - 15),
            ("Value", r.minX + 5, r.maxY + 5),
        ] {
            s.draw(at: .init(x: x, y: y), withAttributes: a)
        }
    }
}
