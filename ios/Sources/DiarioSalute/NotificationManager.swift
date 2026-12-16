import Foundation
import UserNotifications
import WebKit

/// Notifiche locali dell'app: i promemoria li programma e li mostra l'iPhone,
/// senza ntfy e senza server esterni.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private let center = UNUserNotificationCenter.current()
    private let schedulePrefix = "diario-ev-"
    private let testPrefix = "diario-test-"
    private weak var webView: WKWebView?
    private var configured = false
    private var pendingOpenURL: String?

    /// Da chiamare all'avvio, prima che l'app finisca di partire.
    func configure() {
        guard !configured else { return }
        configured = true
        center.delegate = self
    }

    func attach(webView: WKWebView) {
        self.webView = webView
    }

    // MARK: - Permesso

    private func statusString(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral: return "granted"
        case .denied: return "denied"
        default: return "notDetermined"
        }
    }

    private func currentStatus() async -> String {
        let settings = await center.notificationSettings()
        return statusString(settings.authorizationStatus)
    }

    /// Chiede il permesso (se serve) e restituisce lo stato.
    func requestPermission() async -> [String: Any] {
        let status = await currentStatus()
        if status != "notDetermined" {
            return ["granted": status == "granted", "status": status]
        }
        do {
            let ok = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            return ["granted": ok, "status": ok ? "granted" : "denied"]
        } catch {
            return ["granted": false, "status": "denied", "msg": error.localizedDescription]
        }
    }

    // MARK: - Pianificazione

    /// Toglie i promemoria gia' programmati dall'app.
    private func removeScheduled() async {
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map { $0.identifier }.filter { $0.hasPrefix(schedulePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Prende gli avvisi dalla pagina (routine, promemoria giornaliero, consiglio della sera)
    /// e sostituisce quelli programmati. iOS tiene al massimo 64 notifiche in attesa.
    func replaceSchedule(items: [[String: Any]]) async -> [String: Any] {
        let status = await currentStatus()
        guard status == "granted" else {
            await removeScheduled()
            let msg = status == "denied"
                ? "Notifiche disattivate: abilitale in Impostazioni › Diario Salute › Notifiche."
                : "Tocca “Attiva” per dare il permesso alle notifiche."
            return ["granted": false, "status": status, "count": 0, "error": false, "msg": msg]
        }

        await removeScheduled()
        let now = Date().timeIntervalSince1970
        var added = 0

        for item in items {
            guard added < 60 else { break }
            guard let id = item["id"] as? String, !id.isEmpty else { continue }
            let at = (item["at"] as? NSNumber)?.doubleValue ?? 0
            guard at > now + 1 else { continue }

            let content = UNMutableNotificationContent()
            content.title = (item["title"] as? String) ?? "Promemoria"
            content.body = (item["body"] as? String) ?? ""
            content.sound = .default
            var info: [String: Any] = ["id": id]
            if let url = item["url"] as? String, !url.isEmpty { info["url"] = url }
            content.userInfo = info

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(at - now, 1), repeats: false)
            let request = UNNotificationRequest(identifier: schedulePrefix + id, content: content, trigger: trigger)
            do {
                try await center.add(request)
                added += 1
            } catch {
                continue
            }
        }
        return ["granted": true, "status": status, "count": added, "error": false, "msg": ""]
    }

    /// Notifica di prova tra qualche secondo: arriva anche con l'app chiusa.
    func scheduleTest(title: String, body: String, delay: Double) async -> [String: Any] {
        let status = await currentStatus()
        if status == "notDetermined" {
            let asked = await requestPermission()
            if !(asked["granted"] as? Bool ?? false) {
                return ["ok": false, "status": asked["status"] ?? "denied"]
            }
        } else if status != "granted" {
            return ["ok": false, "status": status]
        }

        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "Diario Salute" : title
        content.body = body.isEmpty ? "Prova riuscita: le notifiche dell'app arrivano." : body
        content.sound = .default
        content.userInfo = ["id": "test", "url": ""]

        let seconds = min(max(delay, 1), 60)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        let request = UNNotificationRequest(identifier: testPrefix + UUID().uuidString, content: content, trigger: trigger)
        do {
            try await center.add(request)
            return ["ok": true, "status": "granted", "seconds": seconds]
        } catch {
            return ["ok": false, "status": "granted", "msg": error.localizedDescription]
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Mostra il banner anche quando l'app e' aperta.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// Tocco sulla notifica: se porta a una pagina (es. consiglio della sera) avvisa la web app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let url = info["url"] as? String, !url.isEmpty else { return }
        await MainActor.run {
            self.pendingOpenURL = url
            if let webView = self.webView { self.deliverOpen(url: url, to: webView) }
        }
    }

    /// Chiamata quando la pagina ha finito di caricare: apre la pagina chiesta dalla notifica
    /// anche se l'app era spenta quando l'utente ha toccato la notifica.
    func flushPendingOpen(webView: WKWebView) {
        guard let url = pendingOpenURL else { return }
        pendingOpenURL = nil
        deliverOpen(url: url, to: webView)
    }

    private func deliverOpen(url: String, to webView: WKWebView) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["url": url]),
              let json = String(data: data, encoding: .utf8) else { return }
        let js = "window.dispatchEvent(new CustomEvent('diarionotifyopen',{detail:\(json)}));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}

/// Riceve i comandi della pagina web: window.webkit.messageHandlers.notify.postMessage({...}).
final class NotificationBridge: NSObject, WKScriptMessageHandler {
    static let shared = NotificationBridge()

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "notify" else { return }
        let body = (message.body as? [String: Any]) ?? [:]
        let id = String(describing: body["id"] ?? "")
        let action = (body["action"] as? String) ?? ""
        let webView = message.webView

        Task {
            var result: [String: Any]
            switch action {
            case "request":
                result = await NotificationManager.shared.requestPermission()
            case "sync":
                let items = (body["items"] as? [[String: Any]]) ?? []
                result = await NotificationManager.shared.replaceSchedule(items: items)
            case "test":
                let title = (body["title"] as? String) ?? "Diario Salute"
                let text = (body["body"] as? String) ?? ""
                let delay = (body["delay"] as? NSNumber)?.doubleValue ?? 10
                result = await NotificationManager.shared.scheduleTest(title: title, body: text, delay: delay)
            default:
                result = ["error": true, "msg": "Azione sconosciuta"]
            }

            let payload: String
            if let data = try? JSONSerialization.data(withJSONObject: result),
               let text = String(data: data, encoding: .utf8) {
                payload = text
            } else {
                payload = "{}"
            }
            let js = "window.__diarioNotifyReply && window.__diarioNotifyReply(\(Self.jsString(id)), \(Self.jsString(payload)));"
            await MainActor.run {
                webView?.evaluateJavaScript(js, completionHandler: nil)
            }
        }
    }

    /// Stringa sicura per JavaScript (virgolette e caratteri speciali).
    private static func jsString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let json = String(data: data, encoding: .utf8), json.count >= 2 else { return "\"\"" }
        return String(json.dropFirst().dropLast())
    }
}
