import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import FitCore
import ImageIO
import Vision

/// Passport Photo: makes a passport or visa photo at a country's size from an ordinary portrait.
/// Vision face landmarks find the eyes and chin (and level a tilted head); Remove Background's
/// engine (Vision subject lifting) finds the top of the head and replaces the background with
/// plain white or light grey; `PassportPhoto` in FitCore scales and places the head to the
/// country's rules. Saves the photo as a JPG at print resolution, and a print sheet of copies
/// (4 × 6 in JPG for photo labs, or an A4 PDF to print at home).
public struct PassportPhotoTool: FileTool {
    public struct Options: ToolOptions {
        /// A `PassportPhoto.specs` id: "us", "uk", "eu", "india", "india-visa", "canada".
        public var country: String = "us"
        /// "rules" (what the country asks for), "white", "lightgrey" or "keep" (the photo's own).
        public var background: String = "rules"
        /// "none", "4x6" (JPG for photo labs) or "a4" (PDF to print at home).
        public var sheet: String = "4x6"
        public var dpi: Int = 300
        /// Thin grey lines between the photos on the sheet, to cut along.
        public var cutLines: Bool = true

        public init() {}

        public static var presets: [ToolPreset<PassportPhotoTool.Options>] {
            PassportPhoto.specs.map { spec in
                var o = Options()
                o.country = spec.id
                return ToolPreset(spec.name, detail: spec.sizeText, o)
            }
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "passport-photo",
        name: "Passport Photo",
        summary: "Make a passport or visa photo at the right size for the US, UK, EU, India or Canada, with a print sheet.",
        categories: [.images],
        accepts: [.image],
        keywords: ["passport photo", "passport", "visa photo", "id photo", "2x2", "35x45", "biometric", "photo booth",
                   "schengen", "oci", "print sheet", "4x6"],
        pickerRank: 60,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard let spec = PassportPhoto.spec(o.country) else {
            throw ToolFailure("“\(o.country)” isn't a country FileCaddy has rules for.",
                              suggestion: "Use " + PassportPhoto.specs.map(\.id).joined(separator: ", ") + ".")
        }
        let backgroundChoice = o.background.lowercased()
        guard ["rules", "white", "lightgrey", "keep"].contains(backgroundChoice) else {
            throw ToolFailure("“\(o.background)” isn't a background.", suggestion: "Use rules, white, lightgrey or keep.")
        }
        let sheetChoice = o.sheet.lowercased()
        guard ["none", "4x6", "a4"].contains(sheetChoice) else {
            throw ToolFailure("“\(o.sheet)” isn't a print sheet.", suggestion: "Use none, 4x6 or a4.")
        }
        guard (300...600).contains(o.dpi) else { throw ToolFailure("The resolution must be between 300 and 600 DPI.") }
        let dpi = Double(o.dpi)

        var image = try ImageIOSupport.load(input, maxPixelSize: 4_000).image
        job.progress(0.1)

        // Find exactly one face, and level it if the head is tilted.
        var face = try Self.face(in: image, name: input.lastPathComponent)
        var notes: [String] = []
        let tilt = face.tilt
        if abs(tilt) > 2 * .pi / 180, abs(tilt) < 25 * .pi / 180, let level = Self.rotated(image, by: -tilt) {
            image = level
            face = try Self.face(in: image, name: input.lastPathComponent)
            notes.append("Straightened a head tilt of \(Int((abs(tilt) * 180 / .pi).rounded()))°.")
        }
        job.progress(0.3)

        // Lift the person off the background: the mask gives the top of the head and a plain background.
        let mask = try? Self.subjectMask(for: image)
        var geometry = face.geometry
        if let mask { geometry.crownY = Self.topOfHead(mask, faceMinX: face.box.minX, faceMaxX: face.box.maxX, eyeY: geometry.eyeY) }
        guard geometry.headHeight >= 120 else {
            throw ToolFailure("The face in “\(input.lastPathComponent)” is too small to make a sharp passport photo.",
                              suggestion: "Use a photo taken closer, with the head and shoulders filling more of the picture.")
        }
        job.progress(0.6)

        let color: CGColor
        let colorName: String
        switch backgroundChoice == "rules" ? spec.background : backgroundChoice {
        case "lightgrey": color = ImageToolSupport.srgb(0.92, 0.92, 0.92); colorName = "light grey"
        default: color = ImageToolSupport.srgb(1, 1, 1); colorName = "white"
        }
        var subject = image
        if backgroundChoice != "keep" {
            if let mask, let lifted = Self.composite(image, mask: mask, onto: color) {
                subject = lifted
            } else {
                notes.append("Couldn't separate the person from the background, so it was kept. Retake the photo against a plain wall if it isn't plain.")
            }
        }

        let place = PassportPhoto.place(geometry, imageWidth: image.width, imageHeight: image.height, spec: spec, dpi: dpi)
        if place.scale > 3 {
            throw ToolFailure("The face in “\(input.lastPathComponent)” is too small to make a sharp \(spec.sizeText) photo.",
                              suggestion: "Use a photo taken closer, or a higher-resolution one.")
        }
        guard let photo = Self.render(subject, placement: place, background: color) else {
            throw ToolFailure("Not enough memory to make the photo.")
        }
        job.progress(0.75)

        let base = "-passport-\(spec.id)"
        let photoURL = job.output(for: input, suffix: base, ext: "jpg")
        try Self.writeJPEG(photo, to: photoURL, dpi: dpi)
        var files = [ProducedFile(url: photoURL)]

        switch sheetChoice {
        case "4x6":
            let url = job.output(for: input, suffix: base + "-4x6", ext: "jpg")
            let count = try Self.labSheet(photo, spec: spec, dpi: dpi, cutLines: o.cutLines, to: url)
            files.append(ProducedFile(url: url))
            notes.append("4 × 6 in print sheet with \(count) photos: order it as a 4 × 6 (10 × 15 cm) print, not resized.")
        case "a4":
            let url = job.output(for: input, suffix: base + "-a4", ext: "pdf")
            let count = try Self.homeSheet(photo, spec: spec, cutLines: o.cutLines, to: url)
            files.append(ProducedFile(url: url))
            notes.append("A4 sheet with \(count) photos: print at 100% (actual size) on photo paper.")
        default: break
        }

        notes.insert("\(spec.name) photo, \(spec.sizeText), head \(String(format: "%.1f", place.headMM)) mm, \(colorName) background.", at: 0)
        if !place.uncoveredEdges.isEmpty {
            notes.append("The original is cut off close to the head, so the \(place.uncoveredEdges.joined(separator: " and ")) of the photo is plain background. Use a photo with more space around the head and shoulders.")
        }
        if place.scale > 1.4 {
            notes.append("The face is small in the original, so the photo is enlarged and may look soft. A closer photo will print sharper.")
        }
        notes.append("Check the rest yourself: a neutral expression, eyes open, no glasses (most countries), even light without shadows.")
        job.progress(1)
        return ToolProduct(files: files, notes: notes, detail: "\(spec.name) · \(place.width)×\(place.height) px at \(o.dpi) DPI")
    }

