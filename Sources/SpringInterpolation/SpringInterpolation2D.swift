import Foundation

public struct SpringInterpolation2D: Equatable, Hashable, Sendable {
    public struct Vec2D: Equatable, Hashable, Sendable {
        public let x, y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public var x, y: SpringInterpolation

    public init(_ config: SpringInterpolation.Configuration = .init(), _ context: SpringInterpolation.Context = .init()) {
        x = .init(config: config, context: context)
        y = .init(config: config, context: context)
    }

    @discardableResult
    public mutating func update(withDeltaTime interval: TimeInterval) -> Vec2D {
        .init(x: x.update(withDeltaTime: interval), y: y.update(withDeltaTime: interval))
    }

    public mutating func setCurrent(_ pos: Vec2D, vel: Vec2D = .init(x: 0, y: 0)) {
        x.setCurrent(pos.x, vel.x)
        y.setCurrent(pos.y, vel.y)
    }

    public mutating func setTarget(_ pos: Vec2D) {
        x.setTarget(pos.x)
        y.setTarget(pos.y)
    }

    public mutating func setThreshold(_ threshold: Double) {
        x.setThreshold(threshold)
        y.setThreshold(threshold)
    }

    public mutating func setConfig(_ config: SpringInterpolation.Configuration) {
        x.config = config
        y.config = config
    }

    public var completed: Bool {
        x.completed && y.completed
    }

    public var velocity: Vec2D {
        .init(x: x.context.currentVel, y: y.context.currentVel)
    }

    public var acceleration: Vec2D {
        .init(x: x.context.currentAcceleration, y: y.context.currentAcceleration)
    }

    public var deformation: Vec2D {
        .init(x: x.deformation, y: y.deformation)
    }

    public var deformationMagnitude: Double {
        max(x.deformation, y.deformation)
    }
}
