import SwiftUI

/// The full-screen overlay: nothing but the disk, placed wherever the cursor was.
struct DiskOverlay: View {
    let model: DiskModel

    var body: some View {
        ZStack {
            DiskView(model: model)
                .position(model.center)
            settingsButton
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    /// Grows out of the disk: it scales from its edge facing the ring and slides away from it.
    /// Animated in place rather than with a transition, so the anchor is the button's own
    /// edge and not a point of the full-screen overlay.
    private var settingsButton: some View {
        let isShown = model.showsSettingsButton
        let isBelow = model.settingsButtonIsBelowDisk
        return SettingsButton(isHovered: model.isSettingsButtonHovered)
            .scaleEffect(isShown ? 1 : 0.6, anchor: isBelow ? .top : .bottom)
            .offset(y: isShown ? 0 : (isBelow ? -12 : 12))
            .opacity(isShown ? 1 : 0)
            .position(model.settingsButtonCenter)
            .allowsHitTesting(false)
    }
}

/// Shown under the disk when it has been held open for a while, as a way to find the
/// settings. Display only: the panel's click handling decides what a click on it does.
struct SettingsButton: View {
    static let size = CGSize(width: 116, height: 32)

    let isHovered: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let shape = Capsule(style: .continuous)
        Label("Settings", systemImage: "gearshape")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isDark ? Color.white.opacity(0.9) : Color.black.opacity(0.78))
            .frame(width: Self.size.width, height: Self.size.height)
            .background {
                ZStack {
                    shape
                        .fill(.black)
                        .shadow(color: .black.opacity(isDark ? 0.36 : 0.2), radius: 12, y: 5)
                    VisualEffectBackdrop(material: .hudWindow, blending: .behindWindow)
                        .clipShape(shape)
                    shape.fill(
                        isHovered
                            ? (isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.6))
                            : (isDark ? Color.black.opacity(0.16) : Color.white.opacity(0.28)))
                    shape
                        .stroke(.white.opacity(isDark ? 0.2 : 0.6), lineWidth: 1)
                        .blendMode(.plusLighter)
                }
            }
            .scaleEffect(isHovered ? 1.04 : 1)
            .animation(.spring(duration: 0.2, bounce: 0.3), value: isHovered)
    }
}

struct DiskView: View {
    let model: DiskModel
    /// What the ring blurs: the desktop behind the overlay, or the window it sits in.
    var backdropBlending: NSVisualEffectView.BlendingMode = .behindWindow
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let layout = model.layout
        let diameter = layout.outerRadius * 2
        // The ring starts thin and the hole closes down to size, like an iris.
        let holeRadius = model.isExpanded ? layout.innerRadius : layout.outerRadius * 0.8

        ZStack {
            ring(holeRadius: holeRadius)
                .zIndex(-2)
            wedge(layout: layout)
                .zIndex(-1)
            ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                AppIcon(
                    app: app,
                    size: layout.iconSize,
                    isSelected: index == model.selectedIndex,
                    isStacked: layout.isStacked,
                    isExpanded: model.isExpanded,
                    // The whole ring arrives within the same short moment, however full it is.
                    delay: min(Double(index) * 0.006, 0.06 * Double(index) / Double(max(layout.count, 1)))
                )
                .modifier(
                    RingPosition(
                        angle: layout.angle(at: index, selected: model.selectedIndex),
                        radius: layout.iconRadius)
                )
                .zIndex(layout.zIndex(at: index, selected: model.selectedIndex))
            }
            label(layout: layout)
                .zIndex(Double(layout.count) + 1)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(model.isVisible ? 1 : 0.92)
        .opacity(model.isVisible ? 1 : 0)
    }

    // MARK: - Ring

    private func ring(holeRadius: CGFloat) -> some View {
        let shape = DonutShape(holeRadius: holeRadius)
        return ZStack {
            // Only the shadow of this layer is ever seen: the backdrop above covers the ring
            // itself and shows what is behind the window instead.
            shape
                .fill(.black)
                .shadow(color: .black.opacity(isDark ? 0.42 : 0.26), radius: 26, y: 12)
                .shadow(color: .black.opacity(isDark ? 0.3 : 0.14), radius: 3, y: 1)

            VisualEffectBackdrop(material: .hudWindow, blending: backdropBlending)
                .clipShape(shape)

            shape.fill(isDark ? Color.black.opacity(0.16) : Color.white.opacity(0.28))

            shape
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(isDark ? 0.28 : 0.75), .white.opacity(isDark ? 0.06 : 0.3)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
                .blendMode(.plusLighter)
        }
    }

    // MARK: - Selection

    private func wedge(layout: DiskLayout) -> some View {
        WedgeShape(
            angle: model.wedgeAngle,
            halfAngle: layout.wedgeHalfAngle,
            innerRadius: layout.innerRadius + 6,
            outerRadius: layout.outerRadius - 6
        )
        .fill(isDark ? AnyShapeStyle(Color.white.opacity(0.24)) : AnyShapeStyle(Color.accentColor))
        .opacity(model.isExpanded && model.selectedIndex != nil ? 1 : 0)
    }

    @ViewBuilder
    private func label(layout: DiskLayout) -> some View {
        if let app = model.selectedApp {
            Text(app.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
                .foregroundStyle(isDark ? Color.black.opacity(0.86) : Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isDark ? Color.white.opacity(0.84) : Color.black.opacity(0.62))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                }
                .frame(maxWidth: layout.innerRadius * 2 - 16)
                .opacity(model.isExpanded ? 1 : 0)
                .id(app.id)
                .transition(.opacity)
        }
    }
}

private struct AppIcon: View {
    let app: AppItem
    let size: CGFloat
    let isSelected: Bool
    let isStacked: Bool
    let isExpanded: Bool
    let delay: Double

    var body: some View {
        Image(nsImage: app.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            // Gives overlapping icons an edge to read against.
            .shadow(color: .black.opacity(isStacked ? 0.28 : 0), radius: 3, y: 1)
            .scaleEffect(isSelected ? 1.1 : 1)
            .animation(.spring(duration: 0.24, bounce: 0.35), value: isSelected)
            .scaleEffect(isExpanded ? 1 : 0.6)
            .blur(radius: isExpanded ? 0 : 6)
            .opacity(isExpanded ? 1 : 0)
            // Icons arrive one after another, clockwise from the top.
            .animation(
                isExpanded ? .spring(duration: 0.16, bounce: 0.22).delay(delay) : nil,
                value: isExpanded)
    }
}

/// Places a view on the ring. Animating the angle, not the offset, makes icons travel
/// along the ring instead of cutting across it.
private struct RingPosition: GeometryEffect {
    var angle: Double
    var radius: CGFloat

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(angle, radius) }
        set {
            angle = newValue.first
            radius = newValue.second
        }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: radius * sin(angle), y: -radius * cos(angle)))
    }
}

/// The blurred, vibrant material that lets the desktop show through the ring.
private struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blending: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = blending
        view.state = .active
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}
