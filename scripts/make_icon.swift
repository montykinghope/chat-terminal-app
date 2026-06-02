import Cocoa

let outPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "icon-1024.png"

let size: CGFloat = 1024
let canvas = NSImage(size: NSSize(width: size, height: size))

autoreleasepool {
    canvas.lockFocus()

    // MARK: - Pure black background, rounded square (Apple icon shape)
    let bgRect = CGRect(x: 0, y: 0, width: size, height: size)
    let cornerRadius = size * 0.225
    let bgPath = NSBezierPath(roundedRect: bgRect,
                              xRadius: cornerRadius,
                              yRadius: cornerRadius)
    NSColor.black.setFill()
    bgPath.fill()

    // Subtle radial highlight upper-left to lift it off pure flat black
    NSGraphicsContext.saveGraphicsState()
    bgPath.setClip()
    if let glow = NSGradient(
        colorsAndLocations:
            (NSColor(srgbRed: 0.08, green: 0.07, blue: 0.04, alpha: 1.0), 0.0),
            (NSColor.black, 1.0)
    ) {
        let center = CGPoint(x: size * 0.30, y: size * 0.78)
        glow.draw(fromCenter: center, radius: 0,
                  toCenter: center, radius: size * 0.65,
                  options: [])
    }
    NSGraphicsContext.restoreGraphicsState()

    // MARK: - Thin gold inner stroke (premium frame)
    NSGraphicsContext.saveGraphicsState()
    let inset: CGFloat = size * 0.035
    let frameRect = bgRect.insetBy(dx: inset, dy: inset)
    let framePath = NSBezierPath(roundedRect: frameRect,
                                 xRadius: cornerRadius - inset,
                                 yRadius: cornerRadius - inset)
    framePath.lineWidth = size * 0.0035
    NSColor(srgbRed: 0.83, green: 0.69, blue: 0.22, alpha: 0.30).setStroke()
    framePath.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // MARK: - Gold colors
    let gold = NSColor(srgbRed: 0.83, green: 0.69, blue: 0.22, alpha: 1.0) // #d4af37
    let goldBright = NSColor(srgbRed: 1.0, green: 0.84, blue: 0.20, alpha: 1.0) // #ffd633

    // MARK: - Robot — minimalist outline
    let lineWidth = size * 0.025

    // Head: rounded rectangle (outlined)
    let headW = size * 0.50
    let headH = size * 0.44
    let headX = (size - headW) / 2.0
    let headY = size * 0.30
    let headRect = CGRect(x: headX, y: headY, width: headW, height: headH)
    let headPath = NSBezierPath(roundedRect: headRect,
                                xRadius: headW * 0.16,
                                yRadius: headW * 0.16)
    headPath.lineWidth = lineWidth
    headPath.lineJoinStyle = .round
    gold.setStroke()
    headPath.stroke()

    // Side ears (outlined small circles on left and right of head)
    let earR = size * 0.030
    let earY = headY + headH * 0.40
    let leftEarRect = CGRect(x: headX - earR * 1.4 - lineWidth/2, y: earY - earR,
                              width: earR * 2, height: earR * 2)
    let rightEarRect = CGRect(x: headX + headW + earR * 0.4 - earR + lineWidth/2 - earR, y: earY - earR,
                              width: earR * 2, height: earR * 2)
    let leftEarPath = NSBezierPath(ovalIn: leftEarRect)
    let rightEarPath = NSBezierPath(ovalIn: rightEarRect)
    leftEarPath.lineWidth = lineWidth
    rightEarPath.lineWidth = lineWidth
    leftEarPath.stroke()
    rightEarPath.stroke()

    // Connectors from ear to head
    let leftConnPath = NSBezierPath()
    leftConnPath.move(to: CGPoint(x: leftEarRect.maxX, y: earY))
    leftConnPath.line(to: CGPoint(x: headX, y: earY))
    leftConnPath.lineWidth = lineWidth
    leftConnPath.stroke()
    let rightConnPath = NSBezierPath()
    rightConnPath.move(to: CGPoint(x: rightEarRect.minX, y: earY))
    rightConnPath.line(to: CGPoint(x: headX + headW, y: earY))
    rightConnPath.lineWidth = lineWidth
    rightConnPath.stroke()

    // Antenna stem
    let antennaTopY = headY + headH + size * 0.07
    let antennaPath = NSBezierPath()
    antennaPath.move(to: CGPoint(x: size / 2, y: headY + headH))
    antennaPath.line(to: CGPoint(x: size / 2, y: antennaTopY))
    antennaPath.lineWidth = lineWidth
    antennaPath.lineCapStyle = .round
    antennaPath.stroke()

    // Antenna tip — filled gold dot, with subtle glow
    let dotR = size * 0.030
    let dotRect = CGRect(x: size / 2 - dotR,
                         y: antennaTopY,
                         width: dotR * 2, height: dotR * 2)

    NSGraphicsContext.saveGraphicsState()
    if let dotGlow = NSGradient(
        colorsAndLocations:
            (goldBright.withAlphaComponent(0.55), 0.0),
            (goldBright.withAlphaComponent(0.0), 1.0)
    ) {
        let glowCenter = CGPoint(x: size / 2, y: antennaTopY + dotR)
        dotGlow.draw(fromCenter: glowCenter, radius: 0,
                     toCenter: glowCenter, radius: dotR * 3.5,
                     options: [])
    }
    NSGraphicsContext.restoreGraphicsState()

    goldBright.setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    // Eyes — filled gold circles
    let eyeR = size * 0.045
    let eyeY = headY + headH * 0.55
    let leftEyeCx = headX + headW * 0.30
    let rightEyeCx = headX + headW * 0.70

    func drawEye(cx: CGFloat) {
        // soft glow
        NSGraphicsContext.saveGraphicsState()
        if let eyeGlow = NSGradient(
            colorsAndLocations:
                (goldBright.withAlphaComponent(0.40), 0.0),
                (goldBright.withAlphaComponent(0.0), 1.0)
        ) {
            let center = CGPoint(x: cx, y: eyeY)
            eyeGlow.draw(fromCenter: center, radius: 0,
                         toCenter: center, radius: eyeR * 2.4,
                         options: [])
        }
        NSGraphicsContext.restoreGraphicsState()

        let eyeRect = CGRect(x: cx - eyeR, y: eyeY - eyeR,
                             width: eyeR * 2, height: eyeR * 2)
        gold.setFill()
        NSBezierPath(ovalIn: eyeRect).fill()
    }
    drawEye(cx: leftEyeCx)
    drawEye(cx: rightEyeCx)

    // Mouth — minimalist subtle smile
    let mouthY = headY + headH * 0.27
    let mouthW = headW * 0.30
    let mouthX = (size - mouthW) / 2.0
    let mouthPath = NSBezierPath()
    mouthPath.move(to: CGPoint(x: mouthX, y: mouthY))
    mouthPath.curve(to: CGPoint(x: mouthX + mouthW, y: mouthY),
                    controlPoint1: CGPoint(x: mouthX + mouthW * 0.30, y: mouthY - size * 0.022),
                    controlPoint2: CGPoint(x: mouthX + mouthW * 0.70, y: mouthY - size * 0.022))
    mouthPath.lineWidth = lineWidth * 0.85
    mouthPath.lineCapStyle = .round
    gold.setStroke()
    mouthPath.stroke()

    canvas.unlockFocus()
}

guard let tiff = canvas.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("Failed to encode PNG\n".utf8))
    exit(1)
}

do {
    try png.write(to: URL(fileURLWithPath: outPath))
    print("Wrote: \(outPath)")
} catch {
    FileHandle.standardError.write(Data("Write failed: \(error)\n".utf8))
    exit(1)
}
