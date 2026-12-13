import SwiftUI

/// The SwiftUI art inside one Interface tile. Every tile carries the same soft
/// blue wallpaper; the colour-scheme tiles show a mini window in the light,
/// dark or split scheme, and the pane-style tiles show the disc their material
/// draws. Nothing here is an image asset.
struct InterfaceTileArt: View {
    enum Kind {
        case auto
        case light
        case dark
        case paper
        case glass
    }

    let kind: Kind

    var body: some View {
        ZStack {
            wallpaper
            switch kind {
            case .auto:
                miniWindow()
                    .clipShape(DiagonalSplit(leading: true))
                miniWindow(dark: true)
                    .clipShape(DiagonalSplit(leading: false))
            case .light:
                miniWindow()
            case .dark:
                miniWindow(dark: true)
            case .paper:
                disc(glass: false)
            case .glass:
                disc(glass: true)
            }
        }
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(nsColor: DesignTokens.SettingsInterface.wallpaperTop),
                    Color(nsColor: DesignTokens.SettingsInterface.wallpaperBottom),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Color.black.opacity(DesignTokens.SettingsInterface.wallpaperShade)
            DiagonalRay()
                .fill(Color(nsColor: DesignTokens.SettingsInterface.wallpaperRay))
            DiagonalRay()
                .fill(Color(nsColor: DesignTokens.SettingsInterface.wallpaperRay))
                .scaleEffect(x: 0.4, anchor: .trailing)
        }
        .clipped()
    }

    private func miniWindow(dark: Bool = false) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: DesignTokens.SettingsInterface.miniWindowRadius,
            style: .continuous
        )
        return VStack(spacing: 0) {
            HStack(spacing: DesignTokens.SettingsInterface.miniDotGap) {
                dot(DesignTokens.Color.settingsTileRed)
                dot(DesignTokens.Color.settingsTileOrange)
                dot(DesignTokens.Color.settingsTileGreen)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DesignTokens.SettingsInterface.miniInset)
            .frame(
                maxWidth: .infinity,
                minHeight: DesignTokens.SettingsInterface.miniTitleStrip,
                maxHeight: DesignTokens.SettingsInterface.miniTitleStrip
            )
            .background(
                Color(
                    nsColor: dark
                        ? DesignTokens.SettingsInterface.miniDarkStrip
                        : DesignTokens.SettingsInterface.miniLightStrip
                )
            )
            HStack(alignment: .top, spacing: DesignTokens.SettingsInterface.miniBlockGap) {
                block(dark: dark)
                block(dark: dark)
            }
            .padding(DesignTokens.SettingsInterface.miniInset)
            Spacer(minLength: 0)
        }
        .frame(
            width: DesignTokens.SettingsInterface.miniWindowWidth,
            height: DesignTokens.SettingsInterface.miniWindowHeight
        )
        .background(
            Color(
                nsColor: dark
                    ? DesignTokens.SettingsInterface.miniDark
                    : DesignTokens.SettingsInterface.miniLight
            )
        )
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                Color(nsColor: DesignTokens.SettingsInterface.miniEdge),
                lineWidth: DesignTokens.Line.paneEdge
            )
        }
    }

    private func dot(_ color: NSColor) -> some View {
        Circle()
            .fill(Color(nsColor: color))
            .frame(
                width: DesignTokens.SettingsInterface.miniDot,
                height: DesignTokens.SettingsInterface.miniDot
            )
    }

    private func block(dark: Bool) -> some View {
        RoundedRectangle(
            cornerRadius: DesignTokens.SettingsInterface.miniBlockRadius,
            style: .continuous
        )
        .fill(
            Color(
                nsColor: dark
                    ? DesignTokens.SettingsInterface.miniBlockDark
                    : DesignTokens.SettingsInterface.miniBlockLight
            )
        )
        .frame(maxWidth: .infinity)
        .frame(height: DesignTokens.SettingsInterface.miniBlockHeight)
    }

    private func disc(glass: Bool) -> some View {
        Circle()
            .fill(
                Color(
                    nsColor: glass
                        ? DesignTokens.SettingsInterface.glassDisc
                        : DesignTokens.SettingsInterface.paperDisc
                )
            )
            .frame(
                width: DesignTokens.SettingsInterface.discSize,
                height: DesignTokens.SettingsInterface.discSize
            )
            .overlay {
                if glass {
                    Circle().strokeBorder(
                        Color(nsColor: DesignTokens.SettingsInterface.glassEdge),
                        lineWidth: DesignTokens.SettingsInterface.glassEdgeWidth
                    )
                }
            }
    }
}

/// One diagonal band across a tile, the wallpaper's light ray.
private struct DiagonalRay: Shape {
    func path(in rect: CGRect) -> Path {
        let offset = rect.width * 0.32
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - offset, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + offset * 0.5, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX + offset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - offset * 0.5, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// One diagonal half of the mini window, so the Auto tile splits the light and
/// dark schemes corner to corner.
private struct DiagonalSplit: Shape {
    let leading: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if leading {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        } else {
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }
}
