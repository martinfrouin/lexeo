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
                    Toggle("Rappels de révision", isOn: $notificationsEnabled)
                    if notificationsEnabled {
                        DatePicker("Heure", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Une notification par jour avec un mot à réviser : réponds directement dedans.")
                }
                Section {
                    Button("Envoyer une notification de test") { NotificationService.sendTest() }
                } footer: {
                    Text(Grader.isAvailable
                         ? "Elle arrive dans 5 secondes : verrouille le téléphone pour y répondre."
                         : "Apple Intelligence n'est pas disponible : tu évalueras toi-même tes réponses.")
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