    // MARK: Face

    struct FoundFace {
        var geometry: PassportPhoto.Face
        /// Face box in pixels from the top left.
        var box: CGRect
        /// Angle of the line between the eyes, in radians (positive: the right-hand eye is higher).
        var tilt: Double
    }

    static func face(in image: CGImage, name: String) throws -> FoundFace {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ToolFailure("Face detection isn't available on this Mac right now.", suggestion: "(\(error.localizedDescription))")
        }
        let faces = (request.results ?? []).filter { $0.boundingBox.height * CGFloat(image.height) >= 40 }
        guard !faces.isEmpty else {
            throw ToolFailure("No face was found in “\(name)”.",
                              suggestion: "Use a photo of one person looking straight at the camera, with the whole face visible and well lit.")
        }
        guard faces.count == 1, let obs = faces.first else {
            throw ToolFailure("Found \(faces.count) faces in “\(name)”; a passport photo shows one person.",
                              suggestion: "Crop the photo to just the one person first (Crop Images), then try again.")
        }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let size = CGSize(width: w, height: h)
        let bb = obs.boundingBox
        let box = CGRect(x: bb.minX * w, y: (1 - bb.maxY) * h, width: bb.width * w, height: bb.height * h)
        func center(_ region: VNFaceLandmarkRegion2D?) -> CGPoint? {
            guard let pts = region?.pointsInImage(imageSize: size), !pts.isEmpty else { return nil }
            return CGPoint(x: pts.map(\.x).reduce(0, +) / CGFloat(pts.count), y: pts.map(\.y).reduce(0, +) / CGFloat(pts.count))
        }
        let landmarks = obs.landmarks
        let eyes = [center(landmarks?.leftPupil) ?? center(landmarks?.leftEye), center(landmarks?.rightPupil) ?? center(landmarks?.rightEye)]
            .compactMap { $0 }.sorted { $0.x < $1.x }
        // Vision's points have their origin at the bottom left.
        let eyeY: Double, centerX: Double, tilt: Double
        if eyes.count == 2 {
            eyeY = Double(h - (eyes[0].y + eyes[1].y) / 2)
            centerX = Double((eyes[0].x + eyes[1].x) / 2)
            tilt = Double(atan2(eyes[1].y - eyes[0].y, eyes[1].x - eyes[0].x))
        } else {
            eyeY = Double(box.minY + box.height * 0.42)
            centerX = Double(box.midX)
            tilt = 0
        }
        var chinY = Double(box.maxY)
        if let contour = landmarks?.faceContour?.pointsInImage(imageSize: size), let lowest = contour.map(\.y).min() {
            chinY = Double(h - lowest)
        }
        guard chinY > eyeY + 10 else {
            throw ToolFailure("Couldn't find the chin and eyes in “\(name)”.", suggestion: "Use a photo looking straight at the camera.")
        }
        return FoundFace(geometry: PassportPhoto.Face(eyeY: eyeY, chinY: chinY, crownY: nil, centerX: centerX), box: box, tilt: tilt)
    }

