import UserNotifications

enum ReadingReminder {
    static func schedule(for id: UUID, title: String) async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw ReminderError.permissionDenied
        }

        let content = UNMutableNotificationContent()
        content.title = "Continúa tu lectura"
        content.body = title
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 86_400, repeats: false)
        try await center.add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: trigger))
    }

    static func cancel(for id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    }

    private enum ReminderError: LocalizedError {
        case permissionDenied

        var errorDescription: String? { "Activa las notificaciones de Margen en Configuración para programar un recordatorio." }
    }
}
