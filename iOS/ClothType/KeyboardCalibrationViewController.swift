import UIKit

/// Compares two real system-wide keyboards in the same responder, including
/// prediction bar, system controls and safe area. Works without an App Group.
final class KeyboardCalibrationViewController: UIViewController {
    private let field = UITextField()
    private let instruction = WorkbenchStyle.text("", style: .subheadline, size: 14, color: WorkbenchStyle.muted)
    private let reading = UILabel()
    private let record = WorkbenchStyle.primary(String(localized: "记录日文键盘高度"), icon: "ruler")
    private var guideProbe: UIView!
    private var occupiedHeight: CGFloat?
    private var reference: CGFloat?
    private var referenceWidth: CGFloat?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "校准键盘高度")
        view.backgroundColor = WorkbenchStyle.page
        // Track the actual occlusion after the extension and any accessory
        // have settled, even if UIKit coalesces its keyboard frame notifications.
        guideProbe = UIView()
        guideProbe.isUserInteractionEnabled = false
        guideProbe.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(guideProbe)
        NSLayoutConstraint.activate([
            guideProbe.topAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            guideProbe.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            guideProbe.widthAnchor.constraint(equalToConstant: 0),
            guideProbe.heightAnchor.constraint(equalToConstant: 0)
        ])
        field.autocapitalizationType = .sentences
        field.attributedPlaceholder = NSAttributedString(string: String(localized: "校准输入框"),
                                                          attributes: [.foregroundColor: WorkbenchStyle.muted])
        field.accessibilityLabel = String(localized: "校准输入框")
        field.borderStyle = .none
        field.backgroundColor = WorkbenchStyle.page
        field.layer.cornerRadius = 11
        field.layer.cornerCurve = .continuous
        field.textColor = WorkbenchStyle.ink
        field.tintColor = WorkbenchStyle.action
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 45).isActive = true
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        reading.font = .preferredFont(forTextStyle: .subheadline)
        reading.textColor = WorkbenchStyle.ink
        reading.isUserInteractionEnabled = false
        reading.isAccessibilityElement = false
        reading.translatesAutoresizingMaskIntoConstraints = false
        field.addSubview(reading)
        NSLayoutConstraint.activate([
            reading.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 12),
            reading.trailingAnchor.constraint(lessThanOrEqualTo: field.trailingAnchor, constant: -12),
            reading.centerYAnchor.constraint(equalTo: field.centerYAnchor)
        ])
        instruction.text = String(localized: "在下方输入框中切换到系统日文假名键盘（日本語かな），然后记录高度。习惯罗马字布局时，也可以记录「日本語ローマ字」。")
        record.isEnabled = false
        record.addTarget(self, action: #selector(recordHeight), for: .touchUpInside)
        let label = WorkbenchStyle.text(String(localized: "系统键盘高度"), style: .headline, size: 19, weight: .semibold)
        label.accessibilityTraits.insert(.header)
        let deck = WorkbenchStyle.column([record], padding: .init(top: 12, leading: 12, bottom: 12, trailing: 12))
        deck.backgroundColor = WorkbenchStyle.deck
        let stack = WorkbenchStyle.column([WorkbenchStyle.paperCard([label, instruction, field]),
                                          WorkbenchStyle.rule(WorkbenchStyle.ribbon, height: 5), deck], spacing: 0)
        stack.backgroundColor = WorkbenchStyle.paper
        stack.layer.cornerRadius = 17
        stack.layer.cornerCurve = .continuous
        stack.clipsToBounds = true
        WorkbenchStyle.place(stack, in: view, above: view.keyboardLayoutGuide.topAnchor)
        NotificationCenter.default.addObserver(self, selector: #selector(inputModeChanged),
            name: UITextInputMode.currentInputModeDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(frameChanged),
            name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
    }
    private var isJapanese: Bool { field.textInputMode?.primaryLanguage?.hasPrefix("ja") == true }

    @objc private func inputModeChanged() {
        record.isEnabled = occupiedHeight != nil && isJapanese
    }
    @objc private func frameChanged(_ notification: Notification) {
        guard let window = view.window, field.isFirstResponder,
              let screenFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let frame = window.convert(screenFrame, from: window.screen.coordinateSpace)
        let height = window.bounds.intersection(frame).height
        occupiedHeight = frame.width >= window.bounds.width-2 && frame.maxY >= window.bounds.maxY-1 && height > 100 ? height : nil
        inputModeChanged()
        updateReferenceField()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard field.isFirstResponder, occupiedHeight != nil, let referenceWidth,
              referenceWidth == view.bounds.width else { return }
        let visible = view.bounds.maxY - guideProbe.frame.minY
        if visible > 100, visible < 600, abs((occupiedHeight ?? 0)-visible) > 0.5 {
            occupiedHeight = visible
            updateReferenceField()
        }
    }
    @objc private func recordHeight() {
        guard isJapanese, let height = occupiedHeight, let window = view.window else { return }
        KeyboardHeightProfile(screen: window.screen.bounds.size, width: view.bounds.width,
            compactHeight: traitCollection.verticalSizeClass == .compact,
            system: ProcessInfo.processInfo.operatingSystemVersion).saveOccupied(height)
        reference = height
        referenceWidth = view.bounds.width
        record.accessibilityLabel = String(localized: "重新记录系统高度")
        record.setNeedsUpdateConfiguration()
        instruction.text = String(localized: "已记录 \(Int(height.rounded())) pt。切换到 ClothType，打开左上角设置，点击「应用本次高度校准」。横屏可单独校准。")
        updateReferenceField()
    }
    private func updateReferenceField() {
        guard let reference, let current = occupiedHeight else { return }
        guard referenceWidth == view.bounds.width else {
            self.reference = nil
            field.text = ""
            field.accessibilityValue = nil
            reading.text = nil
            field.textColor = WorkbenchStyle.ink
            field.tintColor = WorkbenchStyle.action
            instruction.text = String(localized: "方向已改变，请切换到日文键盘并重新记录高度。")
            return
        }
        let marker = KeyboardHeightReference(width: view.bounds.width, native: reference, current: current).text
        reading.text = String(localized: "系统 \(Int(reference.rounded())) pt   ·   当前 \(Int(current.rounded())) pt")
        field.textColor = .clear
        field.tintColor = .clear
        field.accessibilityValue = reading.text
        if field.text != marker {
            field.text = marker
            let end = field.endOfDocument
            field.selectedTextRange = field.textRange(from: end, to: end)
        }
    }
}
