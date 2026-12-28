import SwiftUI

/// Theme icons shown in the settings panel ("Вид" tab), based on the app
/// icon: a rounded square with a search pill and a grid of colored tiles.
/// Light uses the white base, dark the dark base, and auto splits the base
/// diagonally into light and dark halves.
struct ThemeIcon: View {
    let option: ThemeOption
    var size: CGFloat = ThemeIcon.size

    static let size: CGFloat = 64
    static let cornerRadius: CGFloat = size * 0.22

    var cornerRadius: CGFloat { size * 0.22 }

    var body: some View {
        ZStack {
            base
            content
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.25), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var base: some View {
        switch option {
        case .light: lightBase
        case .dark: darkBase
        case .auto:
            lightBase
            darkBase
                .clipShape(DiagonalBottomRightShape())
        }
    }

    private var lightBase: some View {
        LinearGradient(
            colors: [Color(red: 0.97, green: 0.98, blue: 1.0), Color(red: 0.87, green: 0.89, blue: 0.93)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var darkBase: some View {
        LinearGradient(
            colors: [Color(red: 0.18, green: 0.18, blue: 0.19), Color(red: 0.1, green: 0.1, blue: 0.11)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var content: some View {
        VStack(spacing: size * 0.09) {
            searchPill
            tileGrid
        }
        .padding(size * 0.16)
    }

    private var searchPill: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: size * 0.063, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(option == .dark ? 0.1 : 0.55),
                            Color.white.opacity(option == .dark ? 0.1 : 0.55),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.063, style: .continuous)
                        .strokeBorder(.white.opacity(option == .dark ? 0.32 : 0.95), lineWidth: 1)
                )
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.12, weight: .medium))
                .foregroundStyle(option == .dark ? .white : Color(red: 0.42, green: 0.45, blue: 0.55))
                .padding(.leading, size * 0.07)
        }
        .frame(height: size * 0.17)
    }

    private var tileGrid: some View {
        VStack(spacing: size * 0.07) {
            HStack(spacing: size * 0.07) {
                ForEach(0..<3) { column in
                    folderTile(colors: [
                        dotPalette[(column * 4) % 5],
                        dotPalette[(column * 4 + 1) % 5],
                        dotPalette[(column * 4 + 2) % 5],
                        dotPalette[(column * 4 + 3) % 5],
                    ])
                }
            }
            HStack(spacing: size * 0.07) {
                ForEach(0..<3) { column in
                    RoundedRectangle(cornerRadius: size * 0.055, style: .continuous)
                        .fill(appColors[column])
                        .overlay(
                            RoundedRectangle(cornerRadius: size * 0.055, style: .continuous)
                                .strokeBorder(.white.opacity(0.35), lineWidth: 0.5)
                        )
                }
            }
        }
    }

    private var dotPalette: [Color] {
        [
            Color(red: 0.0, green: 0.64, blue: 0.88),
            Color(red: 0.13, green: 0.76, blue: 0.45),
            Color(red: 0.96, green: 0.22, blue: 0.5),
            Color(red: 1, green: 0.7, blue: 0.1),
            Color(red: 0.56, green: 0.4, blue: 0.96),
        ]
    }

    /// Frosted-glass square with a 2x2 grid of colored dots, mirroring how
    /// folders look in the app (FolderCell).
    private func folderTile(colors: [Color]) -> some View {
        RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
            .fill(Color.white.opacity(option == .dark ? 0.1 : 0.45))
            .overlay(
                VStack(spacing: size * 0.015) {
                    HStack(spacing: size * 0.015) {
                        folderDot(colors[0])
                        folderDot(colors[1])
                    }
                    HStack(spacing: size * 0.015) {
                        folderDot(colors[2])
                        folderDot(colors[3])
                    }
                }
                .padding(size * 0.03)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .strokeBorder(.white.opacity(option == .dark ? 0.32 : 0.9), lineWidth: 1)
            )
    }

    private func folderDot(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: size * 0.012, style: .continuous)
            .fill(color)
            .frame(width: size * 0.05, height: size * 0.05)
    }

    private var appColors: [Color] {
        [
            Color(red: 0.96, green: 0.22, blue: 0.5),
            Color(red: 0.13, green: 0.76, blue: 0.45),
            Color(red: 0.0, green: 0.64, blue: 0.88),
        ]
    }
}

/// Triangle covering the bottom-right half along the top-right to
/// bottom-left diagonal, used for the auto-mode split.
private struct DiagonalBottomRightShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}