import UIKit

/// 04a 专用性能与边界宿主：只通过 `-ct-perf-host` 启动参数进入，正式用户流程不出现。
final class PerformanceHostViewController: UIViewController {
    private let status = UILabel()
    private let plain = UITextField()
    private let multiline = UITextView()
    private let url = UITextField()
    private let email = UITextField()
    private let number = UITextField()
    private let password = UITextField()
    private let partial = PartialContextTextField()
    private weak var activeField: UIResponder?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = WorkbenchStyle.page
        title = "Perf Host"
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Send", style: .plain, target: self, action: #selector(sendTapped))

        status.accessibilityIdentifier = "perf.status"
        status.text = "ready"
        status.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        status.textColor = .secondaryLabel

        configure(plain, id: "plain", type: .default)
        multiline.accessibilityIdentifier = "perf.field.multiline"
        multiline.accessibilityLabel = "multiline"
        multiline.font = .preferredFont(forTextStyle: .body)
        multiline.layer.borderColor = UIColor.separator.cgColor
        multiline.layer.borderWidth = 1
        multiline.heightAnchor.constraint(equalToConstant: 90).isActive = true
        multiline.delegate = self
        configure(url, id: "url", type: .URL)
        configure(email, id: "email", type: .emailAddress)
        configure(number, id: "number", type: .numberPad)
        configure(password, id: "password", type: .default)
        password.isSecureTextEntry = true
        configure(partial, id: "partial", type: .default)

        let stack = UIStackView(arrangedSubviews: [status, plain, multiline, url, email, number, password, partial])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
    }

    private func configure(_ field: UITextField, id: String, type: UIKeyboardType) {
        field.tag = 0
        field.accessibilityIdentifier = "perf.field." + id
        field.accessibilityLabel = id
        field.placeholder = id
        field.keyboardType = type
        field.borderStyle = .roundedRect
        field.returnKeyType = .send
        field.delegate = self
        field.addTarget(self, action: #selector(editingBegan(_:)), for: .editingDidBegin)
    }

    @objc private func editingBegan(_ sender: UITextField) { activeField = sender }

    @objc private func sendTapped() {
        if let field = activeField as? UITextField { field.text = ""; field.sendActions(for: .editingChanged) }
        else if let view = activeField as? UITextView { view.text = "" }
        status.text = "sent"
    }
}

extension PerformanceHostViewController: UITextFieldDelegate, UITextViewDelegate {
    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool { activeField = textView; return true }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        status.text = "action=send"
        textField.text = ""
        return true
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if text == "\n" {
            status.text = "action=newline"
            return false
        }
        return true
    }
}

/// 只向宿主代理暴露光标前末尾 16 字符的输入框（模拟只返回部分上下文的应用）。
final class PartialContextTextField: UITextField {
    override func text(in range: UITextRange) -> String? {
        let text = super.text(in: range)
        guard let text, text.count > 16, range.end == selectedTextRange?.start else { return text }
        return String(text.suffix(16))
    }
}
