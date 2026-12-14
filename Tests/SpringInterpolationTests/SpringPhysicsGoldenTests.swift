import Foundation
import SpringInterpolation
import XCTest

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
    import AppKit
    import QuartzCore
#endif

private final class AtomicCompletionFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var called = false

    func markCalled() {
        lock.lock()
        called = true
        lock.unlock()
    }

    var isCalled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return called
    }
}

final class SpringPhysicsGoldenTests: XCTestCase {
    private let tol = 1e-12

    private struct StepGolden {
        let pos: Double
        let vel: Double
        let acc: Double
        let vDelta: Double
        let aDelta: Double
        let deformation: Double
        let completed: Bool
    }

    private func assertTrajectory(
        config: SpringInterpolation.Configuration,
        startPos: Double,
        startVel: Double,
        target: Double,
        dt: TimeInterval,
        expected: [StepGolden],
        file: StaticString = #filePath,
        line: UInt = #line,
    ) {
        var spring = SpringInterpolation(config: config)
        spring.setCurrent(startPos, startVel)
        spring.setTarget(target)

        for (index, golden) in expected.enumerated() {
            let returned = spring.update(withDeltaTime: dt)
            let step = index + 1
            XCTAssertEqual(returned, spring.value, accuracy: 0, "step \(step) return != value", file: file, line: line)
            XCTAssertEqual(returned, golden.pos, accuracy: tol, "step \(step) pos", file: file, line: line)
            XCTAssertEqual(spring.context.currentVel, golden.vel, accuracy: tol, "step \(step) vel", file: file, line: line)
            XCTAssertEqual(spring.context.currentAcceleration, golden.acc, accuracy: tol, "step \(step) acc", file: file, line: line)
            XCTAssertEqual(spring.context.velocityDelta, golden.vDelta, accuracy: tol, "step \(step) vDelta", file: file, line: line)
            XCTAssertEqual(spring.context.accelerationDelta, golden.aDelta, accuracy: tol, "step \(step) aDelta", file: file, line: line)
            XCTAssertEqual(spring.context.lastDeltaTime, max(dt, 0), accuracy: 0, "step \(step) lastDeltaTime", file: file, line: line)
            XCTAssertEqual(spring.deformation, golden.deformation, accuracy: tol, "step \(step) deformation", file: file, line: line)
            XCTAssertEqual(spring.completed, golden.completed, "step \(step) completed", file: file, line: line)
        }
    }

    // MARK: - generateParameters Regimes & Edge Cases

    func testGenerateParametersGoldenAcrossAllRegimes() {
        // Underdamped (omega=10, zeta=0.5)
        let under = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 0.5)
        let u016 = under.generateParameters(deltaTime: 0.016)
        XCTAssertEqual(u016.deltaTime, 0.016)
        XCTAssertEqual(u016.posPosCoef, 0.9878818161445593, accuracy: tol)
        XCTAssertEqual(u016.posVelCoef, 0.014722643337529415, accuracy: tol)
        XCTAssertEqual(u016.velPosCoef, -1.4722643337529413, accuracy: tol)
        XCTAssertEqual(u016.velVelCoef, 0.8406553827692651, accuracy: tol)

        let u01 = under.generateParameters(deltaTime: 0.1)
        XCTAssertEqual(u01.deltaTime, 0.1)
        XCTAssertEqual(u01.posPosCoef, 0.6597001533917017, accuracy: tol)
        XCTAssertEqual(u01.posVelCoef, 0.0533507195114693, accuracy: tol)
        XCTAssertEqual(u01.velPosCoef, -5.335071951146929, accuracy: tol)
        XCTAssertEqual(u01.velVelCoef, 0.12619295827700877, accuracy: tol)

        // Direct call does NOT clamp negative deltaTime (exponential growth, raw deltaTime stored)
        let uNeg = under.generateParameters(deltaTime: -0.05)
        XCTAssertEqual(uNeg.deltaTime, -0.05)
        XCTAssertEqual(uNeg.posPosCoef, 0.8544486824714743, accuracy: tol)
        XCTAssertEqual(uNeg.posVelCoef, -0.06221370633657468, accuracy: tol)
        XCTAssertEqual(uNeg.velPosCoef, 6.221370633657467, accuracy: tol)
        XCTAssertEqual(uNeg.velVelCoef, 1.4765857458372211, accuracy: tol)

        // Critically damped (omega=4, zeta=1.0)
        let crit = SpringInterpolation.Configuration(angularFrequency: 4, dampingRatio: 1.0)
        let c016 = crit.generateParameters(deltaTime: 0.016)
        XCTAssertEqual(c016.deltaTime, 0.016)
        XCTAssertEqual(c016.posPosCoef, 0.9980373195006962, accuracy: tol)
        XCTAssertEqual(c016.posVelCoef, 0.015008079992491671, accuracy: tol)
        XCTAssertEqual(c016.velPosCoef, -0.24012927987986674, accuracy: tol)
        XCTAssertEqual(c016.velVelCoef, 0.8779726795607627, accuracy: tol)

        let c025 = crit.generateParameters(deltaTime: 0.25)
        XCTAssertEqual(c025.deltaTime, 0.25)
        XCTAssertEqual(c025.posPosCoef, 0.7357588823428847, accuracy: tol)
        XCTAssertEqual(c025.posVelCoef, 0.09196986029286058, accuracy: tol)
        XCTAssertEqual(c025.velPosCoef, -1.4715177646857693, accuracy: tol)
        XCTAssertEqual(c025.velVelCoef, 0.0, accuracy: tol)

        // Critically damped ± .ulpOfOne inclusive band (and NaN fallback)
        var critPlusUlp = crit
        critPlusUlp.dampingRatio = 1.0 + .ulpOfOne
        XCTAssertEqual(critPlusUlp.generateParameters(deltaTime: 0.25), c025)

        var critMinusUlp = crit
        critMinusUlp.dampingRatio = 1.0 - .ulpOfOne
        XCTAssertEqual(critMinusUlp.generateParameters(deltaTime: 0.25), c025)

        var critNaN = crit
        critNaN.dampingRatio = .nan
        XCTAssertEqual(critNaN.generateParameters(deltaTime: 0.25), c025)

        var justOver = crit
        justOver.dampingRatio = 1.0 + 2 * .ulpOfOne
        let justOverParams = justOver.generateParameters(deltaTime: 0.25)
        XCTAssertNotEqual(justOverParams, c025)
        XCTAssertEqual(justOverParams.posPosCoef, 0.735758881967205, accuracy: tol)

        var justUnder = crit
        justUnder.dampingRatio = 1.0 - 2 * .ulpOfOne
        let justUnderParams = justUnder.generateParameters(deltaTime: 0.25)
        XCTAssertEqual(justUnderParams.posPosCoef, 0.7357588823428847, accuracy: tol)
        XCTAssertEqual(justUnderParams.velVelCoef, 5.551115123125783e-17, accuracy: 1e-18)

        // Overdamped (omega=6, zeta=1.8)
        let over = SpringInterpolation.Configuration(angularFrequency: 6, dampingRatio: 1.8)
        let o016 = over.generateParameters(deltaTime: 0.016)
        XCTAssertEqual(o016.deltaTime, 0.016)
        XCTAssertEqual(o016.posPosCoef, 0.9958830615047211, accuracy: tol)
        XCTAssertEqual(o016.posVelCoef, 0.013507255665061856, accuracy: tol)
        XCTAssertEqual(o016.velPosCoef, -0.4862612039422268, accuracy: tol)
        XCTAssertEqual(o016.velVelCoef, 0.704126339139385, accuracy: tol)

        let o02 = over.generateParameters(deltaTime: 0.2)
        XCTAssertEqual(o02.deltaTime, 0.2)
        XCTAssertEqual(o02.posPosCoef, 0.7633669614238286, accuracy: tol)
        XCTAssertEqual(o02.posVelCoef, 0.037625287901569174, accuracy: tol)
        XCTAssertEqual(o02.velPosCoef, -1.3545103644564906, accuracy: tol)
        XCTAssertEqual(o02.velVelCoef, -0.049339257250065466, accuracy: tol)

        // angularFrequency < .ulpOfOne (0, sub-ulp, negative) -> frozen identity (posVelCoef == 0)
        for badFreq in [0.0, Double.ulpOfOne * 0.5, -5.0] {
            var frozen = SpringInterpolation.Configuration()
            frozen.angularFrequency = badFreq
            let p = frozen.generateParameters(deltaTime: 0.25)
            XCTAssertEqual(p, SpringInterpolation.Parameters(
                deltaTime: 0.25,
                posPosCoef: 1,
                posVelCoef: 0,
                velPosCoef: 0,
                velVelCoef: 1,
            ))
        }

