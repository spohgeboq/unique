import SwiftUI

/// Subtle optical backdrop engineered specifically for Apple Liquid Glass refraction.
/// In macOS 26+ (Tahoe/27), real `.glassEffect()` refracts and catches specular light from
/// these calm ambient caustic fields in both Light and Dark mode.
public struct LiquidGlassCanvas: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.045, green: 0.055, blue: 0.095),
                        Color(red: 0.060, green: 0.072, blue: 0.125),
                        Color(red: 0.038, green: 0.045, blue: 0.078)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.18, green: 0.56, blue: 0.98).opacity(0.22),
                        .clear
                    ],
                    center: UnitPoint(x: 0.18, y: 0.16),
                    startRadius: 20,
                    endRadius: 460
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.52, green: 0.36, blue: 0.96).opacity(0.18),
                        .clear
                    ],
                    center: UnitPoint(x: 0.84, y: 0.82),
                    startRadius: 20,
                    endRadius: 480
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.22, green: 0.84, blue: 0.82).opacity(0.10),
                        .clear
                    ],
                    center: UnitPoint(x: 0.72, y: 0.14),
                    startRadius: 10,
                    endRadius: 340
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.945, green: 0.960, blue: 0.985),
                        Color(red: 0.965, green: 0.972, blue: 0.992),
                        Color(red: 0.930, green: 0.948, blue: 0.980)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.32, green: 0.68, blue: 1.0).opacity(0.18),
                        .clear
                    ],
                    center: UnitPoint(x: 0.16, y: 0.14),
                    startRadius: 10,
                    endRadius: 440
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.62, green: 0.48, blue: 1.0).opacity(0.14),
                        .clear
                    ],
                    center: UnitPoint(x: 0.86, y: 0.84),
                    startRadius: 10,
                    endRadius: 460
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.28, green: 0.86, blue: 0.82).opacity(0.11),
                        .clear
                    ],
                    center: UnitPoint(x: 0.78, y: 0.18),
                    startRadius: 10,
                    endRadius: 320
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// Container that activates native `GlassEffectContainer` on macOS 26+ so sibling Liquid Glass
/// controls morph and refract together, falling back seamlessly on macOS 14-15.
public struct RefractGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: () -> Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

public struct LiquidGlassSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            let glass: Glass = {
                var base = Glass.regular
                if let tint { base = base.tint(tint) }
                if interactive { base = base.interactive() }
                return base
            }()
            content
                .glassEffect(glass, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.26 : 0.72),
                                Color.white.opacity(colorScheme == .dark ? 0.04 : 0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                )
        } else {
            content
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(0.12))
                            }
                        }
                        .overlay(
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.30 : 0.80),
                                        Color.white.opacity(colorScheme == .dark ? 0.06 : 0.20)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.08),
                            radius: 18,
                            x: 0,
                            y: 8
                        )
                }
        }
    }
}

public struct LiquidGlassPillModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let tint: Color?
    let interactive: Bool

    public func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let glass: Glass = {
                var base = Glass.regular
                if let tint { base = base.tint(tint) }
                if interactive { base = base.interactive() }
                return base
            }()
            content
                .glassEffect(glass, in: .capsule)
        } else {
            content
                .background {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                Capsule().fill(tint.opacity(0.14))
                            }
                        }
                        .overlay(
                            Capsule().strokeBorder(
                                Color.white.opacity(colorScheme == .dark ? 0.22 : 0.75),
                                lineWidth: 0.8
                            )
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.07),
                            radius: 10,
                            x: 0,
                            y: 4
                        )
                }
        }
    }
}

public extension View {
    func refractGlassCard(
        cornerRadius: CGFloat = 22,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    func refractGlassPill(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(LiquidGlassPillModifier(tint: tint, interactive: interactive))
    }

    @ViewBuilder
    func refractProminentGlassButton() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func refractGlassButton() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}

/// Custom tactile pressable button style for floating Liquid Glass pills
public struct TactileGlassPillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tint: Color = .accentColor

    public init(prominent: Bool = false, tint: Color = .accentColor) {
        self.prominent = prominent
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
            .refractGlassPill(tint: prominent ? tint : nil, interactive: true)
    }
}

/// Brand mark matching our Refract Liquid Glass prism icon
public struct RefractBrandMark: View {
    var size: CGFloat = 24

    public init(size: CGFloat = 24) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.62, green: 0.48, blue: 1.0).opacity(0.65),
                            Color(red: 0.24, green: 0.68, blue: 1.0).opacity(0.45)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size * 0.64, height: size * 0.64)
                .rotationEffect(.degrees(14))
                .offset(x: size * 0.12, y: size * 0.08)

            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.82),
                            Color(red: 0.48, green: 0.80, blue: 1.0).opacity(0.55)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
                )
                .frame(width: size * 0.68, height: size * 0.68)
                .rotationEffect(.degrees(-10))
                .offset(x: -size * 0.08, y: -size * 0.06)

            Image(systemName: "sparkle")
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: Color.cyan.opacity(0.7), radius: 3)
                .offset(x: -size * 0.08, y: -size * 0.06)
        }
        .frame(width: size, height: size)
    }
}
