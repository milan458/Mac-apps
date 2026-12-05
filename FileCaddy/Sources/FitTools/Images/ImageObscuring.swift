import CoreGraphics
import CoreImage
import Foundation
import FitCore

/// How a hidden part of a picture looks. Shared by Blur Faces and Redact Image.
enum ObscureStyle: String, Sendable {
    /// A solid black box or oval: nothing of what was there survives.
    case black
    /// Large blocks, about seven across the shorter side of each area.
    case pixelate
    /// Blocks, then a heavy blur over them, so it looks soft but carries no detail.
    case blur

    init(option: String) throws {
        guard let style = ObscureStyle(rawValue: option.lowercased()) else {
            throw ToolFailure("“\(option)” isn't a way to hide things.", suggestion: "Use blur, pixelate or black.")
        }
        self = style
    }
}

/// One area to hide, in pixels with the origin at the bottom left (as Core Graphics and Vision count).
struct ObscureRegion {
    var rect: CGRect
    var oval: Bool
}

enum ImageObscuring {
    /// No colour management: pixels go through as they are, so the hidden areas match their surroundings.
    static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])

    /// What replaces `rect`, cropped to it.
    static func patch(_ image: CIImage, rect: CGRect, style: ObscureStyle) -> CIImage {
        let short = max(1, min(rect.width, rect.height))
        switch style {
        case .black:
            return CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: rect)
        case .pixelate:
            return image.clampedToExtent()
                .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: max(6, short / 7),
                                                            kCIInputCenterKey: CIVector(x: rect.minX, y: rect.minY)])
                .cropped(to: rect)
        case .blur:
            return image.clampedToExtent()
                .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: max(4, short / 12),
                                                            kCIInputCenterKey: CIVector(x: rect.midX, y: rect.midY)])
                .applyingGaussianBlur(sigma: Double(max(6, short / 8)))
                .cropped(to: rect)
        }
    }

    /// The picture with each region hidden. Pixels outside the regions are left exactly as they were.
    static func apply(_ style: ObscureStyle, to image: CGImage, regions: [ObscureRegion]) throws -> CGImage {
        guard let ctx = ImageIOSupport.bitmapContext(width: image.width, height: image.height, like: image) else {
            throw ToolFailure("Not enough memory to edit this image.")
        }
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.draw(image, in: full)
        let source = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
        for region in regions {
            let rect = region.rect.integral.intersection(full)
            guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { continue }
            ctx.saveGState()
            if region.oval { ctx.addEllipse(in: rect) } else { ctx.addRect(rect) }
            ctx.clip()
            if style == .black {
                ctx.setFillColor(CGColor(gray: 0, alpha: 1))
                ctx.fill(rect)
            } else {
                guard let space = ctx.colorSpace,
                      let piece = context.createCGImage(patch(source, rect: rect, style: style), from: rect,
                                                        format: .RGBA8, colorSpace: space) else {
                    ctx.restoreGState()
                    throw ToolFailure("Couldn't draw over part of this image.")
                }
                ctx.draw(piece, in: rect)
            }
            ctx.restoreGState()
        }
        guard let result = ctx.makeImage() else { throw ToolFailure("Couldn't finish the edited image.") }
        return result
    }

    /// A video frame with each region hidden, for Core Image pipelines (Blur Faces on videos).
    static func apply(_ style: ObscureStyle, to frame: CIImage, regions: [ObscureRegion]) -> CIImage {
        let extent = frame.extent
        var patched = frame
        var mask: CIImage?
        for region in regions {
            let rect = region.rect.integral.intersection(extent)
            guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { continue }
            patched = patch(frame, rect: rect, style: style).composited(over: patched)
            let shape = region.oval ? ellipse(in: rect) : CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: rect)
            mask = mask.map { shape.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: $0]) } ?? shape
        }
        guard let mask else { return frame }
        let full = mask.composited(over: CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: extent))
        return patched.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: frame, kCIInputMaskImageKey: full])
            .cropped(to: extent)
    }

    /// A white oval filling `rect` on black, with a soft one-pixel edge.
    static func ellipse(in rect: CGRect) -> CIImage {
        let r: CGFloat = 100
        guard let gradient = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: 0, y: 0),
            "inputRadius0": r * 0.97,
            "inputRadius1": r,
            "inputColor0": CIColor(red: 1, green: 1, blue: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0),
        ])?.outputImage else {
            return CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: rect)
        }
        return gradient
            .transformed(by: CGAffineTransform(scaleX: rect.width / (2 * r), y: rect.height / (2 * r))
                .concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY)))
            .cropped(to: rect)
    }
}
