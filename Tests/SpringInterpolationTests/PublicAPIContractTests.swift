import Foundation
import SpringInterpolation
import XCTest

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
    import AppKit
    import QuartzCore
#endif

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func set() {
        lock.lock()
        flag = true
        lock.unlock()
    }

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

private func verifyProtocolConformances<T: Equatable & Hashable & Sendable>(
    _ a: T,
    equalCopy b: T,
    distinct c: T,
    file: StaticString = #filePath,
    line: UInt = #line,
) {
    XCTAssertEqual(a, b, file: file, line: line)
    XCTAssertNotEqual(a, c, file: file, line: line)
    XCTAssertEqual(a.hashValue, b.hashValue, file: file, line: line)

    let set: Set<T> = [a, b, c]
    XCTAssertEqual(set.count, 2, file: file, line: line)
    XCTAssertTrue(set.contains(a), file: file, line: line)
    XCTAssertTrue(set.contains(c), file: file, line: line)

    let sendableClosure: @Sendable () -> T = { a }
    XCTAssertEqual(sendableClosure(), b, file: file, line: line)
}

final class PublicAPIContractTests: XCTestCase {
    // MARK: - SpringInterpolation

    func testSpringInterpolationPublicSurface() {
        // Default init and all 4 parameter combinations
        var defaultSpring = SpringInterpolation()
        let customConfig = SpringInterpolation.Configuration(
            angularFrequency: 8,
            dampingRatio: 0.75,
            threshold: 0.01,
            stopWhenHitTarget: true,
        )
        let customContext = SpringInterpolation.Context(currentPos: 2, currentVel: 3, targetPos: 10)

        let configOnly = SpringInterpolation(config: customConfig)
        let contextOnly = SpringInterpolation(context: customContext)
        let both = SpringInterpolation(config: customConfig, context: customContext)

        XCTAssertEqual(defaultSpring.config, SpringInterpolation.Configuration())
        XCTAssertEqual(defaultSpring.context, SpringInterpolation.Context())
        XCTAssertEqual(configOnly.config, customConfig)
        XCTAssertEqual(configOnly.context, SpringInterpolation.Context())
        XCTAssertEqual(contextOnly.config, SpringInterpolation.Configuration())
        XCTAssertEqual(contextOnly.context, customContext)
        XCTAssertEqual(both.config, customConfig)
        XCTAssertEqual(both.context, customContext)

        // Mutable config & context properties
        defaultSpring.config = customConfig
        defaultSpring.context = customContext
        XCTAssertEqual(defaultSpring, both)

        // Read-only computed properties and exact return types
        let value: Double = defaultSpring.value
        let completed: Bool = defaultSpring.completed
        let deformation: Double = defaultSpring.deformation
        XCTAssertEqual(value, 2)
        XCTAssertFalse(completed)
        XCTAssertEqual(deformation, 0)

        // Mutating methods: setCurrent (1-arg default vel & 2-arg unlabeled), setTarget, setThreshold
        defaultSpring.setCurrent(5)
        XCTAssertEqual(defaultSpring.context.currentPos, 5)
        XCTAssertEqual(defaultSpring.context.currentVel, 0)

        defaultSpring.setCurrent(6, 1.5)
        XCTAssertEqual(defaultSpring.context.currentPos, 6)
        XCTAssertEqual(defaultSpring.context.currentVel, 1.5)

        defaultSpring.setTarget(20)
        XCTAssertEqual(defaultSpring.context.targetPos, 20)

        defaultSpring.setThreshold(0.05)
        XCTAssertEqual(defaultSpring.config.threshold, 0.05)

        // @discardableResult update(withDeltaTime:) — both discarded and captured
        defaultSpring.update(withDeltaTime: 0.016)
        let updatedValue: Double = defaultSpring.update(withDeltaTime: 0.016)
        XCTAssertEqual(updatedValue, defaultSpring.value)

        verifyProtocolConformances(
            both,
            equalCopy: SpringInterpolation(config: customConfig, context: customContext),
            distinct: defaultSpring,
        )
    }

