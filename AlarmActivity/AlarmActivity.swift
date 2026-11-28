import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 26, *)
struct AlarmActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<ReminderAlarmMetadata>.self) { context in
            SnoozedAlarmCard(
                title: context.attributes.presentation.alert.title,
                interval: snoozeInterval(context.state),
                alarmID: context.state.alarmID
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
            .environment(\.colorScheme, .dark)
        } dynamicIsland: { context in
            let interval = snoozeInterval(context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    SnoozedAlarmCard(
                        title: context.attributes.presentation.alert.title,
                        interval: interval,
                        alarmID: context.state.alarmID
                    )
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            } compactLeading: {
                alarmSymbol
            } compactTrailing: {
                SnoozeCountdown(interval: interval, width: 46)
                    .font(.caption.weight(.semibold))
            } minimal: {
                alarmSymbol
            }
        }
    }

    private var alarmSymbol: some View {
        Image(systemName: "alarm")
            .accessibilityLabel("Snoozed")
    }

    private func snoozeInterval(_ state: AlarmPresentationState) -> Range<Date>? {
        guard case .countdown(let countdown) = state.mode,
              countdown.startDate < countdown.fireDate else { return nil }
        return countdown.startDate..<countdown.fireDate
    }
}

@available(iOS 26, *)
private struct SnoozedAlarmCard: View {
    let title: LocalizedStringResource
    let interval: Range<Date>?
    let alarmID: UUID

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)

                if let interval {
                    let countdown = Text(.currentDate, format: .timer(countingDownIn: interval, showsHours: false))
                        .monospacedDigit()
                        .font(.title3.weight(.semibold))
                        .foregroundColor(snoozeAccent)
                    Text("\(countdown)  Rings at \(interval.upperBound, format: .dateTime.hour().minute())")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if interval != nil {
                SnoozeActions(alarmID: alarmID)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
    }
}

private var snoozeAccent: Color {
    Color(red: 0.83, green: 0.73, blue: 0.97)
}

@available(iOS 26, *)
private struct SnoozeActions: View {
    let alarmID: UUID
    private let buttonDiameter: CGFloat = 50
    private let buttonScale: CGFloat = 5.0 / 6.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { buttons }
            VStack(alignment: .trailing, spacing: 4) { buttons }
        }
        .font(.title3.weight(.semibold))
        .labelStyle(.iconOnly)
        .buttonBorderShape(.circle)
        .controlSize(.large)
    }

    @ViewBuilder
    private var buttons: some View {
        Button(intent: CompleteReminderAlarm(alarmID: alarmID, stopAlarm: true)) {
            Label("Stop Alarm", systemImage: "stop.fill")
                .frame(minWidth: 24, minHeight: 24)
        }
        .buttonStyle(.bordered)
        .tint(.white)
        .fixedSize()
        .scaleEffect(buttonScale)
        .frame(width: buttonDiameter, height: buttonDiameter)
        .accessibilityHint("Silences the alarm and leaves the reminder open")

        Button(intent: CompleteReminderAlarm(alarmID: alarmID)) {
            Label("Done", systemImage: "checkmark")
                .frame(minWidth: 24, minHeight: 24)
                .foregroundStyle(.black)
        }
        .buttonStyle(.borderedProminent)
        .tint(snoozeAccent)
        .fixedSize()
        .scaleEffect(buttonScale)
        .frame(width: buttonDiameter, height: buttonDiameter)
        .accessibilityLabel("Complete reminder")
    }
}

@available(iOS 26, *)
private struct SnoozeCountdown: View {
    let interval: Range<Date>?
    let width: CGFloat

    var body: some View {
        if let interval {
            Text(.currentDate, format: .timer(countingDownIn: interval, showsHours: false))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.trailing)
                .frame(width: width, alignment: .trailing)
        }
    }
}
