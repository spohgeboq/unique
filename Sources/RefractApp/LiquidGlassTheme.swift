import SwiftUI
import AppKit

/// Authentic Apple macOS Liquid Glass window surface:
/// Lets the user's real macOS desktop wallpaper refract calmly through system vibrancy
/// with zero artificial neon orbs or decorative gradients.
public struct AppleWindowBackdrop: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .followsWindowActiveState
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .underWindowBackground
        nsView.blendingMode = .behindWindow
    }
}

/// Clean translucent canvas for sheets and main windows.
public struct LiquidGlassCanvas: View {
    public init() {}

    public var body: some View {
        AppleWindowBackdrop()
            .ignoresSafeArea()
    }
}

/// Groups sibling Liquid Glass controls so macOS 26+ native refraction coalesces organically.
public struct RefractGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: () -> Content

    public init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

/// Pure, neutral Apple Liquid Glass surface (zero neon, zero colored glow).
public struct LiquidGlassSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass: Glass = {
                var base = Glass.regular
                if let tint { base = base.tint(tint) }
                if interactive { base = base.interactive() }
                return base
            }()
            content
                .glassEffect(glass, in: shape)
        } else {
            fallbackSurface(content: content, shape: shape)
        }
        #else
        fallbackSurface(content: content, shape: shape)
        #endif
    }

    private func fallbackSurface(content: Content, shape: RoundedRectangle) -> some View {
        content
            .background {
                shape
                    .fill(.regularMaterial)
                    .overlay {
                        if let tint {
                            shape.fill(tint.opacity(0.08))
                        }
                    }
                    .overlay(
                        shape.strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08),
                            lineWidth: 0.75
                        )
                    )
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.05),
                        radius: 10,
                        x: 0,
                        y: 3
                    )
            }
    }
}

/// Pure, neutral Apple Liquid Glass capsule pill.
public struct LiquidGlassPillModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let tint: Color?
    let interactive: Bool

    public func body(content: Content) -> some View {
        #if compiler(>=6.2)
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
            fallbackPill(content: content)
        }
        #else
        fallbackPill(content: content)
        #endif
    }

    private func fallbackPill(content: Content) -> some View {
        content
            .background {
                Capsule()
                    .fill(.regularMaterial)
                    .overlay {
                        if let tint {
                            Capsule().fill(tint.opacity(0.10))
                        }
                    }
                    .overlay(
                        Capsule().strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08),
                            lineWidth: 0.75
                        )
                    )
            }
    }
}

public extension View {
    func refractGlassCard(
        cornerRadius: CGFloat = 18,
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
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
        #else
        self.buttonStyle(.borderedProminent)
        #endif
    }

    @ViewBuilder
    func refractGlassButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}

/// Tactile press feedback with critically damped Apple spring (damping 1.0, response 0.20).
public struct TactileGlassPillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tint: Color? = nil

    public init(prominent: Bool = false, tint: Color? = nil) {
        self.prominent = prominent
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.20, dampingFraction: 1.0), value: configuration.isPressed)
            .refractGlassPill(tint: prominent ? (tint ?? .accentColor) : tint, interactive: true)
    }
}

/// Minimalist geometric Apple-grade brand mark (two overlapping neutral glass frames — zero neon, zero sparkles).
public struct RefractBrandMark: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 22

    public init(size: CGFloat = 22) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.32 : 0.24),
                    lineWidth: max(1.2, size * 0.065)
                )
                .frame(width: size * 0.62, height: size * 0.62)
                .offset(x: size * 0.13, y: size * 0.11)

            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.85 : 0.78),
                            lineWidth: max(1.2, size * 0.065)
                        )
                )
                .frame(width: size * 0.62, height: size * 0.62)
                .offset(x: -size * 0.11, y: -size * 0.09)
        }
        .frame(width: size, height: size)
    }
}