    // MARK: - SpringInterpolation.Configuration

    func testConfigurationPublicSurface() {
        XCTAssertEqual(SpringInterpolation.Configuration.defaultAngularFrequency, 4)
        XCTAssertEqual(SpringInterpolation.Configuration.defaultDampingRatio, 1)

        var config = SpringInterpolation.Configuration()
        XCTAssertEqual(config.angularFrequency, 4)
        XCTAssertEqual(config.dampingRatio, 1)
        XCTAssertEqual(config.threshold, 0.0001)
        XCTAssertFalse(config.stopWhenHitTarget)
        XCTAssertEqual(config.deformationResponse, .default)

        // Presets
        let interfacePreset = SpringInterpolation.Configuration.forInterfaceAnimation
        XCTAssertEqual(interfacePreset.angularFrequency, 10)
        XCTAssertEqual(interfacePreset.dampingRatio, 0.75)
        XCTAssertEqual(interfacePreset.threshold, 1)
        XCTAssertTrue(interfacePreset.stopWhenHitTarget)
        XCTAssertEqual(interfacePreset.deformationResponse, .default)

        let dragPreset = SpringInterpolation.Configuration.forDragAnimation
        XCTAssertEqual(dragPreset.angularFrequency, 8)
        XCTAssertEqual(dragPreset.dampingRatio, 0.7)
        XCTAssertEqual(dragPreset.threshold, 1)
        XCTAssertFalse(dragPreset.stopWhenHitTarget)
        XCTAssertEqual(dragPreset.deformationResponse, .default)

        // Partial & full initializers
        let customResponse = SpringInterpolation.Configuration.DeformationResponse(
            velocityScale: 0.02,
            accelerationScale: 0.004,
            velocityInfluence: 0.5,
            maximum: 0.4,
        )
        let full = SpringInterpolation.Configuration(
            angularFrequency: 12,
            dampingRatio: 0.8,
            threshold: 0.001,
            stopWhenHitTarget: true,
            deformationResponse: customResponse,
        )
        XCTAssertEqual(full.angularFrequency, 12)
        XCTAssertEqual(full.dampingRatio, 0.8)
        XCTAssertEqual(full.threshold, 0.001)
        XCTAssertTrue(full.stopWhenHitTarget)
        XCTAssertEqual(full.deformationResponse, customResponse)

        // Mutating properties
        config.angularFrequency = 12
        config.dampingRatio = 0.8
        config.threshold = 0.001
        config.stopWhenHitTarget = true
        config.deformationResponse = customResponse
        XCTAssertEqual(config, full)

        // settlingDuration & generateParameters(deltaTime:)
        let settling: TimeInterval = config.settlingDuration
        XCTAssertGreaterThan(settling, 0)
        let params: SpringInterpolation.Parameters = config.generateParameters(deltaTime: 0.016)
        XCTAssertEqual(params.deltaTime, 0.016)

        verifyProtocolConformances(
            config,
            equalCopy: full,
            distinct: SpringInterpolation.Configuration(),
        )
    }

    // MARK: - SpringInterpolation.Configuration.DeformationResponse

    func testDeformationResponsePublicSurface() {
        let defaultStatic: SpringInterpolation.Configuration.DeformationResponse = .default
        var response = SpringInterpolation.Configuration.DeformationResponse()

        XCTAssertEqual(response, defaultStatic)
        XCTAssertEqual(response.velocityScale, 0.015)
        XCTAssertEqual(response.accelerationScale, 0.0025)
        XCTAssertEqual(response.velocityInfluence, 0.65)
        XCTAssertEqual(response.maximum, 0.35)

        let custom = SpringInterpolation.Configuration.DeformationResponse(
            velocityScale: 0.03,
            accelerationScale: 0.005,
            velocityInfluence: 0.4,
            maximum: 0.5,
        )
        response.velocityScale = 0.03
        response.accelerationScale = 0.005
        response.velocityInfluence = 0.4
        response.maximum = 0.5
        XCTAssertEqual(response, custom)

        // Partial default args
        let partial = SpringInterpolation.Configuration.DeformationResponse(maximum: 0.2)
        XCTAssertEqual(partial.velocityScale, 0.015)
        XCTAssertEqual(partial.accelerationScale, 0.0025)
        XCTAssertEqual(partial.velocityInfluence, 0.65)
        XCTAssertEqual(partial.maximum, 0.2)

        verifyProtocolConformances(
            response,
            equalCopy: custom,
            distinct: defaultStatic,
        )
    }

