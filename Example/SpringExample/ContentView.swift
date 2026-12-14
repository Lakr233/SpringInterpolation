import Combine
import SpringInterpolation
import SwiftUI

let ball: Double = 16

struct ContentView: View {
    @State var spring = SpringInterpolation2D()
    @State var last = Date()
    let timer = Timer.publish(every: 0.01, on: .main, in: .common).autoconnect()

    @AppStorage("dampingRatio") var damping = SpringInterpolation.Configuration.defaultDampingRatio
    @AppStorage("angularFrequency") var freq = SpringInterpolation.Configuration.defaultAngularFrequency
    @AppStorage("stopWhenHitTarget") var stop = false

    var body: some View {
        VStack(spacing: 0) {
            Text("Spring Interpolation Engine 2D")
                .font(.system(.headline, design: .rounded, weight: .semibold)).padding()
            Divider()
            panel.padding()
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Slider(value: $damping, in: 0.00001 ... 1, step: 0.1) { Text("Damping Ratio \(damping, specifier: "%.2f")").frame(width: 200, alignment: .leading) }
                Slider(value: $freq, in: 0.00001 ... 10, step: 0.25) { Text("Angular Frequency \(freq, specifier: "%.2f")").frame(width: 200, alignment: .leading) }
                Toggle("Stop When Hit Target", isOn: $stop)
            }
            .padding()
            Divider()
            HStack {
                diag("x", spring.x)
                Spacer().padding(.horizontal)
                diag("y", spring.y)
            }
            .padding()
        }
        .font(.system(.footnote, design: .monospaced))
        .ignoresSafeArea()
        .onChange(of: [damping, freq, stop ? 1.0 : 0.0], initial: true) {
            spring.setConfig(.init(angularFrequency: freq, dampingRatio: damping, threshold: 0.00001, stopWhenHitTarget: stop))
        }
        .onReceive(timer) { now in
            spring.update(withDeltaTime: now.timeIntervalSince(last))
            last = now
        }
    }

    var panel: some View {
        let pos = CGPoint(x: spring.x.value, y: spring.y.value), dst = CGPoint(x: spring.x.context.targetPos, y: spring.y.context.targetPos)
        let a = spring.deformationMagnitude, v = spring.velocity
        return GeometryReader { r in
            ZStack(alignment: .topLeading) {
                Color.clear.onChange(of: r.size, initial: true) { _, s in
                    let c = SpringInterpolation2D.Vec2D(x: s.width / 2 - ball / 2, y: s.height / 2 - ball / 2)
                    spring.setCurrent(c)
                    spring.setTarget(c)
                }
                Path { $0.addLines([pos, dst]) }.stroke(.green.opacity(0.25), lineWidth: max(1, a * 18))
                Circle().frame(width: ball, height: ball).foregroundStyle(.red.opacity(0.5)).offset(x: dst.x, y: dst.y)
                Circle().frame(width: ball, height: ball).foregroundStyle(.green.opacity(0.6))
                    .scaleEffect(x: 1 + a * 0.85, y: max(0.55, 1 - a * 0.65))
                    .rotationEffect(hypot(v.x, v.y) > 0.0001 ? .radians(atan2(v.y, v.x)) : .zero)
                    .offset(x: pos.x, y: pos.y)
                    .shadow(color: .green.opacity(0.35), radius: max(2, a * 16), y: a * 8)
                Text("deformation \(a, specifier: "%.3f")")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .padding(8).background(.thinMaterial, in: Capsule())
                    .padding().allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture().onChanged {
                spring.setTarget(.init(x: $0.location.x - ball / 2, y: $0.location.y - ball / 2))
            })
        }
    }

    func diag(_ p: String, _ s: SpringInterpolation) -> some View {
        let c = s.context, f: (Int, Double) -> String = { String(format: "%.\($0)f", $1) }
        let rows = [
            ("pos", f(2, c.currentPos)), ("vel", f(2, c.currentVel)),
            ("acc", f(3, c.currentAcceleration)), ("velDiff", f(3, c.velocityDelta)),
            ("accDiff", f(3, c.accelerationDelta)), ("def", f(3, s.deformation)),
            ("target", f(2, c.targetPos)), ("threshold", f(5, s.config.threshold)),
            ("completed", s.completed ? "YES" : "NO"),
        ]
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.0) { k, v in
                HStack {
                    Text("\(p).\(k)")
                    Spacer()
                    Text(v)
                }
            }
        }
    }
}
