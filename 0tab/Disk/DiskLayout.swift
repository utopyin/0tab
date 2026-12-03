import CoreGraphics
import Foundation

/// The geometry of the disk for a given number of apps.
///
/// The disk never changes size. Once there are more apps than fit side by side they overlap
/// like a fanned deck of cards, and the selected app pushes its neighbours away so it always
/// sits in the clear.
///
/// Angles are measured clockwise from 12 o'clock, so the first app sits at the top and the
/// rest follow the way a clock hand would.
struct DiskLayout: Equatable, Sendable {
    let count: Int

    let outerRadius: CGFloat = 190
    let innerRadius: CGFloat = 68
    let iconSize: CGFloat = 66

    /// How sharply the push fades with distance from the selected app. Higher values keep
    /// it local, bunching the nearest neighbours up while leaving the far side untouched.
    private static let falloff: Double = 3

    init(count: Int) {
        self.count = count
    }

    var iconRadius: CGFloat { (outerRadius + innerRadius) / 2 }

    /// Angle between two neighbouring apps when nothing is pushed, in radians.
    var step: Double { 2 * .pi / Double(max(count, 1)) }

    /// The room the selected app keeps on either side: the angle to its nearest neighbours.
    private var clearAngle: Double { Double(iconSize * 1.12 / iconRadius) }

    /// True once apps no longer fit side by side and start to overlap.
    var isStacked: Bool { step < clearAngle }

    /// Where an app sits when nothing is selected, and where it sits while selected.
    func restAngle(at index: Int) -> Double { Double(index) * step }

    /// Where an app sits given which app is selected.
    ///
    /// The selected app stays at its rest angle. Every other app is pushed away from it by
    /// an amount that is largest for the nearest neighbours and fades to nothing on the
    /// opposite side of the ring, so the order of the apps never changes.
    func angle(at index: Int, selected: Int?) -> Double {
        let rest = restAngle(at: index)
        guard let selected, selected != index, isStacked else { return rest }

        var distance = (rest - restAngle(at: selected)).truncatingRemainder(dividingBy: 2 * .pi)
        if distance > .pi { distance -= 2 * .pi }
        if distance < -.pi { distance += 2 * .pi }

        // Strength chosen so the nearest neighbours land exactly `clearAngle` away.
        let strength = (clearAngle - step) / pow(1 - step / .pi, Self.falloff)
        let push = strength * pow(1 - abs(distance) / .pi, Self.falloff)
        return rest + (distance < 0 ? -push : push)
    }

    /// Stacking order. Apps overlap in one direction all the way round, starting just after
    /// the selected app, which itself lies on top.
    func zIndex(at index: Int, selected: Int?) -> Double {
        guard let selected, count > 0 else { return Double(index) }
        if index == selected { return Double(count) }
        return Double(((index - selected - 1) % count + count) % count)
    }

    /// Half the angular width of the selection wedge, in radians.
    var wedgeHalfAngle: Double {
        let widest = Double(iconSize * 0.8 / iconRadius)
        let narrowest = Double(iconSize * 0.64 / iconRadius)
        return min(max(step / 2, narrowest), widest) - 0.02
    }

    /// The app a point belongs to, given as an offset from the disk centre in a y-up
    /// (screen) coordinate space.
    ///
    /// Every app owns an equal slice of the full circle around its rest angle, however far
    /// out the point is. Because the selected app always sits at its rest angle, the app in
    /// the clear is always the one the cursor points at, and the answer never depends on
    /// what was selected before.
    func nearestIndex(toScreenOffset offset: CGVector) -> Int? {
        guard count > 0 else { return nil }
        var angle = atan2(Double(offset.dx), Double(offset.dy))
        if angle < 0 { angle += 2 * .pi }
        return Int((angle / step).rounded()) % count
    }

    /// Whether a point lands on the icon of the selected app, which sits at its rest angle and
    /// is drawn 10% larger. The offset is from the disk centre in a y-up (screen) space.
    func selectedIconContains(screenOffset offset: CGVector, selected: Int) -> Bool {
        let angle = restAngle(at: selected)
        let center = CGVector(dx: iconRadius * sin(angle), dy: iconRadius * cos(angle))
        return hypot(offset.dx - center.dx, offset.dy - center.dy) <= iconSize * 1.1 / 2
    }
}
