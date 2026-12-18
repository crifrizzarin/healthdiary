import SwiftUI
import WebKit
import Foundation
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        NotificationManager.shared.configure()
        return true
    }
}

@main
struct DiarioSaluteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var health = HealthKitManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(health)
                .task { await health.request() }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var health: HealthKitManager
    @State private var banner: String?

    var body: some View {
        ZStack(alignment: .top) {
            WebView(health: health)
                .ignoresSafeArea(.container, edges: .bottom)
            if let banner {
                Text(banner)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.3)))
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: banner) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        withAnimation { self.banner = nil }
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .diarioHealthRefresh)) { _ in
            Task { await health.request() }
        }
        .onChange(of: health.snapshotJSON) { _, json in
            guard let json,
                  let data = json.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return }
            let steps = (object["steps"] as? Double) ?? 0
            let hrv = (object["hrv"] as? Double) ?? 0
            withAnimation {
                banner = "Salute · \(Int(steps)) passi · \(Int(hrv)) ms HRV"
            }
        }
    }
}

struct WebView: UIViewRepresentable {
    @ObservedObject var health: HealthKitManager

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "health")
        config.userContentController.add(NotificationBridge.shared, name: "notify")

        let webView = WKWebView(frame: .zero, configuration: config)
        NotificationManager.shared.attach(webView: webView)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        if let url = WebSource.startURL {
            // Ignora la cache: la pagina online puo' essere cambiata (Firebase mette max-age=3600).
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            webView.load(request)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard let json = health.snapshotJSON, json != context.coordinator.lastJSON else { return }
        context.coordinator.lastJSON = json
        let script = """
        window.diarioHealth = \(json);
        window.dispatchEvent(new CustomEvent('diariohealth', { detail: window.diarioHealth }));
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var lastJSON: String?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let script = """
            window.DiarioHealth = {
              get: function () { return window.diarioHealth || null; },
              refresh: function () {
                try { window.webkit.messageHandlers.health.postMessage('refresh'); } catch (e) {}
              }
            };
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
            NotificationManager.shared.flushPendingOpen(webView: webView)
            // Rilegge i dati di Salute ora che la pagina e' pronta: se erano arrivati prima della fine del caricamento, la pagina non li avrebbe ricevuti.
            NotificationCenter.default.post(name: .diarioHealthRefresh, object: nil)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "health" else { return }
            NotificationCenter.default.post(name: .diarioHealthRefresh, object: nil)
        }
    }
}

enum WebSource {
    /// Se il sito online cambia indirizzo, aggiorna questo valore.
    static let remote = URL(string: "https://health-diary-4004a.web.app")!

    static var startURL: URL? {
        let bundle = Bundle.main
        if let local = bundle.url(forResource: "index", withExtension: "html", subdirectory: "Web")
            ?? bundle.url(forResource: "index", withExtension: "html") {
            return local
        }
        return remote
    }
}

extension Notification.Name {
    static let diarioHealthRefresh = Notification.Name("diarioHealthRefresh")
}
