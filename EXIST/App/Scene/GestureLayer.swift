import QuartzCore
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
    /// `velocity` in points per second, for inertia (zero when there is none).
    var navigationEnded: @MainActor (_ velocity: CGPoint) -> Void
    var doubleTapped: @MainActor () -> Void
    var swipedUpFromBottom: @MainActor () -> Void
    var exportRequested: @MainActor () -> Void
}

/// - one finger, **still** ............. press and hold: birth of a light
/// - one finger, **moving** ............ slide the whole view (with inertia)
///   (a hold that starts sliding more than 40 pt becomes a slide, no birth)
/// - two fingers ....................... pinch to zoom, slide to move
/// - double tap ........................ back to the whole constellation
/// - swipe up from the very bottom edge  the single line of information
/// - two fingers, press and hold ....... export and share
///
/// One finger is followed by a single touch tracker (a long press with no delay and no
/// movement limit) so that "still" and "moving" are decided here, in one place.
struct GestureLayer: UIViewRepresentable {
    var handler: GestureHandler

    /// Movement that turns a fresh touch into a slide.
    static let slideThreshold: CGFloat = 10
    /// Movement that turns a hold in progress into a slide.
    static let holdTolerance: CGFloat = 40
    /// Stillness needed before a touch becomes a hold.
    static let holdDelay: Double = 0.12
    /// Height of the bottom band where an upward swipe shows the information line.
    static let bottomEdge: CGFloat = 44

    func makeCoordinator() -> Coordinator {
        Coordinator(handler: handler)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        let coordinator = context.coordinator

        let tracker = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleOneFinger(_:)))
        tracker.minimumPressDuration = 0
        tracker.allowableMovement = .greatestFiniteMagnitude
        tracker.numberOfTouchesRequired = 1

        let pinch = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePinch(_:)))

        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleTwoFingerPan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2

        let exportPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleExport(_:)))
        exportPress.numberOfTouchesRequired = 2
        exportPress.minimumPressDuration = 0.9
        exportPress.allowableMovement = 16

        for recognizer in [tracker, pinch, pan, exportPress] as [UIGestureRecognizer] {
            recognizer.delegate = coordinator
            view.addGestureRecognizer(recognizer)
        }
        coordinator.twoFingers = [pinch, pan, exportPress]
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.handler = handler
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handler: GestureHandler
        var twoFingers: [UIGestureRecognizer] = []

        private enum OneFinger {
            case idle
            /// Just landed: not yet a hold, not yet a slide.
            case pending(start: CGPoint)
            case holding(start: CGPoint)
            case sliding(last: CGPoint)
            /// Started on the bottom edge going up: maybe the information swipe.
            case edgeSwipe(start: CGPoint)
        }

        private var state = OneFinger.idle
        private var holdTask: Task<Void, Never>?
        private var lastTap: (time: CFTimeInterval, point: CGPoint)?
        private var activeNavigation = 0
        /// Smoothed finger velocity during a slide (points per second).
        private var velocity = CGPoint.zero
        private var lastSampleTime: CFTimeInterval = 0

        init(handler: GestureHandler) {
            self.handler = handler
        }

        // MARK: One finger

        @objc func handleOneFinger(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let location = recognizer.location(in: view)
            switch recognizer.state {
            case .began:
                state = .pending(start: location)
                holdTask?.cancel()
                holdTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(GestureLayer.holdDelay))
                    guard let self, !Task.isCancelled, case .pending(let start) = self.state else { return }
                    self.state = .holding(start: start)
                    self.handler.holdBegan(start)
                }

            case .changed:
                switch state {
                case .pending(let start):
                    guard distance(location, start) > GestureLayer.slideThreshold else { return }
                    holdTask?.cancel()
                    if start.y > view.bounds.height - GestureLayer.bottomEdge, location.y < start.y {
                        state = .edgeSwipe(start: start)
                    } else {
                        startSliding(from: start, to: location)
                    }
                case .holding(let start):
                    if distance(location, start) > GestureLayer.holdTolerance {
                        handler.holdCancelled() // no birth: it becomes a slide
                        startSliding(from: location, to: location)
                    } else {
                        handler.holdMoved(location)
                    }
                case .sliding(let last):
                    slide(from: last, to: location)
                case .edgeSwipe, .idle:
                    break
                }

            case .ended:
                holdTask?.cancel()
                switch state {
                case .pending(let start):
                    tapped(at: start)
                case .holding:
                    handler.holdEnded()
                case .sliding:
                    let recent = CACurrentMediaTime() - lastSampleTime < 0.08
                    endNavigation(velocity: recent ? velocity : .zero)
                case .edgeSwipe(let start):
                    if start.y - location.y > 50 { handler.swipedUpFromBottom() }
                case .idle:
                    break
                }
                state = .idle

            case .cancelled, .failed:
                // Typically a second finger landed: two-finger gestures take over.
                holdTask?.cancel()
                switch state {
                case .holding: handler.holdCancelled()
                case .sliding: endNavigation(velocity: .zero)
                default: break
                }
                state = .idle

            default:
                break
            }
        }

        private func startSliding(from start: CGPoint, to location: CGPoint) {
            beginNavigation()
            velocity = .zero
            lastSampleTime = CACurrentMediaTime()
            state = .sliding(last: start)
            slide(from: start, to: location)
        }

        private func slide(from last: CGPoint, to location: CGPoint) {
            let delta = CGPoint(x: location.x - last.x, y: location.y - last.y)
            handler.panned(delta)
            let now = CACurrentMediaTime()
            let dt = max(now - lastSampleTime, 1.0 / 240)
            let instant = CGPoint(x: delta.x / dt, y: delta.y / dt)
            velocity = CGPoint(x: velocity.x * 0.6 + instant.x * 0.4, y: velocity.y * 0.6 + instant.y * 0.4)
            lastSampleTime = now
            state = .sliding(last: location)
        }

        private func tapped(at point: CGPoint) {
            let now = CACurrentMediaTime()
            if let lastTap, now - lastTap.time < 0.32, distance(point, lastTap.point) < 40 {
                handler.doubleTapped()
                self.lastTap = nil
            } else {
                lastTap = (now, point)
            }
        }

        private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot(a.x - b.x, a.y - b.y)
        }

        // MARK: Two fingers

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                beginNavigation()
            case .changed:
                handler.pinched(recognizer.scale, recognizer.location(in: recognizer.view))
                recognizer.scale = 1
            case .ended, .cancelled, .failed:
                endNavigation(velocity: .zero)
            default: break
            }
        }

        @objc func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                beginNavigation()
            case .changed:
                handler.panned(recognizer.translation(in: recognizer.view))
                recognizer.setTranslation(.zero, in: recognizer.view)
            case .ended:
                endNavigation(velocity: recognizer.velocity(in: recognizer.view))
            case .cancelled, .failed:
                endNavigation(velocity: .zero)
            default: break
            }
        }

        @objc func handleExport(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began { handler.exportRequested() }
        }

        private func beginNavigation() {
            if activeNavigation == 0 { handler.navigationBegan() }
            activeNavigation += 1
        }

        private func endNavigation(velocity: CGPoint) {
            activeNavigation = max(0, activeNavigation - 1)
            if activeNavigation == 0 { handler.navigationEnded(velocity) }
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            // Pinch, two-finger slide and the export press can overlap.
            twoFingers.contains(gestureRecognizer) && twoFingers.contains(other)
        }
    }
}