    // MARK: - SpringInterpolation.Context

    func testContextPublicSurfaceAndFullSynthesizedEquality() {
        let defaultCtx = SpringInterpolation.Context()
        XCTAssertEqual(defaultCtx.currentPos, 0)
        XCTAssertEqual(defaultCtx.currentVel, 0)
        XCTAssertEqual(defaultCtx.targetPos, 0)
        XCTAssertEqual(defaultCtx.currentAcceleration, 0)
        XCTAssertEqual(defaultCtx.velocityDelta, 0)
        XCTAssertEqual(defaultCtx.accelerationDelta, 0)
        XCTAssertEqual(defaultCtx.lastDeltaTime, 0)

        let partial = SpringInterpolation.Context(currentPos: 1)
        XCTAssertEqual(partial.currentPos, 1)
        XCTAssertEqual(partial.currentVel, 0)
        XCTAssertEqual(partial.targetPos, 0)

        let base = SpringInterpolation.Context(currentPos: 1, currentVel: 2, targetPos: 3)
        XCTAssertEqual(base.currentPos, 1)
        XCTAssertEqual(base.currentVel, 2)
        XCTAssertEqual(base.targetPos, 3)

        // Verify synthesized Equatable & Hashable cover all 7 stored properties
        var diffPos = base; diffPos.currentPos = 99
        var diffVel = base; diffVel.currentVel = 99
        var diffTarget = base; diffTarget.targetPos = 99
        var diffAcc = base; diffAcc.currentAcceleration = 99
        var diffVDelta = base; diffVDelta.velocityDelta = 99
        var diffADelta = base; diffADelta.accelerationDelta = 99
        var diffDt = base; diffDt.lastDeltaTime = 0.5

        for variant in [diffPos, diffVel, diffTarget, diffAcc, diffVDelta, diffADelta, diffDt] {
            verifyProtocolConformances(
                base,
                equalCopy: SpringInterpolation.Context(currentPos: 1, currentVel: 2, targetPos: 3),
                distinct: variant,
            )
        }
    }

    // MARK: - SpringInterpolation.Parameters

    func testParametersPublicSurface() {
        let params = SpringInterpolation.Parameters(
            deltaTime: 0.016,
            posPosCoef: 0.9,
            posVelCoef: 0.015,
            velPosCoef: -0.5,
            velVelCoef: 0.85,
        )
        let dt: Double = params.deltaTime
        let ppc: Double = params.posPosCoef
        let pvc: Double = params.posVelCoef
        let vpc: Double = params.velPosCoef
        let vvc: Double = params.velVelCoef

        XCTAssertEqual(dt, 0.016)
        XCTAssertEqual(ppc, 0.9)
        XCTAssertEqual(pvc, 0.015)
        XCTAssertEqual(vpc, -0.5)
        XCTAssertEqual(vvc, 0.85)

        let distinct = SpringInterpolation.Parameters(
            deltaTime: 0.032,
            posPosCoef: 0.9,
            posVelCoef: 0.015,
            velPosCoef: -0.5,
            velVelCoef: 0.85,
        )
        verifyProtocolConformances(
            params,
            equalCopy: SpringInterpolation.Parameters(
                deltaTime: 0.016,
                posPosCoef: 0.9,
                posVelCoef: 0.015,
                velPosCoef: -0.5,
                velVelCoef: 0.85,
            ),
            distinct: distinct,
        )
    }

    // MARK: - SpringInterpolation2D & Vec2D

