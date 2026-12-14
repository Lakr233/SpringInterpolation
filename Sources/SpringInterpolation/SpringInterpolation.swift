import Foundation

public struct SpringInterpolation: Equatable, Hashable, Sendable {
    public struct Parameters: Equatable, Hashable, Sendable {
        public let deltaTime, posPosCoef, posVelCoef, velPosCoef, velVelCoef: Double

        public init(deltaTime: Double, posPosCoef: Double, posVelCoef: Double, velPosCoef: Double, velVelCoef: Double) {
            self.deltaTime = deltaTime
            self.posPosCoef = posPosCoef
            self.posVelCoef = posVelCoef
            self.velPosCoef = velPosCoef
            self.velVelCoef = velVelCoef
        }
    }

    public struct Context: Equatable, Hashable, Sendable {
        public var currentPos, currentVel, targetPos: Double
        public var currentAcceleration: Double = 0, velocityDelta: Double = 0, accelerationDelta: Double = 0
        public var lastDeltaTime: TimeInterval = 0

        public init(currentPos: Double = 0, currentVel: Double = 0, targetPos: Double = 0) {
            self.currentPos = currentPos
            self.currentVel = currentVel
            self.targetPos = targetPos
        }
    }

    public struct Configuration: Equatable, Hashable, Sendable {
        public struct DeformationResponse: Equatable, Hashable, Sendable {
            public static let `default` = Self()

            public var velocityScale, accelerationScale, velocityInfluence, maximum: Double

            var isValid: Bool {
                velocityScale >= 0 && accelerationScale >= 0 && (0 ... 1).contains(velocityInfluence) && maximum >= 0
            }

            public init(velocityScale: Double = 0.015, accelerationScale: Double = 0.0025, velocityInfluence: Double = 0.65, maximum: Double = 0.35) {
                self.velocityScale = velocityScale
                self.accelerationScale = accelerationScale
                self.velocityInfluence = velocityInfluence
                self.maximum = maximum
                assert(isValid)
            }
        }

        public static let defaultAngularFrequency: Double = 4
        public static let defaultDampingRatio: Double = 1
        public static let forInterfaceAnimation = Self(angularFrequency: 10, dampingRatio: 0.75, threshold: 1, stopWhenHitTarget: true)
        public static let forDragAnimation = Self(angularFrequency: 8, dampingRatio: 0.7, threshold: 1, stopWhenHitTarget: false)

        public var angularFrequency, dampingRatio, threshold: Double
        public var stopWhenHitTarget: Bool
        public var deformationResponse: DeformationResponse

        public init(angularFrequency: Double = defaultAngularFrequency, dampingRatio: Double = defaultDampingRatio, threshold: Double = 0.0001, stopWhenHitTarget: Bool = false, deformationResponse: DeformationResponse = .default) {
            self.angularFrequency = angularFrequency
            self.dampingRatio = dampingRatio
            self.threshold = threshold
            self.stopWhenHitTarget = stopWhenHitTarget
            self.deformationResponse = deformationResponse
            assert(angularFrequency > 0 && dampingRatio > 0 && threshold >= 0 && deformationResponse.isValid)
        }

        public var settlingDuration: TimeInterval {
            let omega = angularFrequency, zeta = dampingRatio
            guard omega != 0 else { return 0 }
            guard zeta != 0 else { return .infinity }
            let decay = zeta < 1 ? zeta * omega : (zeta > 1 ? omega * (zeta - sqrt(zeta * zeta - 1)) : omega)
            return -log(max(threshold, .ulpOfOne)) / decay
        }

