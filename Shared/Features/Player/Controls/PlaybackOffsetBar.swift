import SwiftUI

/// A dot on the control that leads to subtitle sync, while a subtitle offset is active.
struct PlaybackOffsetIndicator: View {
    var body: some View {
        Circle()
            .fill(Color.selectionAccent)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// The sync bar wired to the player: audio writes the device-wide preference, subtitles stay in the session.
struct PlayerOffsetBar: View {
    @Environment(SettingsManager.self) private var settingsManager
    let controller: PlayerController
    let kind: PlaybackOffsetKind
    let burnsSubtitles: Bool
    let onDone: () -> Void

    var body: some View {
        PlaybackOffsetBar(
            kind: kind,
            milliseconds: milliseconds,
            isApplying: kind == .audio && controller.isApplyingAudioDelay,
            availability: availability,
            onStep: step(direction:coarse:),
            onReset: { setMilliseconds(0) },
            onDone: onDone,
        )
    }

    /// Top of the screen so the bar does not cover subtitles, unless subtitles are drawn at the top.
    static func alignment(for subtitlePosition: SubtitleVerticalPosition) -> Alignment {
        subtitlePosition == .top ? .bottom : .top
    }

    private var milliseconds: Int {
        switch kind {
        case .audio: controller.audioDelayMilliseconds
        case .subtitles: controller.subtitleDelayMilliseconds
        }
    }

    private var availability: PlaybackOffsetAvailability {
        switch kind {
        case .audio: controller.audioDelayAvailability
        case .subtitles: controller.subtitleDelayAvailability(burnsSubtitles: burnsSubtitles)
        }
    }

    private func step(direction: Int, coarse: Bool) {
        let stepped = kind.range.stepped(PlaybackOffset(milliseconds: milliseconds), by: direction, coarse: coarse)
        setMilliseconds(stepped.milliseconds)
    }

    private func setMilliseconds(_ value: Int) {
        switch kind {
        case .audio:
            controller.setAudioDelay(milliseconds: value)
            settingsManager.setAudioDelayMilliseconds(controller.audioDelayMilliseconds)
        case .subtitles:
            controller.setSubtitleDelay(milliseconds: value)
        }
    }
}

struct PlaybackOffsetBar: View {
    let kind: PlaybackOffsetKind
    let milliseconds: Int
    let isApplying: Bool
    let availability: PlaybackOffsetAvailability
    let onStep: (_ direction: Int, _ coarse: Bool) -> Void
    let onReset: () -> Void
    let onDone: () -> Void

    var body: some View {
        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .videoOverlayGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            // On tvOS the dark scheme already makes text white, and a forced white would stay white on
            // the light focused button background.
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
    }

    private var content: some View {
        ViewThatFits(in: .horizontal) {
            singleRow
            stackedRows
        }
    }

    private var singleRow: some View {
        HStack(spacing: spacing) {
            header
            stepper
            resetButton
            doneButton
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var stackedRows: some View {
        VStack(spacing: rowSpacing) {
            HStack(spacing: spacing) {
                header
                Spacer(minLength: 0)
                resetButton
                doneButton
            }
            stepper
        }
    }

    private var header: some View {
        Label(kind.title, systemImage: kind.systemImage)
            .font(headerFont)
            .lineLimit(1)
    }

    private var stepper: some View {
        PlaybackOffsetStepper(
            kind: kind,
            milliseconds: milliseconds,
            caption: caption,
            isEnabled: availability.isAvailable,
            prefersInitialFocus: true,
            onStep: onStep,
        )
    }

    private var resetButton: some View {
        PlaybackOffsetResetButton(isEnabled: availability.isAvailable && milliseconds != 0, action: onReset)
    }

    private var doneButton: some View {
        Button(action: onDone) {
            Text("common.actions.done")
                .foregroundStyle(.foreground)
        }
        .fontWeight(.semibold)
        .actionButtonStyle(.primary)
    }

    private var caption: String? {
        if let message = availability.message {
            return message
        }
        if isApplying {
            return String(localized: "player.settings.sync.applying")
        }
        return kind.directionLabel(milliseconds: milliseconds)
    }

    private var spacing: CGFloat {
        14
    }

    private var rowSpacing: CGFloat {
        10
    }

    private var headerFont: Font {
        .headline
    }

    private var horizontalPadding: CGFloat {
        16
    }

    private var verticalPadding: CGFloat {
        10
    }

    private var cornerRadius: CGFloat {
        18
    }
}

/// `[−coarse] [−fine]  value  [+fine] [+coarse]`, shared by the player bar and the settings row, which
/// also puts the reset button at the end.
struct PlaybackOffsetStepper: View {
    let kind: PlaybackOffsetKind
    let milliseconds: Int
    var caption: String?
    var isEnabled = true
    var prefersInitialFocus = false
    let onStep: (_ direction: Int, _ coarse: Bool) -> Void
    var onReset: (() -> Void)?

    var body: some View {
        HStack(spacing: spacing) {
            stepButton(.coarseDecrease)
            stepButton(.fineDecrease)
            valueView
            stepButton(.fineIncrease)
            stepButton(.coarseIncrease)
            if let onReset {
                resetButton(action: onReset)
            }
        }
    }

    private var offset: PlaybackOffset {
        PlaybackOffset(milliseconds: milliseconds)
    }

    private var formattedValue: String {
        PlaybackOffsetFormatter.string(milliseconds: milliseconds)
    }

    private var valueView: some View {
        VStack(spacing: 2) {
            Text(formattedValue)
                .font(valueFont)
                .monospacedDigit()
                .foregroundStyle(milliseconds == 0 ? .secondary : .primary)
                .lineLimit(1)
                .fixedSize()
            // Kept in the layout when empty so the buttons do not jump.
            Text(caption ?? " ")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        // Gives up width before the step buttons do on narrow rows, which must never truncate.
        .frame(minWidth: compactValueWidth, idealWidth: valueWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityValue(caption.map { "\(formattedValue), \($0)" } ?? formattedValue)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment: onStep(1, false)
            case .decrement: onStep(-1, false)
            @unknown default: break
            }
        }
    }

    private func stepButton(_ control: PlaybackOffsetControl) -> some View {
        let stepMilliseconds = control.direction * kind.range.stepMilliseconds(coarse: control.isCoarse)
        let enabled = isEnabled && kind.range.canStep(offset, direction: control.direction)
        return PlaybackOffsetStepButton(
            title: PlaybackOffsetFormatter.stepLabel(milliseconds: stepMilliseconds, kind: kind),
            accessibilityLabel: kind.directionLabel(milliseconds: stepMilliseconds) ?? "",
            accessibilityValue: PlaybackOffsetFormatter.string(milliseconds: stepMilliseconds),
            isEnabled: enabled,
            action: { onStep(control.direction, control.isCoarse) },
        )
    }

    private func resetButton(action: @escaping () -> Void) -> some View {
        PlaybackOffsetResetButton(isEnabled: isEnabled && milliseconds != 0, action: action)
    }

    private var spacing: CGFloat {
        8
    }

    private var valueWidth: CGFloat {
        96
    }

    private var compactValueWidth: CGFloat {
        72
    }

    private var valueFont: Font {
        .headline
    }
}

struct PlaybackOffsetResetButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
                .font(.body.weight(.semibold))
                .foregroundStyle(.foreground)
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(Text("player.settings.sync.reset"))
    }
}

enum PlaybackOffsetControl: String, Hashable {
    case coarseDecrease
    case fineDecrease
    case fineIncrease
    case coarseIncrease
    case reset

    var direction: Int {
        switch self {
        case .coarseDecrease, .fineDecrease: -1
        case .fineIncrease, .coarseIncrease: 1
        case .reset: 0
        }
    }

    var isCoarse: Bool {
        self == .coarseDecrease || self == .coarseIncrease
    }
}

/// Steps once on press, then repeats while held, faster and faster.
private struct PlaybackOffsetStepButton: View {
    let title: String
    let accessibilityLabel: String
    let accessibilityValue: String
    let isEnabled: Bool
    let action: () -> Void

    @State private var repeatTask: Task<Void, Never>?

    var body: some View {
        Text(title)
            .font(.callout.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(minWidth: minSize, minHeight: minSize)
            .background(
                Color.primary.opacity(repeatTask == nil ? 0.12 : 0.28),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous),
            )
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in startIfNeeded() }
                    .onEnded { _ in stop() },
            )
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    stop()
                }
            }
            .onDisappear(perform: stop)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(accessibilityValue)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if isEnabled {
                    action()
                }
            }
    }

    private var minSize: CGFloat {
        #if os(iOS)
            44
        #else
            30
        #endif
    }

    private func startIfNeeded() {
        guard repeatTask == nil, isEnabled else { return }
        action()
        repeatTask = Task { @MainActor in
            var index = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: PlaybackOffsetRepeat.interval(beforeRepeat: index))
                guard !Task.isCancelled else { return }
                action()
                index += 1
            }
        }
    }

    private func stop() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}

