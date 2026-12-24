import UIKit

protocol StatusBarDelegate: AnyObject {
    func barPicked(_ suggestion: String)
    func barCancel()
    func barStop()
    func barMessageTapped()
}

/// The strip above the keys: suggestions like the stock predictive bar, or the dictation controls.
final class StatusBarView: UIView {
    enum Mode: Equatable {
        case suggestions([String])
        case recording
        case transcribing
        case message(String)
    }

    weak var delegate: StatusBarDelegate?
    var mode: Mode = .suggestions([]) { didSet { if oldValue != mode { render() } } }
    var palette = Palette.light { didSet { if oldValue != palette { render() } } }
    var waitingText = "Transcribing…" { didSet { label.text = waitingText; setNeedsLayout() } }

    private var suggestionButtons: [UIButton] = []
    private var separators: [UIView] = []
    private let cancelButton = UIButton(type: .system)
    private let stopButton = UIButton(type: .system)
    private let wave = WaveformView()
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let messageButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        cancelButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        cancelButton.addAction(UIAction { [weak self] _ in self?.delegate?.barCancel() }, for: .touchUpInside)
        stopButton.setImage(UIImage(systemName: "stop.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)), for: .normal)
        stopButton.tintColor = .white
        stopButton.backgroundColor = .systemRed
        stopButton.layer.cornerCurve = .continuous
        stopButton.addAction(UIAction { [weak self] _ in self?.delegate?.barStop() }, for: .touchUpInside)
        label.font = .systemFont(ofSize: 15)
        label.text = waitingText
        messageButton.titleLabel?.font = .systemFont(ofSize: 14)
        messageButton.titleLabel?.numberOfLines = 2
        messageButton.titleLabel?.textAlignment = .center
        messageButton.addAction(UIAction { [weak self] _ in self?.delegate?.barMessageTapped() }, for: .touchUpInside)
        for v in [cancelButton, stopButton, wave, label, spinner, messageButton] as [UIView] { addSubview(v) }
        render()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func push(level: Float) { wave.push(level) }

    private func render() {
        suggestionButtons.forEach { $0.removeFromSuperview() }
        separators.forEach { $0.removeFromSuperview() }
        suggestionButtons = []
        separators = []
        var recording = false, transcribing = false, message = false
        switch mode {
        case .suggestions(let words):
            for word in words.prefix(3) {
                let b = UIButton(type: .system)
                b.setTitle(word, for: .normal)
                b.setTitleColor(palette.text, for: .normal)
                b.titleLabel?.font = .systemFont(ofSize: 17)
                b.titleLabel?.lineBreakMode = .byTruncatingMiddle
                b.addAction(UIAction { [weak self] _ in self?.delegate?.barPicked(word) }, for: .touchUpInside)
                addSubview(b)
                suggestionButtons.append(b)
            }
            for _ in 0..<max(0, suggestionButtons.count - 1) {
                let s = UIView()
                s.backgroundColor = palette.separator
                addSubview(s)
                separators.append(s)
            }
        case .recording:
            recording = true
        case .transcribing:
            transcribing = true
        case .message(let text):
            message = true
            messageButton.setTitle(text, for: .normal)
        }
        cancelButton.isHidden = !recording
        stopButton.isHidden = !recording
        wave.isHidden = !recording
        label.isHidden = !transcribing
        spinner.isHidden = !transcribing
        if transcribing { spinner.startAnimating() } else { spinner.stopAnimating() }
        messageButton.isHidden = !message
        cancelButton.tintColor = palette.text
        wave.color = palette.text
        label.textColor = palette.secondaryText
        spinner.color = palette.text
        messageButton.setTitleColor(palette.secondaryText, for: .normal)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        if !suggestionButtons.isEmpty {
            let slot = w / CGFloat(suggestionButtons.count)
            for (i, b) in suggestionButtons.enumerated() {
                b.frame = CGRect(x: CGFloat(i) * slot + 4, y: 0, width: slot - 8, height: h)
            }
            let hairline = 1 / (window?.screen.scale ?? 2)
            for (i, s) in separators.enumerated() {
                s.frame = CGRect(x: CGFloat(i + 1) * slot, y: 10, width: hairline, height: h - 20)
            }
        }
        cancelButton.frame = CGRect(x: 6, y: (h - 36) / 2, width: 36, height: 36)
        stopButton.frame = CGRect(x: w - 58, y: (h - 30) / 2, width: 52, height: 30)
        stopButton.layer.cornerRadius = 15
        wave.frame = CGRect(x: 54, y: 9, width: max(0, w - 54 - 70), height: max(0, h - 18))
        label.sizeToFit()
        let total = 28 + label.bounds.width
        spinner.center = CGPoint(x: (w - total) / 2 + 10, y: h / 2)
        label.frame.origin = CGPoint(x: (w - total) / 2 + 28, y: (h - label.bounds.height) / 2)
        messageButton.frame = bounds.insetBy(dx: 12, dy: 2)
    }
}

final class WaveformView: UIView {
    var color: UIColor = .black { didSet { setNeedsDisplay() } }
    private var levels = [CGFloat](repeating: 0, count: 40)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func push(_ rms: Float) {
        levels.removeFirst()
        levels.append(min(1, CGFloat(max(rms, 0)).squareRoot() * 3.2))
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let gap: CGFloat = 2
        let n = CGFloat(levels.count)
        let barWidth = max(1.5, (bounds.width - gap * (n - 1)) / n)
        color.setFill()
        for (i, level) in levels.enumerated() {
            let h = max(3, level * bounds.height)
            let r = CGRect(x: CGFloat(i) * (barWidth + gap), y: (bounds.height - h) / 2, width: barWidth, height: h)
            UIBezierPath(roundedRect: r, cornerRadius: barWidth / 2).fill()
        }
    }
}
