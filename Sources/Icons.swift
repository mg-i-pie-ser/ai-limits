import AppKit

private let gaugeWidth: CGFloat = 32
private let iconHeight: CGFloat = 22
private let tagWidth: CGFloat = 11
private let cornerRadius: CGFloat = 6

/// Red from 90%, orange when burning faster than average, green otherwise.
func tintColor(_ limit: Limit) -> NSColor {
    if shownValue(limit) >= 90 { return .systemRed }
    return isAboveAverage(limit) ? .systemOrange : .systemGreen
}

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

private func drawTag(_ tag: String) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 7.5, weight: .bold),
        .foregroundColor: NSColor.labelColor.withAlphaComponent(0.65)
    ]
    let label = tag as NSString
    let size = label.size(withAttributes: attributes)
    label.draw(at: NSPoint(x: (tagWidth - size.width) / 2 + 0.5, y: (iconHeight - size.height) / 2),
               withAttributes: attributes)
}

/// The border is the 0-100 bar, coloured by pace, with the number in the middle.
/// `tag` is the provider code (shown when several providers are active);
/// `sweep` (0...1) is the position of the light running along the border while refreshing.
func barIcon(number: Int?, text: String, tint: NSColor, tag: String?, sweep: Double?) -> NSImage {
    let offset: CGFloat = tag == nil ? 0 : tagWidth
    let image = NSImage(size: NSSize(width: gaugeWidth + offset, height: iconHeight), flipped: false) { r in
        if let tag = tag { drawTag(tag) }
        let area = NSRect(x: offset + 1.2, y: 1.7, width: gaugeWidth - 2.4, height: iconHeight - 3.4)
        let radius = cornerRadius
        let length = 2 * (area.width - 2 * radius) + 2 * (area.height - 2 * radius) + 2 * CGFloat.pi * radius

        let track = outline(area, radius: radius)
        track.lineWidth = 2.2
        NSColor.labelColor.withAlphaComponent(0.22).setStroke()
        track.stroke()

        if let number, number > 0 {
            let bar = outline(area, radius: radius)
            bar.lineWidth = 2.2
            bar.lineCapStyle = .round
            if number < 100 {
                bar.setLineDash([length * CGFloat(number) / 100, length], count: 2, phase: 0)
            }
            tint.setStroke()
            bar.stroke()
        }

        if let sweep = sweep {
            let dash = length * 0.16
            let light = outline(area, radius: radius)
            light.lineWidth = 2.2
            light.lineCapStyle = .round
            let start = length * CGFloat(sweep)
            light.setLineDash([dash, length - dash], count: 2, phase: (length - start).truncatingRemainder(dividingBy: length))
            NSColor.labelColor.withAlphaComponent(0.85).setStroke()
            light.stroke()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: text.count > 2 ? 11 : 13, weight: .bold),
            .foregroundColor: NSColor.labelColor
        ]
        let label = text as NSString
        let size = label.size(withAttributes: attributes)
        label.draw(at: NSPoint(x: area.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attributes)
        return true
    }
    image.isTemplate = false   // the border colours must be kept
    return image
}

func signedOutIcon(tag: String?) -> NSImage {
    let offset: CGFloat = tag == nil ? 0 : tagWidth
    let image = NSImage(size: NSSize(width: gaugeWidth + offset, height: iconHeight), flipped: false) { _ in
        if let tag = tag { drawTag(tag) }
        NSColor.labelColor.setStroke()
        let area = NSRect(x: offset + 1.2, y: 1.7, width: gaugeWidth - 2.4, height: iconHeight - 3.4)
        let square = outline(area, radius: cornerRadius)
        square.lineWidth = 1.6
        square.stroke()
        let head = NSBezierPath(ovalIn: NSRect(x: offset + 13.25, y: 11.5, width: 5.5, height: 5.5))
        head.lineWidth = 1.6
        head.stroke()
        let shoulders = NSBezierPath()
        shoulders.move(to: NSPoint(x: offset + 11, y: 4.5))
        shoulders.curve(to: NSPoint(x: offset + 21, y: 4.5),
                        controlPoint1: NSPoint(x: offset + 12, y: 10.5),
                        controlPoint2: NSPoint(x: offset + 20, y: 10.5))
        shoulders.lineWidth = 1.6
        shoulders.stroke()
        return true
    }
    image.isTemplate = false
    return image
}