    func testSpringInterpolation2DPublicSurface() {
        let vec = SpringInterpolation2D.Vec2D(x: 3, y: 4)
        let vx: Double = vec.x
        let vy: Double = vec.y
        XCTAssertEqual(vx, 3)
        XCTAssertEqual(vy, 4)

        verifyProtocolConformances(
            vec,
            equalCopy: SpringInterpolation2D.Vec2D(x: 3, y: 4),
            distinct: SpringInterpolation2D.Vec2D(x: 3, y: 5),
        )

        // Unlabeled init overloads (0, 1, 2 args)
        let cfg = SpringInterpolation.Configuration(angularFrequency: 9, dampingRatio: 0.8)
        let ctx = SpringInterpolation.Context(currentPos: 1, currentVel: 2, targetPos: 10)
        var sDefault = SpringInterpolation2D()
        let sOneArg = SpringInterpolation2D(cfg)
        let sTwoArgs = SpringInterpolation2D(cfg, ctx)

        XCTAssertEqual(sDefault.x.config, SpringInterpolation.Configuration())
        XCTAssertEqual(sDefault.y.config, SpringInterpolation.Configuration())
        XCTAssertEqual(sOneArg.x.config, cfg)
        XCTAssertEqual(sOneArg.y.config, cfg)
        XCTAssertEqual(sTwoArgs.x.context, ctx)
        XCTAssertEqual(sTwoArgs.y.context, ctx)

        // Mutable x and y axes
        sDefault.x = SpringInterpolation(config: cfg, context: ctx)
        sDefault.y = SpringInterpolation(config: cfg, context: ctx)
        XCTAssertEqual(sDefault, sTwoArgs)

        // setCurrent (1-arg default vel & 2-arg labeled vel:), setTarget, setThreshold, setConfig
        sDefault.setCurrent(.init(x: 1, y: 2))
        XCTAssertEqual(sDefault.velocity, .init(x: 0, y: 0))

        sDefault.setCurrent(.init(x: 1, y: 2), vel: .init(x: 3, y: 4))
        XCTAssertEqual(sDefault.velocity, .init(x: 3, y: 4))

        sDefault.setTarget(.init(x: 50, y: -50))
        XCTAssertEqual(sDefault.x.context.targetPos, 50)
        XCTAssertEqual(sDefault.y.context.targetPos, -50)

        sDefault.setThreshold(0.02)
        XCTAssertEqual(sDefault.x.config.threshold, 0.02)
        XCTAssertEqual(sDefault.y.config.threshold, 0.02)

        let cfg2 = SpringInterpolation.Configuration(angularFrequency: 6, dampingRatio: 1.2, threshold: 0.01)
        sDefault.setConfig(cfg2)
        XCTAssertEqual(sDefault.x.config, cfg2)
        XCTAssertEqual(sDefault.y.config, cfg2)

        // @discardableResult update(withDeltaTime:) — discarded and captured
        sDefault.update(withDeltaTime: 0.016)
        let pos: SpringInterpolation2D.Vec2D = sDefault.update(withDeltaTime: 0.016)
        XCTAssertEqual(pos.x, sDefault.x.value)
        XCTAssertEqual(pos.y, sDefault.y.value)

        // Computed properties & exact return types
        let completed: Bool = sDefault.completed
        let velocity: SpringInterpolation2D.Vec2D = sDefault.velocity
        let acceleration: SpringInterpolation2D.Vec2D = sDefault.acceleration
        let deformation: SpringInterpolation2D.Vec2D = sDefault.deformation
        let magnitude: Double = sDefault.deformationMagnitude

        XCTAssertFalse(completed)
        XCTAssertEqual(velocity.x, sDefault.x.context.currentVel)
        XCTAssertEqual(acceleration.y, sDefault.y.context.currentAcceleration)
        XCTAssertEqual(deformation.x, sDefault.x.deformation)
        XCTAssertEqual(magnitude, max(sDefault.x.deformation, sDefault.y.deformation))

        verifyProtocolConformances(
            sTwoArgs,
            equalCopy: SpringInterpolation2D(cfg, ctx),
            distinct: sDefault,
        )
    }