/// "Audio offset" in Settings > Playback: the same four buttons, without the bar.
struct AudioDelaySettingsRow: View {
    @Environment(SettingsManager.self) private var settingsManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("settings.playback.audioDelay")
                // Beside the title: next to the steppers it pushes them past an iPhone row's width.
                Spacer(minLength: 0)
                PlaybackOffsetResetButton(isEnabled: milliseconds != 0, action: reset)
            }
            PlaybackOffsetStepper(
                kind: .audio,
                milliseconds: milliseconds,
                caption: PlaybackOffsetKind.audio.directionLabel(milliseconds: milliseconds),
                onStep: { direction, coarse in
                    let current = PlaybackOffset(milliseconds: milliseconds)
                    let stepped = PlaybackOffsetRange.audio.stepped(current, by: direction, coarse: coarse)
                    settingsManager.setAudioDelayMilliseconds(stepped.milliseconds)
                },
                onReset: stepperReset,
            )
        }
    }

    private var milliseconds: Int {
        settingsManager.playback.audioDelayMilliseconds
    }

    /// tvOS keeps reset in the stepper so focus can move to it from the buttons.
    private var stepperReset: (() -> Void)? {
        nil
    }

    private func reset() {
        settingsManager.setAudioDelayMilliseconds(0)
    }
}
