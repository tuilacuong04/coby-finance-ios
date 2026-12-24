import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private weak var webViewController: WebViewController?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        let rootVC = WebViewController()
        self.webViewController = rootVC
        window.rootViewController = rootVC
        window.makeKeyAndVisible()
        self.window = window

        if let urlContext = connectionOptions.urlContexts.first {
            handleIncomingURL(urlContext.url)
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        handleIncomingURL(url)
    }

    private func handleIncomingURL(_ url: URL) {
        // Support cobyfinance:// deep links mapped to paths on the web app
        guard url.scheme?.lowercased() == "cobyfinance" else { return }
        let host = url.host ?? ""
        let path = url.path
        let query = url.query.map { "?\($0)" } ?? ""
        let targetPath = host.isEmpty ? path : "/\(host)\(path)"
        webViewController?.navigateToPath(targetPath + query)
    }
}
