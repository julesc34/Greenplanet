import SwiftUI
import UIKit

/// Everything the person can do, without a single visible control.
struct GestureHandler {
    var holdBegan: @MainActor (CGPoint) -> Void
    var holdMoved: @MainActor (CGPoint) -> Void
    var holdEnded: @MainActor () -> Void
    var holdCancelled: @MainActor () -> Void
    var navigationBegan: @MainActor () -> Void
    var pinched: @MainActor (_ factor: CGFloat, _ focus: CGPoint) -> Void
    var panned: @MainActor (_ translation: CGPoint) -> Void
    var navigationEnded: @MainActor () -> Void
    var doubleTapped: @MainActor () -> Void
    var swipedUpFromBottom: @MainActor () -> Void
    var exportRequested: @MainActor () -> Void
}

/// UIKit gesture recognizers, because SwiftUI cannot tell one finger from two:
/// - one finger, press and hold ........ birth of a light
/// - two fingers, pinch / slide ........ zoom / move
/// - double tap ........................ back to the whole constellation
/// - swipe up from the lower part ...... the single line of information
/// - two fingers, press and hold ....... export and share
struct GestureLayer: UIViewRepresentable {
    var handler: GestureHandler

    func makeCoordinator() -> Coordinator {
        Coordinator(handler: handler)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        let coordinator = context.coordinator

        let hold = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleHold(_:)))
        hold.minimumPressDuration = 0.12
        hold.allowableMovement = 24
        hold.numberOfTouchesRequired = 1

        let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2

        let pinch = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePinch(_:)))

        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2

        let exportPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleExport(_:)))
        exportPress.numberOfTouchesRequired = 2
        exportPress.minimumPressDuration = 0.9
        exportPress.allowableMovement = 16

        let swipe = UISwipeGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleSwipe(_:)))
        swipe.direction = .up
        swipe.numberOfTouchesRequired = 1

        for recognizer in [hold, doubleTap, pinch, pan, exportPress, swipe] as [UIGestureRecognizer] {
            recognizer.delegate = coordinator
            view.addGestureRecognizer(recognizer)
        }
        coordinator.navigation = [pinch, pan, exportPress]
        coordinator.swipe = swipe
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.handler = handler
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handler: GestureHandler
        var navigation: [UIGestureRecognizer] = []
        weak var swipe: UISwipeGestureRecognizer?
        private var swipeStart: CGPoint?
        private var activeNavigation = 0

        init(handler: GestureHandler) {
            self.handler = handler
        }

        @objc func handleHold(_ recognizer: UILongPressGestureRecognizer) {
            let location = recognizer.location(in: recognizer.view)
            switch recognizer.state {
            case .began: handler.holdBegan(location)
            case .changed: handler.holdMoved(location)
            case .ended: handler.holdEnded()
            case .cancelled, .failed: handler.holdCancelled()
            default: break
            }
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            if recognizer.state == .ended { handler.doubleTapped() }
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                beginNavigation()
            case .changed:
                handler.pinched(recognizer.scale, recognizer.location(in: recognizer.view))
                recognizer.scale = 1
            case .ended, .cancelled, .failed:
                endNavigation()
            default: break
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                beginNavigation()
            case .changed:
                handler.panned(recognizer.translation(in: recognizer.view))
                recognizer.setTranslation(.zero, in: recognizer.view)
            case .ended, .cancelled, .failed:
                endNavigation()
            default: break
            }
        }

        @objc func handleExport(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began { handler.exportRequested() }
        }

        @objc func handleSwipe(_ recognizer: UISwipeGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            // Only from the lower part of the screen ("from the bottom edge").
            let start = swipeStart ?? recognizer.location(in: view)
            if start.y > view.bounds.height * 0.6 { handler.swipedUpFromBottom() }
        }

        private func beginNavigation() {
            if activeNavigation == 0 { handler.navigationBegan() }
            activeNavigation += 1
        }

        private func endNavigation() {
            activeNavigation = max(0, activeNavigation - 1)
            if activeNavigation == 0 { handler.navigationEnded() }
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === swipe { swipeStart = touch.location(in: gestureRecognizer.view) }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            // Pinch, two-finger pan and the export press can overlap.
            navigation.contains(gestureRecognizer) && navigation.contains(other)
        }
    }
}
