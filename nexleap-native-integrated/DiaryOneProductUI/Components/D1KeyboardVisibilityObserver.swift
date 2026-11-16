import SwiftUI
import UIKit

/// Observe the real keyboard in this view's window, not TextField focus. A
/// hardware keyboard can keep focus without covering the bottom of the app.
struct D1KeyboardVisibilityObserver: UIViewRepresentable {
    @Binding var coversBottom: Bool

    func makeUIView(context: Context) -> ObserverView { ObserverView() }
    func updateUIView(_ view: ObserverView, context: Context) {
        view.onChange = { value in coversBottom = value }
    }
    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        view.onChange = nil
    }

    final class ObserverView: UIView {
        var onChange: ((Bool) -> Void)?
        private var lastValue = false
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(changed(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
            center.addObserver(self, selector: #selector(hidden), name: UIResponder.keyboardWillHideNotification, object: nil)
            center.addObserver(self, selector: #selector(hidden), name: UIApplication.didEnterBackgroundNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        deinit { NotificationCenter.default.removeObserver(self) }

        @objc private func changed(_ notification: Notification) {
            guard let window, window.isKeyWindow,
                  let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
            let local = window.convert(frame, from: window.screen.coordinateSpace)
            report(Self.occludesBottom(keyboard: local, window: window.bounds))
        }
        @objc private func hidden() { report(false) }
        private func report(_ value: Bool) {
            guard value != lastValue else { return }
            lastValue = value
            onChange?(value)
        }
        static func occludesBottom(keyboard: CGRect, window: CGRect) -> Bool {
            let intersection = keyboard.intersection(window)
            return !intersection.isNull && intersection.height > 1 &&
                intersection.width > window.width * 0.5 &&
                intersection.maxY >= window.maxY - 1
        }
    }
}