    // MARK: - AppKit Surface

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        func testSpringTimingFunctionPublicSurface() {
            // Default init(dampingRatio:duration:sampleCount:)
            let defaultTiming = SpringTimingFunction()
            XCTAssertEqual(defaultTiming.configuration.angularFrequency, 10.0)
            XCTAssertEqual(defaultTiming.configuration.dampingRatio, SpringInterpolation.Configuration.defaultDampingRatio)
            XCTAssertEqual(defaultTiming.configuration.threshold, 0.0001)
            XCTAssertTrue(defaultTiming.configuration.stopWhenHitTarget)
            XCTAssertEqual(defaultTiming.configuration.deformationResponse, .default)
            XCTAssertEqual(defaultTiming.duration, 1.0)
            XCTAssertEqual(defaultTiming.sampleCount, 256)

            // Custom init(dampingRatio:duration:sampleCount:)
            let customDamping = SpringTimingFunction(dampingRatio: 0.6, duration: 0.75, sampleCount: 128)
            XCTAssertEqual(customDamping.configuration.dampingRatio, 0.6)
            XCTAssertEqual(customDamping.duration, 0.75)
            XCTAssertEqual(customDamping.sampleCount, 128)

            // init(configuration:duration:sampleCount:) with default and custom args
            let cfg = SpringInterpolation.Configuration(angularFrequency: 7, dampingRatio: 1.1, threshold: 0.001)
            let fromConfigDefault = SpringTimingFunction(configuration: cfg)
            XCTAssertEqual(fromConfigDefault.configuration, cfg)
            XCTAssertEqual(fromConfigDefault.duration, 1.0)
            XCTAssertEqual(fromConfigDefault.sampleCount, 256)

            let fromConfigCustom = SpringTimingFunction(configuration: cfg, duration: 0.4, sampleCount: 64)
            XCTAssertEqual(fromConfigCustom.configuration, cfg)
            XCTAssertEqual(fromConfigCustom.duration, 0.4)
            XCTAssertEqual(fromConfigCustom.sampleCount, 64)

            // Value evaluation APIs
            let atFraction: Double = defaultTiming.value(at: 0.5)
            let atTime: Double = defaultTiming.value(atTime: 0.5)
            XCTAssertEqual(atFraction, atTime, accuracy: 1e-12)

            // All 5 presets
            let presets: [(SpringTimingFunction, Double, TimeInterval)] = [
                (.interface, 0.75, 0.5),
                (.drag, 0.7, 0.6),
                (.gentle, 0.9, 0.8),
                (.bouncy, 0.5, 0.7),
                (.stiff, 0.85, 0.4),
            ]
            for (preset, expectedDamping, expectedDuration) in presets {
                XCTAssertEqual(preset.configuration.angularFrequency, 10.0)
                XCTAssertEqual(preset.configuration.dampingRatio, expectedDamping)
                XCTAssertEqual(preset.duration, expectedDuration)
                XCTAssertEqual(preset.sampleCount, 256)
            }

            // progressValues(count:) default and explicit
            let defaultProgress: [NSAnimation.Progress] = SpringTimingFunction.interface.progressValues()
            XCTAssertEqual(defaultProgress.count, 10)
            let customProgress: [NSAnimation.Progress] = SpringTimingFunction.interface.progressValues(count: 5)
            XCTAssertEqual(customProgress.count, 5)

            // CAKeyframeAnimation builders — default keyframeCount (60) and explicit keyframeCount
            let kfDefault: CAKeyframeAnimation = SpringTimingFunction.interface.keyframeAnimation(
                keyPath: "cornerRadius",
                from: 0,
                to: 12,
            )
            XCTAssertEqual(kfDefault.keyPath, "cornerRadius")
            XCTAssertEqual(kfDefault.values?.count, 60)

            let kfCustom: CAKeyframeAnimation = SpringTimingFunction.interface.keyframeAnimation(
                keyPath: "borderWidth",
                from: 1,
                to: 4,
                keyframeCount: 8,
            )
            XCTAssertEqual(kfCustom.values?.count, 8)

            let posDefault: CAKeyframeAnimation = SpringTimingFunction.interface.positionAnimation(
                from: CGPoint(x: 0, y: 0),
                to: CGPoint(x: 10, y: 20),
            )
            XCTAssertEqual(posDefault.keyPath, "position")
            XCTAssertEqual(posDefault.values?.count, 60)

            let posCustom: CAKeyframeAnimation = SpringTimingFunction.interface.positionAnimation(
                from: CGPoint(x: 0, y: 0),
                to: CGPoint(x: 10, y: 20),
                keyframeCount: 6,
            )
            XCTAssertEqual(posCustom.values?.count, 6)

            let scaleDefault: CAKeyframeAnimation = SpringTimingFunction.interface.scaleAnimation(from: 1, to: 2)
            XCTAssertEqual(scaleDefault.keyPath, "transform.scale")
            XCTAssertEqual(scaleDefault.values?.count, 60)

            let scaleCustom: CAKeyframeAnimation = SpringTimingFunction.interface.scaleAnimation(
                from: 1,
                to: 2,
                keyframeCount: 7,
            )
            XCTAssertEqual(scaleCustom.values?.count, 7)

            let opacityDefault: CAKeyframeAnimation = SpringTimingFunction.interface.opacityAnimation(from: 0, to: 1)
            XCTAssertEqual(opacityDefault.keyPath, "opacity")
            XCTAssertEqual(opacityDefault.values?.count, 60)

            let opacityCustom: CAKeyframeAnimation = SpringTimingFunction.interface.opacityAnimation(
                from: 0,
                to: 1,
                keyframeCount: 9,
            )
            XCTAssertEqual(opacityCustom.values?.count, 9)

            // Equatable/Hashable/Sendable including duration inequality when timingValues match
            let sameConfigDifferentDuration = SpringTimingFunction(dampingRatio: 0.75, duration: 1.25, sampleCount: 256)
            XCTAssertEqual(
                SpringTimingFunction.interface.value(at: 0.25),
                sameConfigDifferentDuration.value(at: 0.25),
            )
            verifyProtocolConformances(
                SpringTimingFunction.interface,
                equalCopy: SpringTimingFunction(dampingRatio: 0.75, duration: 0.5, sampleCount: 256),
                distinct: sameConfigDifferentDuration,
            )
            verifyProtocolConformances(
                fromConfigDefault,
                equalCopy: SpringTimingFunction(configuration: cfg, duration: 1.0, sampleCount: 256),
                distinct: fromConfigCustom,
            )
        }

