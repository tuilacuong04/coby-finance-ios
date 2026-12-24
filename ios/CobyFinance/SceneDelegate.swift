import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private weak var webViewController: WebViewController?
    private var privacyBlurView: UIVisualEffectView?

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

    func sceneWillResignActive(_ scene: UIScene) {
        guard UserDefaults.standard.bool(forKey: "coby_privacy_blur"),
              let window = window,
              privacyBlurView == nil else { return }

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        blur.frame = window.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(blur)
        privacyBlurView = blur
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        guard let blur = privacyBlurView else { return }
        UIView.animate(withDuration: 0.18, animations: {
            blur.alpha = 0
        }, completion: { _ in
            blur.removeFromSuperview()
        })
        privacyBlurView = nil
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "cobyfinance" else { return }
        let host = url.host ?? ""
        let path = url.path
        let query = url.query.map { "?\($0)" } ?? ""
        let targetPath = host.isEmpty ? path : "/\(host)\(path)"
        webViewController?.navigateToPath(targetPath + query)
    }
}