    /// The image turned by `angle` radians (counter-clockwise when positive) about its centre, same size.
    static func rotated(_ image: CGImage, by angle: Double) -> CGImage? {
        guard let ctx = ImageIOSupport.bitmapContext(width: image.width, height: image.height, like: image) else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.translateBy(x: w / 2, y: h / 2)
        ctx.rotate(by: CGFloat(angle))
        ctx.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: Background

    /// The person's mask at the image's size (1 = person), from Vision's subject lifting.
    static func subjectMask(for image: CGImage) throws -> CVPixelBuffer? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        guard let obs = request.results?.first, !obs.allInstances.isEmpty else { return nil }
        return try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
    }

    /// The highest row of the mask above the eyes, between the face's sides: the top of the hair.
    static func topOfHead(_ mask: CVPixelBuffer, faceMinX: CGFloat, faceMaxX: CGFloat, eyeY: Double) -> Double? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        let x0 = max(0, Int(faceMinX)), x1 = min(width - 1, Int(faceMaxX))
        guard x1 > x0 else { return nil }
        let step = max(1, (x1 - x0) / 60)
        let samples = (x1 - x0) / step + 1
        for y in 0..<min(height, Int(eyeY)) {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
            var hits = 0
            var x = x0
            while x <= x1 {
                if row[x] > 0.5 { hits += 1 }
                x += step
            }
            if hits * 100 >= samples * 4 { return Double(y) }
        }
        return nil
    }

    /// The person over a plain colour, with the mask's soft edges kept.
    static func composite(_ image: CGImage, mask: CVPixelBuffer, onto color: CGColor) -> CGImage? {
        let source = CIImage(cgImage: image)
        let extent = source.extent
        var maskImage = CIImage(cvPixelBuffer: mask)
        if maskImage.extent.size != extent.size {
            maskImage = maskImage.transformed(by: CGAffineTransform(scaleX: extent.width / maskImage.extent.width,
                                                                    y: extent.height / maskImage.extent.height))
        }
        let background = CIImage(color: CIColor(cgColor: color)).cropped(to: extent)
        let blended = source.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: background,
            kCIInputMaskImageKey: maskImage,
        ])
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        return CIContext(options: [.cacheIntermediates: false]).createCGImage(blended, from: extent, format: .RGBA8, colorSpace: space)
    }

    // MARK: Output

    /// The passport photo itself: the source scaled and placed, on the plain background.
    static func render(_ image: CGImage, placement p: PassportPhoto.Placement, background: CGColor) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: p.width, height: p.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: p.width, height: p.height))
        ctx.interpolationQuality = .high
        let w = Double(image.width) * p.scale, h = Double(image.height) * p.scale
        ctx.draw(image, in: CGRect(x: p.offsetX, y: Double(p.height) - p.offsetY - h, width: w, height: h))
        return ctx.makeImage()
    }

    static func writeJPEG(_ image: CGImage, to url: URL, dpi: Double) throws {
        // Only the print resolution: no camera details or location in an ID photo.
        try ImageIOSupport.write(image, to: url, format: .jpeg, quality: 0.95,
                                 metadata: [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi, kCGImagePropertyOrientation: 1])
    }

    /// A 4 × 6 in sheet of copies, edge to edge, for a photo lab. Returns how many fit.
    static func labSheet(_ photo: CGImage, spec: PassportPhoto.Spec, dpi: Double, cutLines: Bool, to url: URL) throws -> Int {
        let sheet = PassportPhoto.sheet(photoWidthMM: spec.widthMM, photoHeightMM: spec.heightMM, sheetWidthMM: 101.6, sheetHeightMM: 152.4,
                                        gapMM: 0, marginMM: 0)
        let perMM = dpi / 25.4
        let pw = Int((sheet.widthMM * perMM).rounded()), ph = Int((sheet.heightMM * perMM).rounded())
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard !sheet.photos.isEmpty,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ToolFailure("Couldn't make the print sheet.")
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.interpolationQuality = .high
        let rects = sheet.photos.map { p in
            CGRect(x: p.x * perMM, y: Double(ph) - (p.y + sheet.photoHeightMM) * perMM,
                   width: sheet.photoWidthMM * perMM, height: sheet.photoHeightMM * perMM)
        }
        for r in rects { ctx.draw(photo, in: r) }
        if cutLines {
            ctx.setStrokeColor(CGColor(red: 0.7, green: 0.7, blue: 0.7, alpha: 1))
            ctx.setLineWidth(1)
            for r in rects { ctx.stroke(r.insetBy(dx: 0.5, dy: 0.5)) }
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't make the print sheet.") }
        try writeJPEG(image, to: url, dpi: dpi)
        return rects.count
    }

    /// An A4 PDF of copies at their exact printed size, to print at home. Returns how many fit.
    static func homeSheet(_ photo: CGImage, spec: PassportPhoto.Spec, cutLines: Bool, to url: URL) throws -> Int {
        let sheet = PassportPhoto.sheet(photoWidthMM: spec.widthMM, photoHeightMM: spec.heightMM, sheetWidthMM: 210, sheetHeightMM: 297,
                                        gapMM: 2, marginMM: 8)
        let pt = 72 / 25.4
        var box = CGRect(x: 0, y: 0, width: sheet.widthMM * pt, height: sheet.heightMM * pt)
        guard !sheet.photos.isEmpty, let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextCreator: "FileCaddy"] as CFDictionary) else {
            throw ToolFailure("Couldn't make the print sheet.")
        }
        ctx.beginPDFPage(nil)
        ctx.interpolationQuality = .high
        for p in sheet.photos {
            let r = CGRect(x: p.x * pt, y: box.height - (p.y + sheet.photoHeightMM) * pt, width: sheet.photoWidthMM * pt, height: sheet.photoHeightMM * pt)
            ctx.draw(photo, in: r)
            if cutLines {
                ctx.setStrokeColor(CGColor(red: 0.7, green: 0.7, blue: 0.7, alpha: 1))
                ctx.setLineWidth(0.3)
                ctx.stroke(r)
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
        try PDFSupport.verify(url, expectedPages: 1)
        return sheet.photos.count
    }
}
