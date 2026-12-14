import AppKit

/// Rounded-square outline starting at top centre, going clockwise.
private func outline(_ r: NSRect, radius: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: r.midX, y: r.maxY))
    path.line(to: NSPoint(x: r.maxX - radius, y: r.maxY))
    path.appendArc(withCenter: NSPoint(x: r.maxX - radius, y: r.maxY - radius), radius: radius,
                   startAngle: 90, endAngle: 0, clockwise: true)
    path.line(to: NSPoint(x: r.maxX, y: r.minY + radius))
    path.appendArc(withCenter: NSPoint(x: r.maxX - radius, y: r.minY + radius), radius: radius,
                   startAngle: 0, endAngle: 270, clockwise: true)
    path.line(to: NSPoint(x: r.minX + radius, y: r.minY))
    path.appendArc(withCenter: NSPoint(x: r.minX + radius, y: r.minY + radius), radius: radius,
                   startAngle: 270, endAngle: 180, clockwise: true)
    path.line(to: NSPoint(x: r.minX, y: r.maxY - radius))
    path.appendArc(withCenter: NSPoint(x: r.minX + radius, y: r.maxY - radius), radius: radius,
                   startAngle: 180, endAngle: 90, clockwise: true)
    path.close()
    return path
}

/// The border is the 0-100 bar, coloured by pace, with the number in the middle.
func barIcon(number: Int?, text: String, tint: NSColor) -> NSImage {
    let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { r in
        let area = r.insetBy(dx: 1.2, dy: 1.2)
        let radius: CGFloat = 4.5

        let track = outline(area, radius: radius)
        track.lineWidth = 2.2
        NSColor.labelColor.withAlphaComponent(0.28).setStroke()
        track.stroke()

        if let number, number > 0 {
            let length = 4 * (area.width - 2 * radius) + 2 * CGFloat.pi * radius
            let bar = outline(area, radius: radius)
            bar.lineWidth = 2.2
            bar.lineCapStyle = .round
            if number < 100 {
                bar.setLineDash([length * CGFloat(number) / 100, length], count: 2, phase: 0)
            }
            tint.setStroke()
            bar.stroke()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: text.count > 2 ? 8.5 : 11.5, weight: .bold),
            .foregroundColor: NSColor.labelColor
        ]
        let label = text as NSString
        let size = label.size(withAttributes: attributes)
        label.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attributes)
        return true
    }
    image.isTemplate = false   // the border colours must be kept
    return image
}

func signedOutIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { r in
        NSColor.labelColor.setStroke()
        let square = outline(r.insetBy(dx: 1.2, dy: 1.2), radius: 4.5)
        square.lineWidth = 1.6
        square.stroke()
        let head = NSBezierPath(ovalIn: NSRect(x: 8.25, y: 11.5, width: 5.5, height: 5.5))
        head.lineWidth = 1.6
        head.stroke()
        let shoulders = NSBezierPath()
        shoulders.move(to: NSPoint(x: 6, y: 4.5))
        shoulders.curve(to: NSPoint(x: 16, y: 4.5),
                        controlPoint1: NSPoint(x: 7, y: 10.5), controlPoint2: NSPoint(x: 15, y: 10.5))
        shoulders.lineWidth = 1.6
        shoulders.stroke()
        return true
    }
    image.isTemplate = false
    return image
}