        @MainActor
        func testNSViewAnimationExtensionPublicSurface() {
            let timing = SpringTimingFunction(dampingRatio: 0.8, duration: 0.01, sampleCount: 16)
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))

            // Default completion omitted
            view.animate(to: NSRect(x: 10, y: 10, width: 60, height: 60), timing: timing)
            XCTAssertEqual(view.frame, NSRect(x: 10, y: 10, width: 60, height: 60))

            view.animate(toAlpha: 0.5, timing: timing)
            XCTAssertEqual(view.alphaValue, 0.5, accuracy: 1e-6)

            // Explicit @Sendable completion provided
            let frameFlag = LockedFlag()
            view.animate(to: NSRect(x: 20, y: 20, width: 80, height: 80), timing: timing) {
                frameFlag.set()
            }
            XCTAssertEqual(view.frame, NSRect(x: 20, y: 20, width: 80, height: 80))

            let alphaFlag = LockedFlag()
            view.animate(toAlpha: 0.9, timing: timing) {
                alphaFlag.set()
            }
            XCTAssertEqual(view.alphaValue, 0.9, accuracy: 1e-6)
            XCTAssertTrue(alphaFlag.isSet)

            CATransaction.flush()
            let deadline = Date().addingTimeInterval(0.5)
            while !frameFlag.isSet, Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            XCTAssertTrue(frameFlag.isSet)
        }
    #endif
}
