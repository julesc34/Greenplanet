import ExistCore
import SwiftUI

/// The whole app: the void, the lights, and almost nothing else.
struct RootView: View {
    @Environment(ConstellationModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scenePhase
    @State private var hintReady = false

    private var options: EngineOptions {
        var options: EngineOptions = reduceMotion ? .reducedMotion : .app
        if contrast == .increased { options.brightnessBoost = 1.25 }
        return options
    }

    /// 30 fps in Low Power Mode, the display's own rate otherwise (120 Hz on ProMotion).
    private var minimumFrameInterval: Double? {
        ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.0 / 30 : nil
    }

    var body: some View {
        @Bindable var model = model
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color.black

                TimelineView(.animation(minimumInterval: minimumFrameInterval, paused: scenePhase != .active)) { timeline in
                    let frame = model.frame(at: timeline.date, viewSize: size, options: options)
                    Canvas { context, canvasSize in
                        ConstellationRenderer.draw(frame, in: &context, size: canvasSize)
                    }
                }

                GestureLayer(handler: gestureHandler(size: size))

                firstLaunchHint
                infoLine
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .bottom)
        // VoiceOver: one element, a living description, and a way to give birth.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Phrases.accessibilitySummary(count: model.constellation.count, lastLight: model.constellation.lastLightAt))
        .accessibilityAction(named: Text(Phrases.accessibilityBirthAction)) {
            model.createAccessibleLight()
        }
        .sheet(item: $model.exportPayload) { payload in
            ActivityView(items: payload.images)
                .presentationDetents([.medium, .large])
                .presentationBackground(.black)
        }
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            hintReady = true
        }
    }

    // MARK: - The only words

    private var showHint: Bool {
        hintReady && model.isLoaded && model.constellation.isEmpty && model.hold == nil && !model.isSynthetic
    }

    /// First launch only: one quiet line, gone as soon as a finger lands.
    private var firstLaunchHint: some View {
        Text(Phrases.firstLaunchHint)
            .font(.system(size: 13, weight: .ultraLight))
            .tracking(2.5)
            .foregroundStyle(.white.opacity(0.55))
            .opacity(showHint ? 1 : 0)
            .animation(.easeInOut(duration: showHint ? 2.5 : 0.6), value: showHint)
            .allowsHitTesting(false)
    }

    /// Swipe up from the bottom: "1 247 lumières · depuis le 3 mars 2026", then it fades.
    private var infoLine: some View {
        VStack {
            Spacer()
            Text(Phrases.infoLine(count: model.constellation.count, since: model.constellation.firstLightAt))
                .font(.system(size: 11, weight: .ultraLight))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.bottom, 56)
        }
        .opacity(model.infoVisible ? 1 : 0)
        .animation(.easeInOut(duration: model.infoVisible ? 1.2 : 2.0), value: model.infoVisible)
        .allowsHitTesting(false)
    }

    // MARK: - Gestures

    private func gestureHandler(size: CGSize) -> GestureHandler {
        GestureHandler(
            holdBegan: { model.holdBegan(at: $0, viewSize: size, now: .now) },
            holdMoved: { model.holdMoved(to: $0) },
            holdEnded: { model.holdEnded(now: .now) },
            holdCancelled: { model.holdCancelled() },
            navigationBegan: { model.navigationBegan(viewSize: size, now: .now) },
            pinched: { model.pinched(by: $0, around: $1, viewSize: size, now: .now) },
            panned: { model.panned(by: $0, viewSize: size, now: .now) },
            navigationEnded: { model.navigationEnded(velocity: $0, now: .now) },
            doubleTapped: { model.returnHome(now: .now) },
            swipedUpFromBottom: { model.showInfo() },
            exportRequested: { model.requestExport(viewSize: size) }
        )
    }
}

#Preview("500 lumières") {
    RootView()
        .environment(ConstellationModel())
}
