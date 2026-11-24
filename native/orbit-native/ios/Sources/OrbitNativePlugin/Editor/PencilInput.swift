import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Apple Pencil input with every sample (coalesced touches, up to 240 a second), the predicted next
/// samples (drawn ahead of the tip, so ink doesn't trail), and late pressure refinements.
final class PencilInput: UIGestureRecognizer {
    var began: ((UITouch, UIEvent) -> Void)?
    var moved: ((UITouch, UIEvent) -> Void)?
    var ended: ((UITouch, UIEvent) -> Void)?
    var cancelled: (() -> Void)?
    var refined: ((Set<UITouch>) -> Void)?
    private var tracking: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracking == nil, let t = touches.first else { return }
        tracking = t
        state = .began
        began?(t, event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = tracking, touches.contains(t) else { return }
        state = .changed
        moved?(t, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = tracking, touches.contains(t) else { return }
        ended?(t, event)
        tracking = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = tracking, touches.contains(t) else { return }
        tracking = nil
        cancelled?()
        state = .cancelled
    }

    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        refined?(touches)
    }

    override func reset() {
        super.reset()
        tracking = nil
    }
}
