import AppKit

private let gaugeWidth: CGFloat = 32
private let tagWidth: CGFloat = 11

/// Compact icons are taller and leave room under the square for the reset time.
private func iconHeight(_ compact: Bool) -> CGFloat { compact ? 24 : 22 }
private func cornerRadius(_ compact: Bool) -> CGFloat { compact ? 4.8 : 6 }
private func lineWidth(_ compact: Bool) -> CGFloat { compact ? 2.0 : 2.2 }
private func gaugeArea(_ offset: CGFloat, _ compact: Bool) -> NSRect {
    compact ? NSRect(x: offset + 1.2, y: 9.4, width: gaugeWidth - 2.4, height: 13.2)
            : NSRect(x: offset + 1.2, y: 1.7, width: gaugeWidth - 2.4, height: 18.6)
}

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

private func drawTag(_ tag: String, _ compact: Bool) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 7.5, weight: .bold),
        .foregroundColor: NSColor.labelColor.withAlphaComponent(0.65)
    ]
    let label = tag as NSString
    let size = label.size(withAttributes: attributes)
    label.draw(at: NSPoint(x: (tagWidth - size.width) / 2 + 0.5, y: gaugeArea(0, compact).midY - size.height / 2),
               withAttributes: attributes)
}

/// The border is the 0-100 bar, coloured by pace, with the number in the middle.
/// `tag` is the provider code (shown when several providers are active);
/// `sweep` (0...1) is the position of the light running along the border while refreshing.
func barIcon(number: Int?, text: String, tint: NSColor, tag: String?, reset: String? = nil, sweep: Double?) -> NSImage {
    let compact = reset != nil
    let offset: CGFloat = tag == nil ? 0 : tagWidth
    let image = NSImage(size: NSSize(width: gaugeWidth + offset, height: iconHeight(compact)), flipped: false) { r in
        if let tag = tag { drawTag(tag, compact) }
        let area = gaugeArea(offset, compact)
        let radius = cornerRadius(compact)
        let line = lineWidth(compact)
        let length = 2 * (area.width - 2 * radius) + 2 * (area.height - 2 * radius) + 2 * CGFloat.pi * radius

        let track = outline(area, radius: radius)
        track.lineWidth = line
        NSColor.labelColor.withAlphaComponent(0.22).setStroke()
        track.stroke()

        if let number, number > 0 {
            let bar = outline(area, radius: radius)
            bar.lineWidth = line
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
            light.lineWidth = line
            light.lineCapStyle = .round
            let start = length * CGFloat(sweep)
            light.setLineDash([dash, length - dash], count: 2, phase: (length - start).truncatingRemainder(dividingBy: length))
            NSColor.labelColor.withAlphaComponent(0.85).setStroke()
            light.stroke()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: text.count > 3 ? (compact ? 8 : 9.5) : (text.count > 2 ? (compact ? 9 : 11) : (compact ? 10.5 : 13)), weight: .bold),
            .foregroundColor: NSColor.labelColor
        ]
        let label = text as NSString
        let size = label.size(withAttributes: attributes)
        label.draw(at: NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2), withAttributes: attributes)

        if let reset = reset {
            let small: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 6.5, weight: .medium),
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.85)
            ]
            let note = reset as NSString
            let noteSize = note.size(withAttributes: small)
            note.draw(at: NSPoint(x: area.midX - noteSize.width / 2, y: 0.8), withAttributes: small)
        }
        return true
    }
    image.isTemplate = false   // the border colours must be kept
    return image
}

func signedOutIcon(tag: String?, compact: Bool = false) -> NSImage {
    let offset: CGFloat = tag == nil ? 0 : tagWidth
    let image = NSImage(size: NSSize(width: gaugeWidth + offset, height: iconHeight(compact)), flipped: false) { _ in
        if let tag = tag { drawTag(tag, compact) }
        NSColor.labelColor.setStroke()
        let area = gaugeArea(offset, compact)
        let square = outline(area, radius: cornerRadius(compact))
        let headY: CGFloat = compact ? 15.0 : 11.5
        let headSize: CGFloat = compact ? 4.5 : 5.5
        let baseY: CGFloat = compact ? 11.2 : 4.5
        let bendY: CGFloat = compact ? 15.0 : 10.5
        square.lineWidth = 1.6
        square.stroke()
        let head = NSBezierPath(ovalIn: NSRect(x: offset + 13.25, y: headY, width: headSize, height: headSize))
        head.lineWidth = 1.6
        head.stroke()
        let shoulders = NSBezierPath()
        shoulders.move(to: NSPoint(x: offset + 11.5, y: baseY))
        shoulders.curve(to: NSPoint(x: offset + 20.5, y: baseY),
                        controlPoint1: NSPoint(x: offset + 12.5, y: bendY),
                        controlPoint2: NSPoint(x: offset + 19.5, y: bendY))
        shoulders.lineWidth = 1.6
        shoulders.stroke()
        return true
    }
    image.isTemplate = false
    return image
}
