import AppKit

/// A single template image lets AppKit handle menu bar tint, selection and contrast.
/// Fixed symbol and text slots keep the icon, percent sign and other items still.
@MainActor
struct StatusMeter: Equatable {
    let usage: Int?
    let showNumber: Bool
    let warning: Bool

    init(usage: Int?, showNumber: Bool, warning: Bool) {
        self.usage = showNumber ? usage : nil
        self.showNumber = showNumber
        self.warning = warning
    }

    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let iconSize: CGFloat = 18
    private static let numberWidth = ceil(("100%" as NSString).size(withAttributes: [.font: font]).width)
    private static let fullWidth = iconSize + 3 + numberWidth

    static func length(showNumber: Bool) -> CGFloat {
        showNumber ? fullWidth + 10 : NSStatusItem.squareLength
    }

    func image() -> NSImage {
        let icon = NSImage(systemSymbolName: warning ? "thermometer.high" : "display",
                           accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        let label = NSAttributedString(string: usage.map { "\($0)%" } ?? "—",
                                       attributes: [.font: Self.font, .foregroundColor: NSColor.black])
        let size = NSSize(width: showNumber ? Self.fullWidth : Self.iconSize, height: Self.iconSize)
        let image = NSImage(size: size, flipped: false) { rect in
            if let icon {
                let scale = min(Self.iconSize / icon.size.width, Self.iconSize / icon.size.height)
                let width = icon.size.width * scale
                let height = icon.size.height * scale
                let slot = NSRect(x: rect.minX + (Self.iconSize - width) / 2, y: rect.midY - height / 2,
                                  width: width, height: height)
                icon.draw(in: slot)
            }
            if showNumber {
                let textSize = label.size()
                label.draw(at: NSPoint(x: rect.maxX - textSize.width, y: floor(rect.midY - textSize.height / 2)))
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = warning ? "High thermal pressure" : "Pulso"
        return image
    }
}
