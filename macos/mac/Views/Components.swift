import SwiftUI

/// Capsule filter bar — pill selector styled after the web accent.
struct PillPicker: View {
    let options: [String]
    @Binding var selection: Int
    var accent: Color = .cyan

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = i }
                } label: {
                    Text(options[i])
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(selection == i ? accent : Color.white.opacity(0.14))
                        .foregroundStyle(selection == i ? Color.white : Color.primary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .liquidGlass()
    }
}

extension View {
    func frostedSheet() -> some View {
        presentationBackground(.thickMaterial)
    }

    @ViewBuilder
    func frostedScrollSurface() -> some View {
        scrollContentBackground(.hidden)
            .background(.thickMaterial)
            .scrollDisabled(false)
            .scrollIndicators(.visible)
    }

    /// Neutral Liquid Glass card with a strong frosted-material fallback.
    func themeCard(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background {
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.thickMaterial)
                }
            }
    }

    /// Liquid Glass capsule on macOS 26+; falls back to material below.
    @ViewBuilder
    func liquidGlass() -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
    }
}
