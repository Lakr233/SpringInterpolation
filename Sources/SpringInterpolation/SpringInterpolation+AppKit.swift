#if canImport(AppKit) && !targetEnvironment(macCatalyst)

    import AppKit

    private func clampUnit(_ x: Double) -> Double {
        max(0, min(1, x))
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    public struct SpringTimingFunction: Equatable, Hashable, Sendable {
        public static let interface = Self(dampingRatio: 0.75, duration: 0.5)
        public static let drag = Self(dampingRatio: 0.7, duration: 0.6)
        public static let gentle = Self(dampingRatio: 0.9, duration: 0.8)
        public static let bouncy = Self(dampingRatio: 0.5, duration: 0.7)
        public static let stiff = Self(dampingRatio: 0.85, duration: 0.4)

        public let configuration: SpringInterpolation.Configuration
        public let duration: TimeInterval
        public let sampleCount: Int
        private let timingValues: [Double]

        public init(dampingRatio: Double = SpringInterpolation.Configuration.defaultDampingRatio, duration: TimeInterval = 1.0, sampleCount: Int = 256) {
            let config = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: dampingRatio, threshold: 0.0001, stopWhenHitTarget: true)
            self.init(configuration: config, duration: duration, sampleCount: sampleCount)
        }

        public init(configuration: SpringInterpolation.Configuration, duration: TimeInterval = 1.0, sampleCount: Int = 256) {
            self.configuration = configuration
            self.sampleCount = max(2, sampleCount)
            self.duration = duration

            let settling = configuration.settlingDuration
            let dt = (settling > 0 && settling < .infinity ? settling : duration) / Double(self.sampleCount - 1)
            var spring = SpringInterpolation(config: configuration, context: .init(targetPos: 1))
            timingValues = [0] + (1 ..< self.sampleCount - 1).map { _ in spring.update(withDeltaTime: dt) } + [1]
        }

        public func value(at fraction: Double) -> Double {
            let last = timingValues.count - 1
            let index = clampUnit(fraction) * Double(last)
            let lower = Int(index), upper = min(lower + 1, last)
            guard lower != upper else { return timingValues[lower] }
            return timingValues[lower] + (timingValues[upper] - timingValues[lower]) * (index - Double(lower))
        }

        public func value(atTime time: TimeInterval) -> Double {
            value(at: time / duration)
        }

        public func progressValues(count: Int = 10) -> [NSAnimation.Progress] {
            guard count > 0 else { return [] }
            return (0 ..< count).map { NSAnimation.Progress(value(at: Double($0) / Double(count - 1))) }
        }

        func makeAnimation(keyPath: String, count: Int = 60, valueAt: (CGFloat) -> some Any) -> CAKeyframeAnimation {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.duration = duration
            let fractions = (0 ..< count).map { Double($0) / Double(count - 1) }
            animation.values = fractions.map { valueAt(CGFloat(value(at: $0))) }
            animation.keyTimes = fractions.map(NSNumber.init(value:))
            animation.calculationMode = .linear
            return animation
        }

        public func keyframeAnimation(keyPath: String, from fromValue: CGFloat, to toValue: CGFloat, keyframeCount: Int = 60) -> CAKeyframeAnimation {
            makeAnimation(keyPath: keyPath, count: keyframeCount) { lerp(fromValue, toValue, $0) }
        }

        public func positionAnimation(from: CGPoint, to: CGPoint, keyframeCount: Int = 60) -> CAKeyframeAnimation {
            makeAnimation(keyPath: "position", count: keyframeCount) {
                NSValue(point: .init(x: lerp(from.x, to.x, $0), y: lerp(from.y, to.y, $0)))
            }
        }

        public func scaleAnimation(from: CGFloat, to: CGFloat, keyframeCount: Int = 60) -> CAKeyframeAnimation {
            keyframeAnimation(keyPath: "transform.scale", from: from, to: to, keyframeCount: keyframeCount)
        }

        public func opacityAnimation(from: CGFloat, to: CGFloat, keyframeCount: Int = 60) -> CAKeyframeAnimation {
            keyframeAnimation(keyPath: "opacity", from: from, to: to, keyframeCount: keyframeCount)
        }
    }

    public extension NSView {
        func animate(to frame: NSRect, timing: SpringTimingFunction, completion: (@Sendable () -> Void)? = nil) {
            let from = self.frame
            CATransaction.begin()
            CATransaction.setCompletionBlock(completion)
            layer?.add(timing.makeAnimation(keyPath: "bounds") {
                NSValue(rect: .init(x: 0, y: 0, width: lerp(from.width, frame.width, $0), height: lerp(from.height, frame.height, $0)))
            }, forKey: "springBounds")
            layer?.add(timing.positionAnimation(from: .init(x: from.midX, y: from.midY), to: .init(x: frame.midX, y: frame.midY)), forKey: "springPosition")
            self.frame = frame
            CATransaction.commit()
        }

        func animate(toAlpha alpha: CGFloat, timing: SpringTimingFunction, completion: (@Sendable () -> Void)? = nil) {
            guard let layer else {
                alphaValue = alpha
                completion?()
                return
            }
            CATransaction.begin()
            CATransaction.setCompletionBlock(completion)
            layer.add(timing.opacityAnimation(from: CGFloat(layer.opacity), to: alpha), forKey: "springOpacity")
            layer.opacity = Float(alpha)
            CATransaction.commit()
        }
    }

#endif
