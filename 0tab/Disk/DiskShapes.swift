import SwiftUI

/// A ring: a circle with a concentric hole. The two contours wind in opposite directions,
/// so the hole stays empty under the default fill rule and the shape works as a clip.
struct DonutShape: Shape {
    var holeRadius: CGFloat

    var animatableData: CGFloat {
        get { holeRadius }
        set { holeRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
        path.closeSubpath()
        path.addArc(
            center: center, radius: max(min(holeRadius, outer - 1), 0),
            startAngle: .degrees(360), endAngle: .zero, clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// The highlight behind the selected app: a slice of the ring with rounded corners.
struct WedgeShape: Shape {
    /// Centre of the slice in radians, clockwise from 12 o'clock.
    var angle: Double
    /// Half the angular width, in radians.
    var halfAngle: Double
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var cornerRadius: CGFloat = 13

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, AnimatablePair<CGFloat, CGFloat>>> {
        get { AnimatablePair(angle, AnimatablePair(halfAngle, AnimatablePair(innerRadius, outerRadius))) }
        set {
            angle = newValue.first
            halfAngle = newValue.second.first
            innerRadius = newValue.second.second.first
            outerRadius = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let corner = min(cornerRadius, (outerRadius - innerRadius) / 2 - 1)
        guard corner > 0, outerRadius > innerRadius else { return Path() }

        // Build the slice shrunk by the corner radius on every side, then grow it back with a
        // round-joined stroke. The straight sides stay parallel to the true radial edges.
        let inner = innerRadius + corner
        let outer = outerRadius - corner
        let innerInset = asin(min(Double(corner / inner), 1))
        let outerInset = asin(min(Double(corner / outer), 1))
        let innerHalf = max(halfAngle - innerInset, 0.001)
        let outerHalf = max(halfAngle - outerInset, 0.001)

        func point(_ theta: Double, _ radius: CGFloat) -> CGPoint {
            CGPoint(x: center.x + radius * sin(theta), y: center.y - radius * cos(theta))
        }

        let segments = 28
        var core = Path()
        for i in 0...segments {
            let t = Double(i) / Double(segments)
            let p = point(angle - outerHalf + 2 * outerHalf * t, outer)
            if i == 0 { core.move(to: p) } else { core.addLine(to: p) }
        }
        for i in 0...segments {
            let t = Double(i) / Double(segments)
            core.addLine(to: point(angle + innerHalf - 2 * innerHalf * t, inner))
        }
        core.closeSubpath()

        let rounded = core.strokedPath(StrokeStyle(lineWidth: corner * 2, lineJoin: .round))
        return core.union(rounded)
    }
}
