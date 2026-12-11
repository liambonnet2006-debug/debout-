import SwiftUI
import DeboutCore

struct AlarmListView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: WakeAlarm?
    @State private var creating = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if model.alarmService.reliability != .systemAlarm {
                        ReliabilityBanner()
                    }
                    if model.store.alarms.isEmpty {
                        EmptyStateView(symbol: "alarm", title: "Aucun réveil",
                                       message: "Crée ton premier réveil et choisis la mission qui te sortira du lit.")
                    }
                    ForEach(model.store.alarms) { alarm in
                        AlarmRow(alarm: alarm) { editing = alarm }
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Réveils")
            .toolbar {
                Button { creating = true } label: { Image(systemName: "plus.circle.fill").font(.system(size: 22)) }
                    .accessibilityLabel("Nouveau réveil")
            }
            .sheet(item: $editing) { alarm in AlarmEditorView(alarm: alarm, isNew: false) }
            .sheet(isPresented: $creating) { AlarmEditorView(alarm: WakeAlarm(), isNew: true) }
        }
    }
}

struct AlarmRow: View {
    @Environment(AppModel.self) private var model
    let alarm: WakeAlarm
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(alarm.timeString).font(Theme.rounded(44, .heavy)).monospacedDigit()
                        .foregroundStyle(alarm.isEnabled ? .primary : .secondary)
                    Text(alarm.label).font(Theme.rounded(15, .bold))
                    HStack(spacing: 6) {
                        Pill(text: Weekday.summary(alarm.weekdays), symbol: "calendar", color: Theme.indigo)
                        Pill(text: alarm.mission.summary, symbol: alarm.mission.kind.symbol)
                        if alarm.competitionID != nil { Pill(text: "Défi", symbol: "flag.checkered", color: Theme.mint) }
                        if alarm.locksApps { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(get: { alarm.isEnabled },
                                         set: { v in Task { await model.setEnabled(alarm, v) } }))
                    .labelsHidden()
                    .tint(Theme.sunrise)
            }
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .opacity(alarm.isEnabled ? 1 : 0.65)
        }
        .buttonStyle(.plain)
    }
}

struct ReliabilityBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(model.alarmService.reliability.title, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.rounded(16, .heavy)).foregroundStyle(Theme.danger)
                Text(model.alarmService.reliability.explanation).font(Theme.rounded(13, .medium)).foregroundStyle(.secondary)
                Button("Autoriser") { Task { await model.alarmService.requestAuthorization(); await model.resync() } }
                    .font(Theme.rounded(15, .bold))
            }
        }
    }
}
