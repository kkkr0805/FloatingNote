import AppKit

func paint(_ width: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let g = ctx.cgContext
    let scale = CGFloat(width) / 1024
    g.scaleBy(x: scale, y: scale)
    func col(_ hex: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    let body = NSBezierPath(
        roundedRect: NSRect(x: 99, y: 100, width: 826, height: 826), xRadius: 193, yRadius: 193)
    g.saveGState()
    g.setShadow(
        offset: CGSize(width: 0, height: -12), blur: 25, color: NSColor.black.withAlphaComponent(0.27).cgColor
    )
    col(0xe4e3ff).setFill()
    body.fill()
    g.restoreGState()
    NSGradient(starting: col(0xf6f6ff), ending: col(0xb5b2ff))!.draw(in: body, angle: -90)
    g.saveGState()
    g.setShadow(
        offset: CGSize(width: 0, height: -14), blur: 26, color: col(0x1f1c6c).withAlphaComponent(0.27).cgColor
    )
    let page = NSBezierPath(
        roundedRect: NSRect(x: 185, y: 190, width: 654, height: 642), xRadius: 124, yRadius: 124)
    col(0xfefeff).setFill()
    page.fill()
    g.restoreGState()
    g.saveGState()
    page.addClip()
    NSGradient(starting: col(0x918bff), ending: col(0x524ed3))!.draw(
        in: NSRect(x: 180, y: 639, width: 665, height: 200), angle: -90)
    g.restoreGState()
    let line = NSBezierPath(
        roundedRect: NSRect(x: 409, y: 709, width: 206, height: 50), xRadius: 25, yRadius: 25)
    col(0x38358f).setFill()
    line.fill()
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 354, y: 416))
    check.line(to: NSPoint(x: 467, y: 316))
    check.line(to: NSPoint(x: 678, y: 525))
    check.lineWidth = 80
    check.lineJoinStyle = .round
    check.lineCapStyle = .round
    col(0x5350d6).setStroke()
    check.stroke()
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for w in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(w)x\(w)" + (scale == 2 ? "@2x" : "") + ".png"
        try! paint(w * scale).write(to: URL(fileURLWithPath: ".build/Note.iconset/" + name))
    }
}
