import SwiftUI

struct SettingsView: View {
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @Environment(\.dismiss) private var dismiss

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: .now) ?? .now
        } set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            reminderHour = components.hour ?? 9
            reminderMinute = components.minute ?? 0
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Notifications", isOn: $notificationsEnabled)
                    if notificationsEnabled {
                        DatePicker("Heure des révisions", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Les jours où un mot est à revoir, une notification te le propose à l'heure choisie : réponds directement dedans. Le lendemain d'un entraînement, un rappel t'invite à continuer.")
                }
            }
            .navigationTitle("Réglages")
            .toolbar { Button("OK") { dismiss() } }
            .onChange(of: notificationsEnabled) { NotificationService.reschedule() }
            .onChange(of: reminderHour) { NotificationService.reschedule() }
            .onChange(of: reminderMinute) { NotificationService.reschedule() }
        }
    }
}
