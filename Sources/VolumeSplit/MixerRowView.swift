import AppKit

/// One line of the menu: application icon, name, volume slider and percentage.
/// Clicking the icon mutes the application, or restores its volume.
final class MixerRowView: NSView {
    private let slider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let percentLabel = NSTextField(labelWithString: "100 %")

    private let iconButton = NSButton()

    /// Called with the new percentage (0 to 100) whenever the slider moves.
    var onChange: ((Int) -> Void)?
    /// Called when the icon is clicked.
    var onMuteToggle: (() -> Void)?

    /// Current slider position, in percent.
    var percent: Int { slider.integerValue }

    init(name: String, icon: NSImage, percent: Int) {
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 30))

        iconButton.frame = NSRect(x: 14, y: 6, width: 18, height: 18)
        iconButton.image = icon
        iconButton.imagePosition = .imageOnly
        iconButton.isBordered = false
        iconButton.target = self
        iconButton.action = #selector(iconClicked)
        iconButton.toolTip = "Click to mute or restore the volume"
        addSubview(iconButton)

        let nameLabel = NSTextField(labelWithString: name)
        nameLabel.frame = NSRect(x: 40, y: 6, width: 108, height: 18)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.font = .menuFont(ofSize: 0)
        addSubview(nameLabel)

        slider.frame = NSRect(x: 152, y: 5, width: 92, height: 20)
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.setAccessibilityLabel("Volume of \(name)")
        addSubview(slider)

        percentLabel.frame = NSRect(x: 248, y: 6, width: 44, height: 18)
        percentLabel.alignment = .right
        percentLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        percentLabel.textColor = .secondaryLabelColor
        addSubview(percentLabel)

        slider.integerValue = percent
        updateLabel()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Moves the slider from the code, for example when the icon mutes the application.
    func setPercent(_ value: Int) {
        slider.integerValue = value
        updateLabel()
    }

    @objc private func sliderMoved() {
        updateLabel()
        onChange?(slider.integerValue)
    }

    @objc private func iconClicked() {
        onMuteToggle?()
    }

    private func updateLabel() {
        let value = slider.integerValue
        percentLabel.stringValue = value == 0 ? "Muted" : "\(value) %"
        iconButton.alphaValue = value == 0 ? 0.35 : 1
    }
}
