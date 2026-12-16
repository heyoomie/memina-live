import SwiftUI
import UIKit

/// Stable native text inputs share one focus owner. Revealing a password
/// changes the existing input rather than ending its editing session.
struct MeminaSignInTextField: UIViewRepresentable {
    @Binding var text: String
    enum Kind { case email, password }
    let kind: Kind
    var revealed = false
    @Binding var focused: Bool
    let submit: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = MeminaTextRole.body.size

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = kind == .password ? PasswordField() : UITextField()
        field.borderStyle = .none
        field.textAlignment = .left
        field.backgroundColor = .clear
        field.textContentType = kind == .email ? .username : .password
        field.keyboardType = kind == .email ? .emailAddress : .default
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = kind == .email ? .next : .go
        field.clearButtonMode = .never
        field.accessibilityLabel = kind == .email ? String(memina: "Email") : String(memina: "Password")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        field.font = UIFont(name: MDSFont.family, size: fontSize)
        let textColor = UIColor(T3LoginTheme.text)
        (field as? PasswordField)?.starColor = textColor
        field.tintColor = UIColor(T3LoginTheme.primary)
        field.attributedPlaceholder = NSAttributedString(string: kind == .email ? "you@example.com" : String(memina: "Your password"), attributes: [
            .foregroundColor: UIColor(T3LoginTheme.muted)
        ])
        let secure = kind == .password && !revealed
        let updateAppearance = {
            field.textColor = secure ? .clear : textColor
            field.setNeedsLayout()
        }
        if field.isSecureTextEntry != secure {
            let selection = field.selectedTextRange
            let updateVisibility = {
                field.isSecureTextEntry = secure
                // UIKit may reset the secure input's display buffer when this changes.
                field.text = text
                if let selection { field.selectedTextRange = selection }
                updateAppearance()
                field.layoutIfNeeded()
            }
            if reduceMotion || text.isEmpty || field.window == nil {
                updateVisibility()
            } else {
                UIView.transition(with: field, duration: 0.2,
                                  options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction],
                                  animations: updateVisibility)
            }
        } else {
            if field.text != text { field.text = text }
            updateAppearance()
        }
        field.accessibilityIdentifier = kind == .email ? "signin-email" : (revealed ? "signin-password-visible" : "signin-password")
        if focused, !field.isFirstResponder { field.becomeFirstResponder() }
        else if !focused, field.isFirstResponder { field.resignFirstResponder() }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: max(24, uiView.font?.lineHeight ?? fontSize))
    }

    static func dismantleUIView(_ field: UITextField, coordinator: Coordinator) {
        field.delegate = nil
        field.text = ""
        field.resignFirstResponder()
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: MeminaSignInTextField
        init(_ parent: MeminaSignInTextField) { self.parent = parent }
        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }
        func textFieldDidBeginEditing(_ textField: UITextField) {
            if !parent.focused { parent.focused = true }
        }
        func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.focused { parent.focused = false }
        }
        func textFieldDidChangeSelection(_ textField: UITextField) {
            if textField.isSecureTextEntry { textField.setNeedsLayout() }
        }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.submit()
            return false
        }
    }
}

/// Paints the mask without replacing the native secure editor or its text positions.
private final class PasswordField: UITextField {
    var starColor: UIColor = .clear
    private lazy var stars: CAShapeLayer = {
        let stars = CAShapeLayer()
        stars.masksToBounds = true
        layer.addSublayer(stars)
        return stars
    }()

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stars.frame = bounds
        stars.fillColor = starColor.cgColor
        stars.path = starPath()
        CATransaction.commit()
    }

    private func starPath() -> CGPath? {
        guard isSecureTextEntry, let text, !text.isEmpty, let font, !bounds.isEmpty else { return nil }
        let path = CGMutablePath()
        let start = beginningOfDocument
        var offset = 0
        var previousX = caretRect(for: start).midX
        for character in text {
            offset += String(character).utf16.count
            guard let position = position(from: start, offset: offset) else { break }
            let x = caretRect(for: position).midX
            let center = (previousX + x) / 2
            let radius = min(font.pointSize * 0.23, abs(x - previousX) * 0.42)
            if radius > 0, center + radius >= bounds.minX, center - radius <= bounds.maxX {
                addStar(to: path, x: center, radius: radius)
            }
            previousX = x
        }
        return path
    }

    private func addStar(to path: CGMutablePath, x: CGFloat, radius: CGFloat) {
        let y = bounds.midY
        let inset = radius * 0.27
        path.move(to: CGPoint(x: x, y: y - radius))
        path.addQuadCurve(to: CGPoint(x: x + radius, y: y), control: CGPoint(x: x + inset, y: y - inset))
        path.addQuadCurve(to: CGPoint(x: x, y: y + radius), control: CGPoint(x: x + inset, y: y + inset))
        path.addQuadCurve(to: CGPoint(x: x - radius, y: y), control: CGPoint(x: x - inset, y: y + inset))
        path.addQuadCurve(to: CGPoint(x: x, y: y - radius), control: CGPoint(x: x - inset, y: y - inset))
        path.closeSubpath()
    }
}
