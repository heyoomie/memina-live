import SwiftUI

/// A fixed, scale-aware ink grain shared by Home's quantitative marks.
/// The bundled tile has 1x/2x/3x variants, periodic edges and a neutral mean.
/// No per-frame random generation: scrolling, selection and Reduce Motion
/// preserve the exact grain. Text, tracks and reference markers stay clean.
enum MeminaHomeChartGrain {
    private static let texture = Image("HomeChartGrain").renderingMode(.original)

    static func fill(_ path: Path, color: Color, in context: inout GraphicsContext) {
        // Composite the material before the caller's selection opacity so a
        // dimmed segment keeps the same texture and hue as its selected state.
        context.drawLayer { material in
            material.fill(path, with: .color(color))
            material.blendMode = .softLight
            material.fill(path, with: .tiledImage(texture))
        }
    }
}