        // dampingRatio == 0 (mutated post-init) -> undamped harmonic oscillator
        var zeroDamp = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 1)
        zeroDamp.dampingRatio = 0
        let zd = zeroDamp.generateParameters(deltaTime: 0.1)
        XCTAssertEqual(zd.posPosCoef, 0.5403023058681398, accuracy: tol)
        XCTAssertEqual(zd.posVelCoef, 0.08414709848078966, accuracy: tol)
        XCTAssertEqual(zd.velPosCoef, -8.414709848078965, accuracy: tol)
        XCTAssertEqual(zd.velVelCoef, 0.5403023058681398, accuracy: tol)

        // Negative dampingRatio: -1 < zeta < 0 grows; zeta < -1 produces NaN
        var negDampGrow = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 1)
        negDampGrow.dampingRatio = -0.5
        let ndg = negDampGrow.generateParameters(deltaTime: 0.05)
        XCTAssertEqual(ndg.posPosCoef, 0.8544486824714743, accuracy: tol)
        XCTAssertEqual(ndg.posVelCoef, 0.06221370633657468, accuracy: tol)
        XCTAssertEqual(ndg.velPosCoef, -6.221370633657467, accuracy: tol)
        XCTAssertEqual(ndg.velVelCoef, 1.4765857458372211, accuracy: tol)

        var negDampNaN = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 1)
        negDampNaN.dampingRatio = -1.5
        let ndn = negDampNaN.generateParameters(deltaTime: 0.05)
        XCTAssertTrue(ndn.posPosCoef.isNaN)
        XCTAssertTrue(ndn.posVelCoef.isNaN)
        XCTAssertTrue(ndn.velPosCoef.isNaN)
        XCTAssertTrue(ndn.velVelCoef.isNaN)
    }

    // MARK: - Multi-Step Golden Trajectories

    func testUnderdampedTrajectoryGolden() {
        let cfg = SpringInterpolation.Configuration(
            angularFrequency: 10,
            dampingRatio: 0.5,
            threshold: 0.0001,
            stopWhenHitTarget: false,
        )
        assertTrajectory(
            config: cfg,
            startPos: 0,
            startVel: 0,
            target: 100,
            dt: 0.05,
            expected: [
                StepGolden(pos: 10.440547345507937, vel: 377.34520347490684, acc: 7546.904069498137, vDelta: 377.34520347490684, aDelta: 7546.904069498137, deformation: 0.35, completed: false),
                StepGolden(pos: 34.02998466082984, vel: 533.507195114693, acc: 3123.239832795723, vDelta: 156.16199163978615, aDelta: 4423.664236702414, deformation: 0.35, completed: false),
                StepGolden(pos: 61.049253455742814, vel: 525.4244313351902, acc: -161.65527559005568, vDelta: 8.082763779502784, aDelta: 3284.8951083857787, deformation: 0.35, completed: false),
                StepGolden(pos: 84.94256348541124, vel: 419.27962966633174, acc: -2122.8960333771693, vDelta: 106.14480166885846, aDelta: 1961.2407577871136, deformation: 0.35, completed: false),
                StepGolden(pos: 102.33595799066924, vel: 274.10989870570234, acc: -2903.394619212588, vDelta: 145.1697309606294, aDelta: 780.4985858354189, deformation: 0.35, completed: false),
                StepGolden(pos: 112.43547674084118, vel: 133.24264401804106, acc: -2817.3450937532252, vDelta: 140.86725468766127, aDelta: 86.04952545936294, deformation: 0.35, completed: false),
                StepGolden(pos: 116.16499216592626, vel: 22.128235055606716, acc: -2222.2881792486864, vDelta: 111.11440896243434, aDelta: 595.0569145045388, deformation: 0.35, completed: false),
                StepGolden(pos: 115.31227684140494, vel: -49.52987974191488, acc: -1433.1622959504318, vDelta: 71.65811479752159, aDelta: 789.1258832982546, deformation: 0.35, completed: false),
            ],
        )
    }

    func testCriticallyDampedTrajectoryGolden() {
        let cfg = SpringInterpolation.Configuration(
            angularFrequency: 4,
            dampingRatio: 1.0,
            threshold: 0.0001,
            stopWhenHitTarget: false,
        )
        assertTrajectory(
            config: cfg,
            startPos: 0,
            startVel: 0,
            target: 100,
            dt: 0.1,
            expected: [
                StepGolden(pos: 6.155193555010484, vel: 107.2512073657023, acc: 1072.512073657023, vDelta: 107.2512073657023, aDelta: 1072.512073657023, deformation: 0.35, completed: false),
                StepGolden(pos: 19.1207864589001, vel: 143.78526851751096, acc: 365.3406115180866, vDelta: 36.53406115180866, aDelta: 707.1714621389364, deformation: 0.35, completed: false),
                StepGolden(pos: 33.737273379315525, vel: 144.57322171785705, acc: 7.879532003460952, vDelta: 0.7879532003460952, aDelta: 357.4610795146256, deformation: 0.21443185039712978, completed: false),
                StepGolden(pos: 47.50690532138958, vel: 129.2137715165795, acc: -153.59450201277554, vDelta: 15.359450201277554, aDelta: 161.4740340162365, deformation: 0.25000639643301553, completed: false),
                StepGolden(pos: 59.39941502901618, vel: 108.26822658929018, acc: -209.4554492728932, vDelta: 20.94554492728932, aDelta: 55.860947260117655, deformation: 0.2208684249566459, completed: false),
                StepGolden(pos: 69.15589588159975, vel: 87.08923515783603, acc: -211.7899143145415, vDelta: 21.17899143145415, aDelta: 2.334465041648315, deformation: 0.17894583443914303, completed: false),
                StepGolden(pos: 76.89217620241718, vel: 68.10727014024414, acc: -189.8196501759189, vDelta: 18.98196501759189, aDelta: 21.97026413862261, deformation: 0.17976405262549325, completed: false),
                StepGolden(pos: 82.87987432908619, vel: 52.17562109230876, acc: -159.3164904793538, vDelta: 15.93164904793538, aDelta: 30.503159696565092, deformation: 0.1638653712745512, completed: false),
            ],
        )
    }

    func testOverdampedTrajectoryGolden() {
        let cfg = SpringInterpolation.Configuration(
            angularFrequency: 6,
            dampingRatio: 1.8,
            threshold: 0.0001,
            stopWhenHitTarget: false,
        )
        assertTrajectory(
            config: cfg,
            startPos: 0,
            startVel: 0,
            target: 100,
            dt: 0.1,
            expected: [
                StepGolden(pos: 9.594505759324406, vel: 139.36074012379362, acc: 1393.607401237936, vDelta: 139.36074012379362, aDelta: 1393.607401237936, deformation: 0.35, completed: false),
                StepGolden(pos: 23.663303857617137, vel: 135.45103644564904, acc: -39.09703678144581, vDelta: 3.909703678144581, aDelta: 1432.704438019382, deformation: 0.35, completed: false),
                StepGolden(pos: 36.23092053480953, vel: 115.57922354527928, acc: -198.7181290036976, vDelta: 19.87181290036976, aDelta: 159.6210922222518, deformation: 0.28270701107328716, completed: false),
                StepGolden(pos: 46.82347246348858, vel: 96.7157925812435, acc: -188.6343096403577, vDelta: 18.86343096403577, aDelta: 10.083819363339899, deformation: 0.1689014196160582, completed: false),
                StepGolden(pos: 55.66949313719384, vel: 80.6732860241867, acc: -160.4250655705681, vDelta: 16.04250655705681, aDelta: 28.209244069789605, deformation: 0.16285062464073075, completed: false),
                StepGolden(pos: 63.04575529588046, vel: 67.25627232370073, acc: -134.17013700485967, vDelta: 13.417013700485967, aDelta: 26.25492856570844, deformation: 0.14072792625109268, completed: false),
                StepGolden(pos: 69.19491129038714, vel: 56.06577099492506, acc: -111.90501328775667, vDelta: 11.190501328775667, aDelta: 22.265123717102995, deformation: 0.11939140609972392, completed: false),
                StepGolden(pos: 74.32088711786923, vel: 46.73653294053176, acc: -93.292380543933, vDelta: 9.3292380543933, aDelta: 18.612632743823667, deformation: 0.10079538840321976, completed: false),
            ],
        )
    }

    func testZeroAngularFrequencyTrajectoryFrozen() {
        var cfg = SpringInterpolation.Configuration(angularFrequency: 4, dampingRatio: 1)
        cfg.angularFrequency = 0

        assertTrajectory(
            config: cfg,
            startPos: 10,
            startVel: 5,
            target: 100,
            dt: 0.1,
            expected: [
                StepGolden(pos: 10, vel: 5, acc: 0, vDelta: 0, aDelta: 0, deformation: 0, completed: false),
                StepGolden(pos: 10, vel: 5, acc: 0, vDelta: 0, aDelta: 0, deformation: 0, completed: false),
            ],
        )
    }

    func testZeroDampingRatioTrajectoryGolden() {
        var cfg = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 1)
        cfg.dampingRatio = 0

        assertTrajectory(
            config: cfg,
            startPos: 0,
            startVel: 0,
            target: 100,
            dt: 0.05,
            expected: [
                StepGolden(pos: 12.241743810962731, vel: 479.425538604203, acc: 9588.510772084059, vDelta: 479.425538604203, aDelta: 9588.510772084059, deformation: 0.35, completed: false),
                StepGolden(pos: 45.96976941318602, vel: 841.4709848078965, acc: 7240.9089240738695, vDelta: 362.0454462036935, aDelta: 2347.6018480101893, deformation: 0.35, completed: false),
                StepGolden(pos: 92.9262798332297, vel: 997.4949866040545, acc: 3120.4800359231604, vDelta: 156.02400179615802, aDelta: 4120.428888150709, deformation: 0.35, completed: false),
                StepGolden(pos: 141.61468365471424, vel: 909.2974268256818, acc: -1763.9511955674539, vDelta: 88.19755977837269, aDelta: 4884.431231490615, deformation: 0.35, completed: false),
                StepGolden(pos: 180.11436155469337, vel: 598.4721441039566, acc: -6216.505654434504, vDelta: 310.8252827217252, aDelta: 4452.554458867051, deformation: 0.35, completed: false),
                StepGolden(pos: 198.99924966004457, vel: 141.12000805986725, acc: -9147.042720881785, vDelta: 457.3521360440893, aDelta: 2930.537066447281, deformation: 0.35, completed: false),
            ],
        )
    }

    func testNonZeroInitialVelocityTrajectoryGolden() {
        let cfg = SpringInterpolation.Configuration(
            angularFrequency: 10,
            dampingRatio: 0.5,
            threshold: 0.0001,
            stopWhenHitTarget: false,
        )
        assertTrajectory(
            config: cfg,
            startPos: 10,
            startVel: 50,
            target: 100,
            dt: 0.05,
            expected: [
                StepGolden(pos: 21.283218628331667, vel: 365.52314928091687, acc: 6310.462985618337, vDelta: 315.52314928091687, aDelta: 6310.462985618337, deformation: 0.35, completed: false),
                StepGolden(pos: 43.294522170320306, vel: 486.46612351707415, acc: 2418.8594847231457, vDelta: 120.94297423615728, aDelta: 3891.6035008951917, deformation: 0.35, completed: false),
                StepGolden(pos: 67.57145026684448, vel: 466.0861399070404, acc: -407.5996722006755, vDelta: 20.379983610033776, aDelta: 2826.459156923821, deformation: 0.35, completed: false),
                StepGolden(pos: 88.54470528520177, vel: 363.91640347367644, acc: -2043.3947286672787, vDelta: 102.16973643336394, aDelta: 1635.7950564666032, deformation: 0.35, completed: false),
            ],
        )
    }

    // MARK: - Negative / Zero / NaN DeltaTime Handling

    func testUpdateZeroAndNegativeDeltaTimeBehavior() {
        for nonPositiveDt in [0.0, -0.1] {
            var spring = SpringInterpolation(
                config: .init(angularFrequency: 10, dampingRatio: 0.5, threshold: 0.0001, stopWhenHitTarget: false),
            )
            spring.setCurrent(0)
            spring.setTarget(100)
            spring.update(withDeltaTime: 0.05)

            let prevPos = spring.value
            let prevVel = spring.context.currentVel
            let prevAcc = spring.context.currentAcceleration

            let ret = spring.update(withDeltaTime: nonPositiveDt)
            XCTAssertEqual(ret, prevPos, accuracy: tol)
            XCTAssertEqual(spring.value, 10.440547345507937, accuracy: tol)
            XCTAssertEqual(spring.context.currentVel, prevVel, accuracy: tol)
            XCTAssertEqual(spring.context.lastDeltaTime, 0)
            XCTAssertEqual(spring.context.currentAcceleration, 0)
            XCTAssertEqual(spring.context.velocityDelta, 0)
            XCTAssertEqual(spring.context.accelerationDelta, abs(prevAcc), accuracy: tol)
            XCTAssertEqual(spring.deformation, 0.3499999977606547, accuracy: tol)
        }

        // Threshold snapping STILL runs when dt <= 0!
        var snapStop = SpringInterpolation(
            config: .init(angularFrequency: 10, dampingRatio: 0.5, threshold: 1.0, stopWhenHitTarget: true),
            context: .init(currentPos: 99.5, currentVel: 25, targetPos: 100),
        )
        snapStop.context.currentAcceleration = 40
        let snappedPos = snapStop.update(withDeltaTime: -0.05)
        XCTAssertEqual(snappedPos, 100)
        XCTAssertEqual(snapStop.context.lastDeltaTime, 0)
        XCTAssertEqual(snapStop.context.currentVel, 0)
        XCTAssertEqual(snapStop.context.currentAcceleration, 0)
        XCTAssertEqual(snapStop.context.velocityDelta, 0)
        XCTAssertEqual(snapStop.context.accelerationDelta, 0)

        var snapContinue = SpringInterpolation(
            config: .init(angularFrequency: 10, dampingRatio: 0.5, threshold: 1.0, stopWhenHitTarget: false),
            context: .init(currentPos: 99.5, currentVel: 25, targetPos: 100),
        )
        snapContinue.context.currentAcceleration = -40
        let snappedPosContinue = snapContinue.update(withDeltaTime: 0)
        XCTAssertEqual(snappedPosContinue, 100)
        XCTAssertEqual(snapContinue.context.lastDeltaTime, 0)
        XCTAssertEqual(snapContinue.context.currentVel, 25)
        XCTAssertEqual(snapContinue.context.currentAcceleration, 0)
        XCTAssertEqual(snapContinue.context.velocityDelta, 0)
        XCTAssertEqual(snapContinue.context.accelerationDelta, 40)

        // NaN deltaTime propagates via max(Double.nan, 0) == .nan
        var nanSpring = SpringInterpolation()
        nanSpring.setTarget(10)
        let nanVal = nanSpring.update(withDeltaTime: .nan)
        XCTAssertTrue(nanVal.isNaN)
        XCTAssertTrue(nanSpring.context.lastDeltaTime.isNaN)
        XCTAssertFalse(nanSpring.completed)
    }

    // MARK: - stopWhenHitTarget & Threshold Boundaries

    func testStopWhenHitTargetTrueVsFalseGolden() {
        let stopCfg = SpringInterpolation.Configuration(
            angularFrequency: 10,
            dampingRatio: 0.5,
            threshold: 5.0,
            stopWhenHitTarget: true,
        )
        var stopSpring = SpringInterpolation(config: stopCfg)
        stopSpring.setCurrent(0)
        stopSpring.setTarget(100)
        for _ in 0 ..< 4 {
            stopSpring.update(withDeltaTime: 0.05)
        }
        XCTAssertEqual(stopSpring.value, 84.94256348541124, accuracy: tol)
        XCTAssertFalse(stopSpring.completed)

        // Step 5 hits within threshold 5.0 (raw newPos = 102.33595799...): snaps & zeros velocity/accel/deltas while preserving lastDeltaTime
        let stopStep5 = stopSpring.update(withDeltaTime: 0.05)
        XCTAssertEqual(stopStep5, 100.0)
        XCTAssertEqual(stopSpring.context.currentVel, 0.0)
        XCTAssertEqual(stopSpring.context.currentAcceleration, 0.0)
        XCTAssertEqual(stopSpring.context.velocityDelta, 0.0)
        XCTAssertEqual(stopSpring.context.accelerationDelta, 0.0)
        XCTAssertEqual(stopSpring.context.lastDeltaTime, 0.05)
        XCTAssertEqual(stopSpring.deformation, 0.0)
        XCTAssertTrue(stopSpring.completed)

        // Step 6 remains permanently stopped at target
        let stopStep6 = stopSpring.update(withDeltaTime: 0.05)
        XCTAssertEqual(stopStep6, 100.0)
        XCTAssertEqual(stopSpring.context.currentVel, 0.0)
        XCTAssertTrue(stopSpring.completed)

        // Same setup with stopWhenHitTarget == false
        let contCfg = SpringInterpolation.Configuration(
            angularFrequency: 10,
            dampingRatio: 0.5,
            threshold: 5.0,
            stopWhenHitTarget: false,
        )
        var contSpring = SpringInterpolation(config: contCfg)
        contSpring.setCurrent(0)
        contSpring.setTarget(100)
        for _ in 0 ..< 4 {
            contSpring.update(withDeltaTime: 0.05)
        }

        // Step 5 STILL snaps currentPos to 100.0, but preserves velocity/accel/deltas/deformation
        let contStep5 = contSpring.update(withDeltaTime: 0.05)
        XCTAssertEqual(contStep5, 100.0)
        XCTAssertEqual(contSpring.context.currentVel, 274.10989870570234, accuracy: tol)
        XCTAssertEqual(contSpring.context.currentAcceleration, -2903.394619212588, accuracy: tol)
        XCTAssertEqual(contSpring.context.velocityDelta, 145.1697309606294, accuracy: tol)
        XCTAssertEqual(contSpring.context.accelerationDelta, 780.4985858354189, accuracy: tol)
        XCTAssertEqual(contSpring.context.lastDeltaTime, 0.05)
        XCTAssertEqual(contSpring.deformation, 0.35, accuracy: tol)
        XCTAssertTrue(contSpring.completed)

        // Step 6: preserved velocity carries spring PAST target (overshoot!)
        let contStep6 = contSpring.update(withDeltaTime: 0.05)
        XCTAssertEqual(contStep6, 110.34340555015893, accuracy: tol)
        XCTAssertEqual(contSpring.context.currentVel, 142.05726945102026, accuracy: tol)
        XCTAssertEqual(contSpring.context.currentAcceleration, -2641.0525850936415, accuracy: tol)
        XCTAssertFalse(contSpring.completed)

        let contStep7 = contSpring.update(withDeltaTime: 0.05)
        XCTAssertEqual(contStep7, 114.62396032116519, accuracy: tol)
        XCTAssertEqual(contSpring.context.currentVel, 34.590739010683755, accuracy: tol)
        XCTAssertFalse(contSpring.completed)
    }

    func testThresholdStrictVsInclusiveBoundary() {
        // Exact equality: abs(newPos - targetPos) == threshold
        // update checks `<`, completed checks `<=`
        var eqSpring = SpringInterpolation(
            config: .init(angularFrequency: 4, dampingRatio: 1, threshold: 1.0, stopWhenHitTarget: true),
            context: .init(currentPos: 9.0, currentVel: 25.0, targetPos: 10.0),
        )
        let afterZeroDt = eqSpring.update(withDeltaTime: 0)
        XCTAssertEqual(afterZeroDt, 9.0, "Strict `<` must NOT snap when distance == threshold")
        XCTAssertEqual(eqSpring.context.currentVel, 25.0, "stopWhenHitTarget must NOT zero velocity at exact boundary")
        XCTAssertTrue(eqSpring.completed, "completed uses `<=` so distance == threshold must be true")

        // Strict interior: distance < threshold
        var insideSpring = SpringInterpolation(
            config: .init(angularFrequency: 4, dampingRatio: 1, threshold: 1.0, stopWhenHitTarget: true),
            context: .init(currentPos: 9.0001, currentVel: 25.0, targetPos: 10.0),
        )
        let snapped = insideSpring.update(withDeltaTime: 0)
        XCTAssertEqual(snapped, 10.0)
        XCTAssertEqual(insideSpring.context.currentVel, 0.0)
        XCTAssertTrue(insideSpring.completed)

        // threshold == 0: update never snaps or stops even when at target; completed is true iff currentPos == targetPos
        var zeroThresh = SpringInterpolation(
            config: .init(angularFrequency: 4, dampingRatio: 1, threshold: 0, stopWhenHitTarget: true),
            context: .init(currentPos: 10.0, currentVel: 100.0, targetPos: 10.0),
        )
        XCTAssertTrue(zeroThresh.completed, "completed checks position only and ignores velocity")
        let ztVal = zeroThresh.update(withDeltaTime: 0)
        XCTAssertEqual(ztVal, 10.0)
        XCTAssertEqual(zeroThresh.context.currentVel, 100.0, "abs(0) < 0 is false, so stopWhenHitTarget does not trigger")

        // Negative threshold via setThreshold (no assert)
        var negThresh = SpringInterpolation(
            config: .init(angularFrequency: 4, dampingRatio: 1, threshold: 0.1, stopWhenHitTarget: true),
            context: .init(currentPos: 10.0, currentVel: 5.0, targetPos: 10.0),
        )
        negThresh.setThreshold(-0.5)
        XCTAssertFalse(negThresh.completed)
        negThresh.update(withDeltaTime: 0)
        XCTAssertEqual(negThresh.context.currentVel, 5.0)

        // NaN operand -> both false
        var nanTarget = SpringInterpolation(context: .init(currentPos: 0, currentVel: 0, targetPos: .nan))
        XCTAssertFalse(nanTarget.completed)
        nanTarget.setThreshold(.nan)
        nanTarget.context.targetPos = 0
        XCTAssertFalse(nanTarget.completed)
    }

    // MARK: - State Reset Semantics

    func testSetCurrentVsSetTargetVsSetThresholdResets() {
        var spring = SpringInterpolation(config: .init(angularFrequency: 10, dampingRatio: 0.5))
        spring.setCurrent(0)
        spring.setTarget(100)
        spring.update(withDeltaTime: 0.05)

        let savedPos = spring.context.currentPos
        let savedVel = spring.context.currentVel
        let savedAcc = spring.context.currentAcceleration
        let savedVDelta = spring.context.velocityDelta
        let savedADelta = spring.context.accelerationDelta
        let savedDt = spring.context.lastDeltaTime
        XCTAssertNotEqual(savedAcc, 0)
        XCTAssertNotEqual(savedVDelta, 0)
        XCTAssertNotEqual(savedADelta, 0)
        XCTAssertEqual(savedDt, 0.05)

        // setTarget only mutates targetPos
        spring.setTarget(250)
        XCTAssertEqual(spring.context.targetPos, 250)
        XCTAssertEqual(spring.context.currentPos, savedPos)
        XCTAssertEqual(spring.context.currentVel, savedVel)
        XCTAssertEqual(spring.context.currentAcceleration, savedAcc)
        XCTAssertEqual(spring.context.velocityDelta, savedVDelta)
        XCTAssertEqual(spring.context.accelerationDelta, savedADelta)
        XCTAssertEqual(spring.context.lastDeltaTime, savedDt)

        // setThreshold only mutates config.threshold
        spring.setThreshold(0.25)
        XCTAssertEqual(spring.config.threshold, 0.25)
        XCTAssertEqual(spring.context.currentAcceleration, savedAcc)
        XCTAssertEqual(spring.context.lastDeltaTime, savedDt)

        // setCurrent resets acceleration, velocityDelta, accelerationDelta, lastDeltaTime, leaves targetPos intact
        spring.setCurrent(42, 7.5)
        XCTAssertEqual(spring.context.currentPos, 42)
        XCTAssertEqual(spring.context.currentVel, 7.5)
        XCTAssertEqual(spring.context.targetPos, 250)
        XCTAssertEqual(spring.context.currentAcceleration, 0)
        XCTAssertEqual(spring.context.velocityDelta, 0)
        XCTAssertEqual(spring.context.accelerationDelta, 0)
        XCTAssertEqual(spring.context.lastDeltaTime, 0)

        // Default vel == 0
        spring.update(withDeltaTime: 0.05)
        spring.setCurrent(12)
        XCTAssertEqual(spring.context.currentPos, 12)
        XCTAssertEqual(spring.context.currentVel, 0)
        XCTAssertEqual(spring.context.targetPos, 250)
        XCTAssertEqual(spring.context.currentAcceleration, 0)
        XCTAssertEqual(spring.context.velocityDelta, 0)
        XCTAssertEqual(spring.context.accelerationDelta, 0)
        XCTAssertEqual(spring.context.lastDeltaTime, 0)
    }

    // MARK: - Deformation Calculations & Clamping Nuances

    func testDeformationGoldenAndClampingNuances() {
        var spring = SpringInterpolation()
        XCTAssertEqual(spring.deformation, 0.0)

        spring.context.velocityDelta = 20.0
        spring.context.accelerationDelta = 150.0
        XCTAssertEqual(spring.deformation, 0.27791690898004306, accuracy: tol)

        spring.context.velocityDelta = 5.0
        spring.context.accelerationDelta = 40.0
        XCTAssertEqual(spring.deformation, 0.0802736375738548, accuracy: tol)

        // Negative delta uses abs(...)
        spring.context.velocityDelta = -5.0
        spring.context.accelerationDelta = -40.0
        XCTAssertEqual(spring.deformation, 0.0802736375738548, accuracy: tol)

        // Upper clamp to maximum
        spring.context.velocityDelta = 10000.0
        spring.context.accelerationDelta = 100_000.0
        XCTAssertEqual(spring.deformation, 0.35, accuracy: tol)

        // maximum > 1.0 still bounded by 1.0 because each contribution <= 1.0
        spring.config.deformationResponse.maximum = 2.5
        XCTAssertEqual(spring.deformation, 1.0, accuracy: tol)

        // Pure velocity (velocityInfluence = 1) vs pure acceleration (velocityInfluence = 0)
        spring.config.deformationResponse = .init(velocityScale: 0.1, accelerationScale: 0.01, velocityInfluence: 1.0, maximum: 1.0)
        spring.context.velocityDelta = 10.0
        spring.context.accelerationDelta = 0.0
        XCTAssertEqual(spring.deformation, 1.0 - exp(-1.0), accuracy: tol)

        spring.config.deformationResponse.velocityInfluence = 0.0
        XCTAssertEqual(spring.deformation, 0.0, accuracy: tol)

        // No lower clamp at 0: mutated negative maximum yields negative deformation
        spring.config.deformationResponse.maximum = -0.5
        XCTAssertEqual(spring.deformation, -0.5, accuracy: tol)
    }

    // MARK: - settlingDuration Regimes & Edge Cases

    func testSettlingDurationGoldenAcrossAllRegimes() {
        // Underdamped
        let under = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 0.5, threshold: 0.0001)
        XCTAssertEqual(under.settlingDuration, 1.8420680743952365, accuracy: tol)

        // Critically damped
        let crit = SpringInterpolation.Configuration(angularFrequency: 4, dampingRatio: 1.0, threshold: 0.0001)
        XCTAssertEqual(crit.settlingDuration, 2.3025850929940455, accuracy: tol)

        // Overdamped
        let over = SpringInterpolation.Configuration(angularFrequency: 6, dampingRatio: 1.8, threshold: 0.0001)
        XCTAssertEqual(over.settlingDuration, 5.060564650759985, accuracy: tol)

        // Direct comparison against 1.0 (no ± .ulpOfOne band)
        var nearBelow = crit
        nearBelow.dampingRatio = 1.0 - .ulpOfOne
        XCTAssertEqual(nearBelow.settlingDuration, 2.302585092994046, accuracy: tol)

        var nearAbove = crit
        nearAbove.dampingRatio = 1.0 + .ulpOfOne
        XCTAssertEqual(nearAbove.settlingDuration, 2.3025851415173983, accuracy: tol)
        XCTAssertGreaterThan(abs(nearAbove.settlingDuration - crit.settlingDuration), 1e-8)

        // angularFrequency == 0 -> 0; sub-ulp -> huge positive; negative -> negative
        var zeroFreq = crit
        zeroFreq.angularFrequency = 0
        XCTAssertEqual(zeroFreq.settlingDuration, 0.0)

        var subUlpFreq = crit
        subUlpFreq.angularFrequency = 0.5 * .ulpOfOne
        XCTAssertEqual(subUlpFreq.settlingDuration, 8.295937093437474e16, accuracy: 1e5)

        var negFreq = crit
        negFreq.angularFrequency = -4.0
        XCTAssertEqual(negFreq.settlingDuration, -2.3025850929940455, accuracy: tol)

        // dampingRatio == 0 -> .infinity
        var zeroDamp = under
        zeroDamp.dampingRatio = 0
        XCTAssertEqual(zeroDamp.settlingDuration, .infinity)

        // threshold <= 0 clamped to .ulpOfOne
        let zeroThresh = SpringInterpolation.Configuration(angularFrequency: 4, dampingRatio: 1.0, threshold: 0)
        XCTAssertEqual(zeroThresh.settlingDuration, 9.010913347279288, accuracy: tol)

        var negThresh = crit
        negThresh.threshold = -1.0
        XCTAssertEqual(negThresh.settlingDuration, 9.010913347279288, accuracy: tol)

        // threshold == 1.0 (both built-in presets!) -> 0.0; threshold > 1.0 -> negative
        XCTAssertEqual(SpringInterpolation.Configuration.forInterfaceAnimation.settlingDuration, 0.0)
        XCTAssertEqual(SpringInterpolation.Configuration.forDragAnimation.settlingDuration, 0.0)

        let largeThresh = SpringInterpolation.Configuration(angularFrequency: 4, dampingRatio: 1.0, threshold: 2.0)
        XCTAssertEqual(largeThresh.settlingDuration, -0.17328679513998632, accuracy: tol)

        // Huge overdamping ratio underflows (zeta - sqrt(zeta^2 - 1)) to 0 -> .infinity
        let hugeOver = SpringInterpolation.Configuration(angularFrequency: 4, dampingRatio: 1e12, threshold: 0.0001)
        XCTAssertTrue(hugeOver.settlingDuration.isInfinite)
    }

    // MARK: - SpringInterpolation2D Golden Trajectories & Semantics

    func testSpringInterpolation2DTrajectoryAndDeformationMagnitudeGolden() {
        // Large displacement trajectory with initial velocities
        var s2d = SpringInterpolation2D(.init(angularFrequency: 10, dampingRatio: 0.6, threshold: 0.0001, stopWhenHitTarget: false))
        s2d.setCurrent(.init(x: 0, y: 50), vel: .init(x: 10, y: -20))
        s2d.setTarget(.init(x: 100, y: -30))

        let expectedLarge: [(pos: (Double, Double), vel: (Double, Double), acc: (Double, Double), def: (Double, Double), mag: Double)] = [
            ((10.490118323913322, 41.17517303569447), (365.26998045368936, -297.80765573250085), (7105.399609073786, -5556.1531146500165), (0.35, 0.35), 0.35),
            ((32.72903906579174, 23.226228692503753), (492.9876196017585, -395.4351843406437), (2554.352782961383, -1952.5505721628565), (0.35, 0.35), 0.35),
            ((57.32089556986585, 3.574875323037382), (472.30471314236263, -376.20120521477384), (-413.6581291879179, 384.67958251739674), (0.35, 0.35), 0.35),
            ((78.67587116907086, -13.392295610681174), (373.98628887220826, -296.37390231992674), (-1966.3684854030873, 1596.5460578969419), (0.35, 0.35), 0.35),
            ((94.32222959372763, -25.762121195687357), (251.16436388134545, -197.99120705743655), (-2456.438499817256, 1967.6539052498038), (0.35, 0.35), 0.35),
        ]

        for (i, exp) in expectedLarge.enumerated() {
            let pos = s2d.update(withDeltaTime: 0.05)
            XCTAssertEqual(pos.x, exp.pos.0, accuracy: tol, "large step \(i + 1) x")
            XCTAssertEqual(pos.y, exp.pos.1, accuracy: tol, "large step \(i + 1) y")
            XCTAssertEqual(s2d.velocity.x, exp.vel.0, accuracy: tol, "large step \(i + 1) vx")
            XCTAssertEqual(s2d.velocity.y, exp.vel.1, accuracy: tol, "large step \(i + 1) vy")
            XCTAssertEqual(s2d.acceleration.x, exp.acc.0, accuracy: tol, "large step \(i + 1) ax")
            XCTAssertEqual(s2d.acceleration.y, exp.acc.1, accuracy: tol, "large step \(i + 1) ay")
            XCTAssertEqual(s2d.deformation.x, exp.def.0, accuracy: tol, "large step \(i + 1) dx")
            XCTAssertEqual(s2d.deformation.y, exp.def.1, accuracy: tol, "large step \(i + 1) dy")
            XCTAssertEqual(s2d.deformationMagnitude, exp.mag, accuracy: tol, "large step \(i + 1) mag")
        }

        // Unsaturated asymmetric displacement to lock down L-infinity max(x.deformation, y.deformation) != hypot
        var sUnsat = SpringInterpolation2D(.init(angularFrequency: 4, dampingRatio: 1, threshold: 0.0001, stopWhenHitTarget: false))
        sUnsat.setCurrent(.init(x: 0, y: 0))
        sUnsat.setTarget(.init(x: 10, y: 2))

        let expectedUnsat: [(pos: (Double, Double), def: (Double, Double), mag: Double)] = [
            ((0.6155193555010481, 0.1231038711002097), (0.1789085314448532, 0.038855696813572246), 0.1789085314448532),
            ((1.9120786458900092, 0.38241572917800193), (0.09137860279000515, 0.019244509724776208), 0.09137860279000515),
            ((3.373727337931551, 0.6747454675863103), (0.030688786364800963, 0.006353630116266617), 0.030688786364800963),
            ((4.750690532138956, 0.9501381064277914), (0.028651864163500837, 0.005802621846797018), 0.028651864163500837),
        ]

        for (i, exp) in expectedUnsat.enumerated() {
            let pos = sUnsat.update(withDeltaTime: 0.1)
            XCTAssertEqual(pos.x, exp.pos.0, accuracy: tol, "unsat step \(i + 1) x")
            XCTAssertEqual(pos.y, exp.pos.1, accuracy: tol, "unsat step \(i + 1) y")
            XCTAssertEqual(sUnsat.deformation.x, exp.def.0, accuracy: tol, "unsat step \(i + 1) dx")
            XCTAssertEqual(sUnsat.deformation.y, exp.def.1, accuracy: tol, "unsat step \(i + 1) dy")
            XCTAssertEqual(sUnsat.deformationMagnitude, exp.mag, accuracy: tol, "unsat step \(i + 1) mag")
            XCTAssertGreaterThan(abs(sUnsat.deformationMagnitude - hypot(sUnsat.deformation.x, sUnsat.deformation.y)), 1e-4)
        }

        // setCurrent resets derived fields on both axes while preserving target
        sUnsat.setCurrent(.init(x: 1, y: 2), vel: .init(x: 3, y: 4))
        XCTAssertEqual(sUnsat.x.context.targetPos, 10)
        XCTAssertEqual(sUnsat.y.context.targetPos, 2)
        XCTAssertEqual(sUnsat.acceleration, .init(x: 0, y: 0))
        XCTAssertEqual(sUnsat.x.context.velocityDelta, 0)
        XCTAssertEqual(sUnsat.y.context.velocityDelta, 0)
        XCTAssertEqual(sUnsat.x.context.accelerationDelta, 0)
        XCTAssertEqual(sUnsat.y.context.accelerationDelta, 0)
        XCTAssertEqual(sUnsat.x.context.lastDeltaTime, 0)
        XCTAssertEqual(sUnsat.y.context.lastDeltaTime, 0)

        // completed == x.completed && y.completed
        sUnsat.setThreshold(0.5)
        sUnsat.setTarget(.init(x: 10, y: 20))
        sUnsat.setCurrent(.init(x: 10, y: 0))
        XCTAssertTrue(sUnsat.x.completed)
        XCTAssertFalse(sUnsat.y.completed)
        XCTAssertFalse(sUnsat.completed)

        sUnsat.setCurrent(.init(x: 0, y: 20))
        XCTAssertFalse(sUnsat.x.completed)
        XCTAssertTrue(sUnsat.y.completed)
        XCTAssertFalse(sUnsat.completed)

        sUnsat.setCurrent(.init(x: 9.7, y: 20.3))
        XCTAssertTrue(sUnsat.completed)
    }

    // MARK: - AppKit SpringTimingFunction & NSView Golden Tests

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        func testSpringTimingFunctionGoldenValuesAndPresets() {
            let fracs: [Double] = [0.0, 0.25, 0.5, 0.75, 1.0, -0.5, 1.5]

            let cases: [(name: String, timing: SpringTimingFunction, expected: [Double])] = [
                (
                    "custom_dr0.5",
                    SpringTimingFunction(dampingRatio: 0.5, duration: 1.0, sampleCount: 256),
                    [0.0, 1.1094867861309794, 0.9954861800329036, 1.0, 1.0, 0.0, 1.0],
                ),
                (
                    "custom_cfg_over",
                    SpringTimingFunction(
                        configuration: .init(angularFrequency: 6.0, dampingRatio: 1.5, threshold: 0.001, stopWhenHitTarget: false),
                        duration: 0.8,
                        sampleCount: 64,
                    ),
                    [0.0, 0.791557669978089, 0.9629197535722238, 0.9934087046331925, 1.0, 0.0, 1.0],
                ),
                (
                    "interface",
                    .interface,
                    [0.0, 0.942745124197219, 1.0150805663974158, 1.0, 1.0, 0.0, 1.0],
                ),
                (
                    "drag",
                    .drag,
                    [0.0, 1.0003727260007895, 1.0099459419604822, 1.0, 1.0, 0.0, 1.0],
                ),
                (
                    "gentle",
                    .gentle,
                    [0.0, 0.7705652679322631, 0.9898069105787448, 1.0, 1.0, 0.0, 1.0],
                ),
                (
                    "bouncy",
                    .bouncy,
                    [0.0, 1.1094867861309794, 0.9954861800329036, 1.0, 1.0, 0.0, 1.0],
                ),
                (
                    "stiff",
                    .stiff,
                    [0.0, 0.8259547486780644, 1.005009813053655, 1.0018840432115887, 1.0, 0.0, 1.0],
                ),
            ]

            for testCase in cases {
                for (fraction, expectedValue) in zip(fracs, testCase.expected) {
                    XCTAssertEqual(
                        testCase.timing.value(at: fraction),
                        expectedValue,
                        accuracy: tol,
                        "\(testCase.name) at \(fraction)",
                    )
                }
                // Critical NaN subtlety: max(0, min(1, .nan)) == 1.0 without crashing
                XCTAssertEqual(testCase.timing.value(at: .nan), 1.0, "\(testCase.name) at .nan")
            }

            // Varying duration does NOT change timingValues when settlingDuration is finite positive
            let altDuration = SpringTimingFunction(dampingRatio: 0.5, duration: 3.5, sampleCount: 256)
            for f in fracs {
                XCTAssertEqual(altDuration.value(at: f), SpringTimingFunction.bouncy.value(at: f), accuracy: 0)
            }
            XCTAssertNotEqual(altDuration, SpringTimingFunction.bouncy)

            // value(atTime:) normal, duration == 0, duration < 0
            let iface = SpringTimingFunction.interface // duration = 0.5
            XCTAssertEqual(iface.value(atTime: 0.0), 0.0, accuracy: tol)
            XCTAssertEqual(iface.value(atTime: 0.125), 0.942745124197219, accuracy: tol)
            XCTAssertEqual(iface.value(atTime: 0.25), 1.0150805663974158, accuracy: tol)
            XCTAssertEqual(iface.value(atTime: 0.375), 1.0, accuracy: tol)
            XCTAssertEqual(iface.value(atTime: 0.5), 1.0, accuracy: tol)
            XCTAssertEqual(iface.value(atTime: -0.25), 0.0, accuracy: tol)
            XCTAssertEqual(iface.value(atTime: 1.0), 1.0, accuracy: tol)

            let zeroDur = SpringTimingFunction(dampingRatio: 0.75, duration: 0.0, sampleCount: 32)
            XCTAssertEqual(zeroDur.duration, 0.0)
            XCTAssertEqual(zeroDur.value(atTime: 0.1), 1.0)
            XCTAssertEqual(zeroDur.value(atTime: -0.1), 0.0)
            XCTAssertEqual(zeroDur.value(atTime: 0.0), 1.0) // 0/0 -> NaN -> 1.0

            let negDur = SpringTimingFunction(dampingRatio: 0.75, duration: -0.5, sampleCount: 256)
            XCTAssertEqual(negDur.value(atTime: -0.125), iface.value(at: 0.25), accuracy: tol)
            XCTAssertEqual(negDur.value(atTime: 0.125), 0.0, accuracy: tol)
        }

        func testSpringTimingFunctionEdgeCasesSampleCountAndFallbacks() {
            // sampleCount < 2 clamps to 2 -> [0.0, 1.0] linear ramp
            for badCount in [-5, 0, 1] {
                let tf = SpringTimingFunction(dampingRatio: 0.5, duration: 1.0, sampleCount: badCount)
                XCTAssertEqual(tf.sampleCount, 2)
                XCTAssertEqual(tf.value(at: 0.0), 0.0)
                XCTAssertEqual(tf.value(at: 0.5), 0.5, accuracy: tol)
                XCTAssertEqual(tf.value(at: 1.0), 1.0)

                let tfCfg = SpringTimingFunction(configuration: .init(), duration: 1.0, sampleCount: badCount)
                XCTAssertEqual(tfCfg.sampleCount, 2)
                XCTAssertEqual(tfCfg.value(at: 0.25), 0.25, accuracy: tol)
            }

            // Infinite settlingDuration (dampingRatio == 0 mutated post-init) falls back to duration
            var zeroDampCfg = SpringInterpolation.Configuration(angularFrequency: 10, dampingRatio: 1, threshold: 0.0001, stopWhenHitTarget: false)
            zeroDampCfg.dampingRatio = 0
            XCTAssertEqual(zeroDampCfg.settlingDuration, .infinity)
            let tfZeroDamp = SpringTimingFunction(configuration: zeroDampCfg, duration: 0.5, sampleCount: 64)
            XCTAssertEqual(tfZeroDamp.value(at: 0.0), 0.0, accuracy: tol)
            XCTAssertEqual(tfZeroDamp.value(at: 0.25), 0.6848712082034238, accuracy: tol)
            XCTAssertEqual(tfZeroDamp.value(at: 0.5), 1.8005129163069418, accuracy: tol)
            XCTAssertEqual(tfZeroDamp.value(at: 0.75), 1.8200793804314848, accuracy: tol)
            XCTAssertEqual(tfZeroDamp.value(at: 1.0), 1.0, accuracy: tol)

            // Zero settlingDuration (threshold == 1.0, e.g. forInterfaceAnimation) falls back to duration
            let tfInterfacePreset = SpringTimingFunction(
                configuration: .forInterfaceAnimation,
                duration: 0.5,
                sampleCount: 64,
            )
            XCTAssertEqual(tfInterfacePreset.value(at: 0.0), 0.0, accuracy: tol)
            XCTAssertEqual(tfInterfacePreset.value(at: 0.25), 1.0, accuracy: tol)
            XCTAssertEqual(tfInterfacePreset.value(at: 1.0), 1.0, accuracy: tol)

            // Zero angularFrequency -> frozen spring with last sample forced to 1.0
            var zeroFreqCfg = SpringInterpolation.Configuration()
            zeroFreqCfg.angularFrequency = 0
            let tfZeroFreq = SpringTimingFunction(configuration: zeroFreqCfg, duration: 1.0, sampleCount: 5)
            XCTAssertEqual(tfZeroFreq.value(at: 0.0), 0.0)
            XCTAssertEqual(tfZeroFreq.value(at: 0.5), 0.0)
            XCTAssertEqual(tfZeroFreq.value(at: 0.75), 0.0)
            XCTAssertEqual(tfZeroFreq.value(at: 0.875), 0.5, accuracy: tol)
            XCTAssertEqual(tfZeroFreq.value(at: 1.0), 1.0)

            // Negative fallback duration -> spring clamps dt to 0 -> [0, 0, 0, 0, 1]
            let tfNegFallback = SpringTimingFunction(
                configuration: .forInterfaceAnimation,
                duration: -1.0,
                sampleCount: 5,
            )
            XCTAssertEqual(tfNegFallback.value(at: 0.0), 0.0)
            XCTAssertEqual(tfNegFallback.value(at: 0.75), 0.0)
            XCTAssertEqual(tfNegFallback.value(at: 0.875), 0.5, accuracy: tol)
            XCTAssertEqual(tfNegFallback.value(at: 1.0), 1.0)
        }

        func testSpringTimingFunctionProgressValuesAndKeyframeAnimationsGolden() throws {
            let iface = SpringTimingFunction.interface

            // progressValues edge cases
            XCTAssertEqual(iface.progressValues(count: 0), [])
            XCTAssertEqual(iface.progressValues(count: -3), [])
            XCTAssertEqual(iface.progressValues(count: 1), [NSAnimation.Progress(1.0)])

            let progress5 = iface.progressValues(count: 5)
            let expected5: [Float] = [0.0, 0.94274515, 1.0150806, 1.0, 1.0]
            XCTAssertEqual(progress5.count, 5)
            for (actual, expected) in zip(progress5, expected5) {
                XCTAssertEqual(actual, expected, accuracy: 1e-6)
            }

            let progress10 = iface.progressValues(count: 10)
            let expected10: [Float] = [
                0.0,
                0.45744675,
                0.88748753,
                1.0199809,
                1.023423,
                1.0078533,
                1.0004716,
                1.0,
                1.0,
                1.0,
            ]
            XCTAssertEqual(progress10.count, 10)
            for (actual, expected) in zip(progress10, expected10) {
                XCTAssertEqual(actual, expected, accuracy: 1e-6)
            }

            // keyframeAnimation (count 5, default 60, 0, 1)
            let kf5 = iface.keyframeAnimation(keyPath: "cornerRadius", from: 4, to: 20, keyframeCount: 5)
            XCTAssertEqual(kf5.keyPath, "cornerRadius")
            XCTAssertEqual(kf5.duration, 0.5)
            XCTAssertEqual(kf5.calculationMode, .linear)
            let kf5Vals = try XCTUnwrap(kf5.values as? [CGFloat])
            let kf5Times = try XCTUnwrap(kf5.keyTimes)
            let expectedKf5: [Double] = [4.0, 19.083921987155506, 20.241289062358653, 20.0, 20.0]
            XCTAssertEqual(kf5Vals.count, 5)
            for (i, expected) in expectedKf5.enumerated() {
                XCTAssertEqual(Double(kf5Vals[i]), expected, accuracy: tol)
                XCTAssertEqual(kf5Times[i].doubleValue, Double(i) / 4.0, accuracy: tol)
            }

            let kf60 = iface.keyframeAnimation(keyPath: "cornerRadius", from: 4, to: 20)
            let kf60Vals = try XCTUnwrap(kf60.values as? [CGFloat])
            XCTAssertEqual(kf60Vals.count, 60)
            XCTAssertEqual(Double(kf60Vals[0]), 4.0, accuracy: tol)
            XCTAssertEqual(Double(kf60Vals[15]), 19.19372398843944, accuracy: tol)
            XCTAssertEqual(Double(kf60Vals[30]), 20.221542928104867, accuracy: tol)
            XCTAssertEqual(Double(kf60Vals[59]), 20.0, accuracy: tol)

            let kf0 = iface.keyframeAnimation(keyPath: "opacity", from: 0, to: 1, keyframeCount: 0)
            XCTAssertEqual(kf0.values?.count, 0)
            XCTAssertEqual(kf0.keyTimes?.count, 0)

            let kf1 = iface.keyframeAnimation(keyPath: "opacity", from: 0.2, to: 0.9, keyframeCount: 1)
            let kf1Vals = try XCTUnwrap(kf1.values as? [CGFloat])
            let kf1Times = try XCTUnwrap(kf1.keyTimes)
            XCTAssertEqual(kf1Vals.count, 1)
            XCTAssertEqual(Double(kf1Vals[0]), 0.9, accuracy: tol)
            XCTAssertTrue(kf1Times[0].doubleValue.isNaN)

            // positionAnimation (count 5, 0, 1)
            let pos5 = iface.positionAnimation(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 110, y: 220), keyframeCount: 5)
            XCTAssertEqual(pos5.keyPath, "position")
            XCTAssertEqual(pos5.duration, 0.5)
            XCTAssertEqual(pos5.calculationMode, .linear)
            let pos5Vals = try XCTUnwrap(pos5.values as? [NSValue])
            let expectedPos5: [(Double, Double)] = [
                (10.0, 20.0),
                (104.2745124197219, 208.5490248394438),
                (111.50805663974158, 223.01611327948316),
                (110.0, 220.0),
                (110.0, 220.0),
            ]
            XCTAssertEqual(pos5Vals.count, 5)
            for (i, expPt) in expectedPos5.enumerated() {
                let pt = pos5Vals[i].pointValue
                XCTAssertEqual(Double(pt.x), expPt.0, accuracy: tol)
                XCTAssertEqual(Double(pt.y), expPt.1, accuracy: tol)
            }

            let pos0 = iface.positionAnimation(from: .zero, to: CGPoint(x: 5, y: 5), keyframeCount: 0)
            XCTAssertEqual(pos0.values?.count, 0)
            XCTAssertEqual(pos0.keyTimes?.count, 0)

            let pos1 = iface.positionAnimation(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 7, y: 9), keyframeCount: 1)
            let pos1Vals = try XCTUnwrap(pos1.values as? [NSValue])
            let pos1Times = try XCTUnwrap(pos1.keyTimes)
            XCTAssertEqual(pos1Vals.count, 1)
            XCTAssertEqual(pos1Vals[0].pointValue.x, 7, accuracy: tol)
            XCTAssertEqual(pos1Vals[0].pointValue.y, 9, accuracy: tol)
            XCTAssertTrue(pos1Times[0].doubleValue.isNaN)

            // scaleAnimation
            let scale5 = iface.scaleAnimation(from: 0.5, to: 1.5, keyframeCount: 5)
            XCTAssertEqual(scale5.keyPath, "transform.scale")
            XCTAssertEqual(scale5.duration, 0.5)
            XCTAssertEqual(scale5.calculationMode, .linear)
            let scale5Vals = try XCTUnwrap(scale5.values as? [CGFloat])
            let expectedScale5: [Double] = [0.5, 1.4427451241972191, 1.5150805663974158, 1.5, 1.5]
            for (actual, expected) in zip(scale5Vals, expectedScale5) {
                XCTAssertEqual(Double(actual), expected, accuracy: tol)
            }

            // opacityAnimation
            let op5 = iface.opacityAnimation(from: 0.2, to: 0.9, keyframeCount: 5)
            XCTAssertEqual(op5.keyPath, "opacity")
            XCTAssertEqual(op5.duration, 0.5)
            XCTAssertEqual(op5.calculationMode, .linear)
            let op5Vals = try XCTUnwrap(op5.values as? [CGFloat])
            let expectedOp5: [Double] = [0.2, 0.8599215869380532, 0.9105563964781911, 0.9, 0.9]
            for (actual, expected) in zip(op5Vals, expectedOp5) {
                XCTAssertEqual(Double(actual), expected, accuracy: tol)
            }
        }

        @MainActor
        func testNSViewAnimateToFrameWithAndWithoutLayer() throws {
            let timing = SpringTimingFunction.interface
            let fromFrame = NSRect(x: 10, y: 20, width: 100, height: 50)
            let toFrame = NSRect(x: 40, y: 80, width: 200, height: 120)

            // 1. With wantsLayer = true
            let layeredView = NSView(frame: fromFrame)
            layeredView.wantsLayer = true
            let layer = try XCTUnwrap(layeredView.layer)

            let layeredCompletion = AtomicCompletionFlag()
            layeredView.animate(to: toFrame, timing: timing) {
                layeredCompletion.markCalled()
            }

            XCTAssertEqual(layeredView.frame, toFrame)

            let boundsAnim = try XCTUnwrap(layer.animation(forKey: "springBounds") as? CAKeyframeAnimation)
            XCTAssertEqual(boundsAnim.keyPath, "bounds")
            XCTAssertEqual(boundsAnim.duration, timing.duration)
            XCTAssertEqual(boundsAnim.calculationMode, .linear)
            let boundsValues = try XCTUnwrap(boundsAnim.values as? [NSValue])
            XCTAssertEqual(boundsValues.count, 60)
            XCTAssertEqual(boundsAnim.keyTimes?.count, 60)
            for rectVal in boundsValues {
                XCTAssertEqual(rectVal.rectValue.origin, .zero)
            }
            XCTAssertEqual(Double(boundsValues[0].rectValue.width), 100.0, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[0].rectValue.height), 50.0, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[15].rectValue.width), 194.9607749277465, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[15].rectValue.height), 116.47254244942255, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[30].rectValue.width), 201.38464330065543, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[30].rectValue.height), 120.96925031045879, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[59].rectValue.width), 200.0, accuracy: tol)
            XCTAssertEqual(Double(boundsValues[59].rectValue.height), 120.0, accuracy: tol)

            let posAnim = try XCTUnwrap(layer.animation(forKey: "springPosition") as? CAKeyframeAnimation)
            XCTAssertEqual(posAnim.keyPath, "position")
            XCTAssertEqual(posAnim.duration, timing.duration)
            XCTAssertEqual(posAnim.calculationMode, .linear)
            let posValues = try XCTUnwrap(posAnim.values as? [NSValue])
            XCTAssertEqual(posValues.count, 60)
            XCTAssertEqual(Double(posValues[0].pointValue.x), 60.0, accuracy: tol)
            XCTAssertEqual(Double(posValues[0].pointValue.y), 45.0, accuracy: tol)
            XCTAssertEqual(Double(posValues[15].pointValue.x), 135.96861994219722, accuracy: tol)
            XCTAssertEqual(Double(posValues[15].pointValue.y), 135.21273618135916, accuracy: tol)
            XCTAssertEqual(Double(posValues[30].pointValue.x), 141.10771464052434, accuracy: tol)
            XCTAssertEqual(Double(posValues[30].pointValue.y), 141.31541113562264, accuracy: tol)
            XCTAssertEqual(Double(posValues[59].pointValue.x), 140.0, accuracy: tol)
            XCTAssertEqual(Double(posValues[59].pointValue.y), 140.0, accuracy: tol)

            // 2. Without wantsLayer (layer == nil): does not enable wantsLayer, updates frame, invokes completion via CATransaction
            let plainView = NSView(frame: fromFrame)
            XCTAssertFalse(plainView.wantsLayer)
            XCTAssertNil(plainView.layer)

            let plainCompletion = AtomicCompletionFlag()
            plainView.animate(to: toFrame, timing: SpringTimingFunction(dampingRatio: 0.75, duration: 0.01, sampleCount: 16)) {
                plainCompletion.markCalled()
            }
            XCTAssertFalse(plainView.wantsLayer)
            XCTAssertNil(plainView.layer)
            XCTAssertEqual(plainView.frame, toFrame)

            CATransaction.flush()
            let deadline = Date().addingTimeInterval(2.0)
            while !plainCompletion.isCalled || !layeredCompletion.isCalled, Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            XCTAssertTrue(plainCompletion.isCalled)
            XCTAssertTrue(layeredCompletion.isCalled)
        }

        @MainActor
        func testNSViewAnimateToAlphaWithAndWithoutLayer() throws {
            let timing = SpringTimingFunction.interface

            // 1. With wantsLayer = true: animates from layer.opacity (NOT alphaValue), sets layer.opacity (NOT alphaValue)
            let layeredView = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
            layeredView.wantsLayer = true
            let layer = try XCTUnwrap(layeredView.layer)
            layeredView.alphaValue = 1.0
            layer.opacity = 0.25

            let layeredCompletion = AtomicCompletionFlag()
            layeredView.animate(toAlpha: 0.85, timing: timing) {
                layeredCompletion.markCalled()
            }

            let opAnim = try XCTUnwrap(layer.animation(forKey: "springOpacity") as? CAKeyframeAnimation)
            XCTAssertEqual(opAnim.keyPath, "opacity")
            XCTAssertEqual(opAnim.duration, timing.duration)
            XCTAssertEqual(opAnim.calculationMode, .linear)
            let opValues = try XCTUnwrap(opAnim.values as? [CGFloat])
            XCTAssertEqual(opValues.count, 60)
            XCTAssertEqual(Double(opValues[0]), 0.25, accuracy: 1e-6)
            XCTAssertEqual(Double(opValues[15]), 0.819764649566479, accuracy: 1e-6)
            XCTAssertEqual(Double(opValues[30]), 0.8583078598039325, accuracy: 1e-6)
            XCTAssertEqual(Double(opValues[59]), 0.85, accuracy: 1e-6)
            XCTAssertEqual(layer.opacity, Float(0.85), accuracy: 1e-6)
            XCTAssertEqual(layeredView.alphaValue, 1.0, accuracy: 1e-6)

            // 2. Without wantsLayer (layer == nil): sets alphaValue and calls completion SYNCHRONOUSLY before returning
            let plainView = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
            plainView.alphaValue = 0.3
            XCTAssertNil(plainView.layer)

            let syncCompletion = AtomicCompletionFlag()
            plainView.animate(toAlpha: 0.85, timing: timing) {
                syncCompletion.markCalled()
            }
            XCTAssertTrue(syncCompletion.isCalled, "layer == nil branch must invoke completion synchronously")
            XCTAssertEqual(plainView.alphaValue, 0.85, accuracy: 1e-6)
            XCTAssertFalse(plainView.wantsLayer)
            XCTAssertNil(plainView.layer)

            CATransaction.flush()
            let deadline = Date().addingTimeInterval(2.0)
            while !layeredCompletion.isCalled, Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            XCTAssertTrue(layeredCompletion.isCalled)
        }
    #endif
}
