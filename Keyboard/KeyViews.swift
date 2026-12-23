import UIKit

/// Apple's keyboard colors on iOS 27: every key is the same color, without shadows.
struct Palette: Equatable {
    var key: UIColor
    var pressed: UIColor
    var text: UIColor
    var background: UIColor   // only for snapshots; the system draws the real one
    var separator: UIColor
    var secondaryText: UIColor

    static let light = Palette(
        key: .white,
        pressed: UIColor(red: 0.78, green: 0.79, blue: 0.82, alpha: 1),
        text: .black,
        background: UIColor(red: 0.878, green: 0.882, blue: 0.914, alpha: 1),
        separator: UIColor(white: 0, alpha: 0.15),
        secondaryText: UIColor(white: 0, alpha: 0.5))

    static let dark = Palette(
        key: UIColor(white: 0.267, alpha: 1),
        pressed: UIColor(white: 0.42, alpha: 1),
        text: .white,
        background: UIColor(white: 0.125, alpha: 1),
        separator: UIColor(white: 1, alpha: 0.15),
        secondaryText: UIColor(white: 1, alpha: 0.55))
}

final class KeyView: UIView {
    let kind: KeyKind
    private let label = UILabel()
    private let icon = UIImageView()

    var palette = Palette.light { didSet { restyle() } }
    var isPressed = false { didSet { if oldValue != isPressed { restyle() } } }
    var accent: UIColor? { didSet { restyle() } }                              // blue return, red mic
    var contentHidden = false { didSet { label.alpha = contentHidden ? 0 : 1; icon.alpha = label.alpha } }

    init(kind: KeyKind) {
        self.kind = kind
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        layer.cornerCurve = .continuous
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.contentMode = .center
        addSubview(label)
        addSubview(icon)
        restyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setText(_ text: String, size: CGFloat) {
        label.text = text
        // Apple's keycap letters are a touch bolder and narrower than the system font.
        label.font = .systemFont(ofSize: size, weight: text.count == 1 ? .medium : .regular,
                                 width: text.count == 1 ? UIFont.Width(rawValue: -0.06) : .standard)
        icon.image = nil
    }

    func setSymbol(_ name: String, size: CGFloat = 20) {
        label.text = nil
        icon.image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .regular))
    }

    private func restyle() {
        var fg = palette.text
        if let accent {
            backgroundColor = isPressed ? accent.withAlphaComponent(0.7) : accent
            fg = .white
        } else {
            backgroundColor = isPressed ? palette.pressed : palette.key
        }
        label.textColor = fg
        icon.tintColor = fg
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0)
        icon.frame = bounds
    }
}

/// The enlarged letter bubble that appears above a key while it is held.
final class KeyPopupView: UIView {
    weak var owner: KeyView?
    private let label = UILabel()
    private var keyRect = CGRect.zero
    private var bubble = CGRect.zero
    private var fill = UIColor.white

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        contentMode = .redraw
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 32)
        addSubview(label)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 1.5
        layer.shadowOffset = .zero
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(over key: CGRect, text: String, in container: CGRect, palette: Palette) {
        let width = max((key.width * 1.5).rounded(), key.width + 16)
        let x = min(max(key.midX - width / 2, container.minX), container.maxX - width)
        let b = CGRect(x: x, y: key.minY - 52, width: width, height: 46)
        frame = b.union(key)
        keyRect = key.offsetBy(dx: -frame.minX, dy: -frame.minY)
        bubble = b.offsetBy(dx: -frame.minX, dy: -frame.minY)
        fill = palette.key
        label.text = text
        label.textColor = palette.text
        label.frame = bubble
        layer.shadowPath = shape().cgPath
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        fill.setFill()
        shape().fill()
    }

    /// Bubble on top, flaring down into the key.
    private func shape() -> UIBezierPath {
        let k = keyRect, b = bubble, r: CGFloat = 8.5, R: CGFloat = 11
        let p = UIBezierPath()
        p.move(to: CGPoint(x: k.minX, y: k.maxY - r))
        p.addLine(to: CGPoint(x: k.minX, y: k.minY + 2))
        p.addCurve(to: CGPoint(x: b.minX, y: b.maxY - R),
                   controlPoint1: CGPoint(x: k.minX, y: b.maxY), controlPoint2: CGPoint(x: b.minX, y: b.maxY + 4))
        p.addLine(to: CGPoint(x: b.minX, y: b.minY + R))
        p.addQuadCurve(to: CGPoint(x: b.minX + R, y: b.minY), controlPoint: CGPoint(x: b.minX, y: b.minY))
        p.addLine(to: CGPoint(x: b.maxX - R, y: b.minY))
        p.addQuadCurve(to: CGPoint(x: b.maxX, y: b.minY + R), controlPoint: CGPoint(x: b.maxX, y: b.minY))
        p.addLine(to: CGPoint(x: b.maxX, y: b.maxY - R))
        p.addCurve(to: CGPoint(x: k.maxX, y: k.minY + 2),
                   controlPoint1: CGPoint(x: b.maxX, y: b.maxY + 4), controlPoint2: CGPoint(x: k.maxX, y: b.maxY))
        p.addLine(to: CGPoint(x: k.maxX, y: k.maxY - r))
        p.addQuadCurve(to: CGPoint(x: k.maxX - r, y: k.maxY), controlPoint: CGPoint(x: k.maxX, y: k.maxY))
        p.addLine(to: CGPoint(x: k.minX + r, y: k.maxY))
        p.addQuadCurve(to: CGPoint(x: k.minX, y: k.maxY - r), controlPoint: CGPoint(x: k.minX, y: k.maxY))
        p.close()
        return p
    }
}

/// The accent picker that appears on long-press.
final class AlternatesView: UIView {
    private let options: [String]
    private let cell: CGFloat
    private var labels: [UILabel] = []
    private var index = 0
    private static let padding: CGFloat = 4

    var selected: String? { options.indices.contains(index) ? options[index] : nil }

    init(options: [String], cell: CGFloat, palette: Palette) {
        self.options = options
        self.cell = cell
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = palette.key
        layer.cornerRadius = 8
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        for (i, option) in options.enumerated() {
            let l = UILabel(frame: CGRect(x: Self.padding + CGFloat(i) * cell, y: 4, width: cell, height: 40))
            l.text = option
            l.textAlignment = .center
            l.font = .systemFont(ofSize: 24)
            l.textColor = palette.text
            l.layer.cornerRadius = 6
            l.clipsToBounds = true
            addSubview(l)
            labels.append(l)
        }
        restyle(palette)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    static func width(count: Int, cell: CGFloat) -> CGFloat { CGFloat(count) * cell + padding * 2 }

    func select(x: CGFloat) {
        let i = max(0, min(options.count - 1, Int((x - Self.padding) / cell)))
        guard i != index else { return }
        index = i
        restyle(nil)
    }

    private var textColor = UIColor.black
    private func restyle(_ palette: Palette?) {
        if let palette { textColor = palette.text }
        for (i, l) in labels.enumerated() {
            l.backgroundColor = i == index ? .systemBlue : .clear
            l.textColor = i == index ? .white : textColor
        }
    }
}