        public func generateParameters(deltaTime: Double) -> Parameters {
            let omega = angularFrequency, zeta = dampingRatio
            let c: (pp: Double, pv: Double, vp: Double, vv: Double)
            if omega < .ulpOfOne {
                c = (1, 0, 0, 1)
            } else if zeta > 1 + .ulpOfOne {
                let za = -omega * zeta, zb = omega * sqrt(zeta * zeta - 1)
                let z1 = za - zb, z2 = za + zb
                let e1 = exp(z1 * deltaTime), e2 = exp(z2 * deltaTime)
                let invTwoZb = 1 / (2 * zb)
                let e1Over = e1 * invTwoZb, e2Over = e2 * invTwoZb
                let z1e1Over = z1 * e1Over, z2e2Over = z2 * e2Over
                c = (e1Over * z2 - z2e2Over + e2, -e1Over + e2Over, (z1e1Over - z2e2Over + e2) * z2, -z1e1Over + z2e2Over)
            } else if zeta < 1 - .ulpOfOne {
                let omegaZeta = omega * zeta, alpha = omega * sqrt(1 - zeta * zeta)
                let expTerm = exp(-omegaZeta * deltaTime), invAlpha = 1 / alpha
                let cosTerm = cos(alpha * deltaTime), sinTerm = sin(alpha * deltaTime)
                let expSin = expTerm * sinTerm, expCos = expTerm * cosTerm
                let expOmegaSin = expTerm * omegaZeta * sinTerm * invAlpha
                c = (expCos + expOmegaSin, expSin * invAlpha, -expSin * alpha - omegaZeta * expOmegaSin, expCos - expOmegaSin)
            } else {
                let expTerm = exp(-omega * deltaTime)
                let timeExp = deltaTime * expTerm, timeExpFreq = timeExp * omega
                c = (timeExpFreq + expTerm, timeExp, -omega * timeExpFreq, -timeExpFreq + expTerm)
            }
            return .init(deltaTime: deltaTime, posPosCoef: c.pp, posVelCoef: c.pv, velPosCoef: c.vp, velVelCoef: c.vv)
        }
    }

    public var config: Configuration
    public var context: Context

    public var value: Double {
        context.currentPos
    }

    public var completed: Bool {
        abs(context.currentPos.distance(to: context.targetPos)).isLessThanOrEqualTo(config.threshold)
    }

    public var deformation: Double {
        let r = config.deformationResponse
        let vel = 1 - exp(-abs(context.velocityDelta) * r.velocityScale)
        let acc = 1 - exp(-abs(context.accelerationDelta) * r.accelerationScale)
        return min(r.maximum, vel * r.velocityInfluence + acc * (1 - r.velocityInfluence))
    }

    public init(config: Configuration = .init(), context: Context = .init()) {
        self.config = config
        self.context = context
    }

    @discardableResult
    public mutating func update(withDeltaTime interval: TimeInterval) -> Double {
        let target = context.targetPos, oldPos = context.currentPos - target, oldVel = context.currentVel
        let dt = max(interval, 0), p = config.generateParameters(deltaTime: dt)
        let newPos = oldPos * p.posPosCoef + oldVel * p.posVelCoef + target
        let newVel = oldPos * p.velPosCoef + oldVel * p.velVelCoef
        let hitTarget = abs(newPos - target) < config.threshold

        if hitTarget, config.stopWhenHitTarget {
            context = .init(currentPos: target, targetPos: target)
        } else {
            let newAcc = dt > 0 ? (newVel - oldVel) / dt : 0
            context.currentPos = hitTarget ? target : newPos
            context.currentVel = newVel
            context.velocityDelta = abs(newVel - oldVel)
            context.accelerationDelta = abs(newAcc - context.currentAcceleration)
            context.currentAcceleration = newAcc
        }
        context.lastDeltaTime = dt
        return context.currentPos
    }

    public mutating func setCurrent(_ pos: Double, _ vel: Double = 0) {
        context = .init(currentPos: pos, currentVel: vel, targetPos: context.targetPos)
    }

    public mutating func setTarget(_ pos: Double) {
        context.targetPos = pos
    }

    public mutating func setThreshold(_ threshold: Double) {
        config.threshold = threshold
    }
}
