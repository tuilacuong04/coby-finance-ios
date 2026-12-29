import LocalAuthentication
import SafariServices
import UIKit
import UserNotifications
import WebKit

final class WebViewController: UIViewController {
    private let baseURL: URL = {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "COBY_APP_URL") as? String,
           let url = URL(string: raw),
           url.scheme == "https" {
            return url
        }
        return URL(string: "https://coby-finance.vercel.app")!
    }()

    private var webView: WKWebView!
    private var splashView: UIView!
    private var splashSpinner: UIActivityIndicatorView!
    private var errorOverlay: UIView!
    private var errorDetailLabel: UILabel!
    private var isDarkMode: Bool = false
    private var hasFinishedInitialLoad: Bool = false
    private var downloadDestinationURL: URL?

    private let dailyReminderId = "coby_daily_reminder"
    private let lightBgColor = UIColor(red: 246 / 255, green: 244 / 255, blue: 236 / 255, alpha: 1) // #F6F4EC
    private let darkBgColor = UIColor(red: 22 / 255, green: 22 / 255, blue: 30 / 255, alpha: 1)     // #16161E

    override var preferredStatusBarStyle: UIStatusBarStyle {
        isDarkMode ? .lightContent : .darkContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        isDarkMode = traitCollection.userInterfaceStyle == .dark
        view.backgroundColor = isDarkMode ? darkBgColor : lightBgColor

        setupWebView()
        setupSplashOverlay()
        setupErrorOverlay()
        loadInitialURL()
    }

    private func setupWebView() {
        let contentController = WKUserContentController()
        let weakHandler = WeakScriptMessageHandler(delegate: self)
        contentController.add(weakHandler, name: "cobyTheme")
        contentController.add(weakHandler, name: "cobyHaptic")
        contentController.add(weakHandler, name: "cobyNotify")
        contentController.add(weakHandler, name: "cobyBiometric")
        contentController.add(weakHandler, name: "cobyReady")

        // Mark native iOS environment + hide scrollbars + block pinch/double-tap zoom before first paint
        let nativeInitScript = """
        (function() {
          window.__COBY_NATIVE_IOS__ = true;
          document.documentElement.classList.add('native-ios-app');

          // Hide all web scrollbars across html, body, and nested scrollable containers
          (function injectNoScrollbarStyle() {
            if (document.getElementById('coby-hide-scrollbars')) return;
            var style = document.createElement('style');
            style.id = 'coby-hide-scrollbars';
            style.textContent =
              'html, body, * { scrollbar-width: none !important; -ms-overflow-style: none !important; } ' +
              'html::-webkit-scrollbar, body::-webkit-scrollbar, *::-webkit-scrollbar { display: none !important; width: 0 !important; height: 0 !important; background: transparent !important; }';
            (document.head || document.documentElement).appendChild(style);
          })();

          // Hard-lock pinch & gesture zoom inside WKWebView
          ['gesturestart', 'gesturechange', 'gestureend'].forEach(function(evt) {
            document.addEventListener(evt, function(e) { e.preventDefault(); }, { passive: false });
          });
          document.addEventListener('touchmove', function(e) {
            if (e.touches && e.touches.length > 1) {
              e.preventDefault();
            }
          }, { passive: false });
          var lastTouchEnd = 0;
          document.addEventListener('touchend', function(e) {
            var now = Date.now();
            if (now - lastTouchEnd <= 280) {
              var tag = e.target && e.target.tagName;
              if (tag !== 'INPUT' && tag !== 'TEXTAREA' && tag !== 'BUTTON') {
                e.preventDefault();
              }
            }
            lastTouchEnd = now;
          }, { passive: false });

          function notifyReady() {
            try {
              window.webkit.messageHandlers.cobyReady.postMessage({ ready: true });
            } catch (e) {}
          }
          if (document.readyState === 'interactive' || document.readyState === 'complete') {
            notifyReady();
          } else {
            document.addEventListener('DOMContentLoaded', notifyReady, { once: true });
          }
        })();
        """
        contentController.addUserScript(
            WKUserScript(source: nativeInitScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )

        // Sync dark/light theme, privacy blur flag, and enforce strict viewport scale
        let themeObserverScript = """
        (function() {
          document.documentElement.classList.add('native-ios-app');
          var meta = document.querySelector('meta[name="viewport"]');
          if (meta) {
            meta.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, user-scalable=no, viewport-fit=cover');
          }
          function notifyState() {
            try {
              var isDark = document.documentElement.classList.contains('dark');
              var privacyBlur = localStorage.getItem('coby-privacy-blur') === 'true';
              window.webkit.messageHandlers.cobyTheme.postMessage({
                dark: isDark,
                privacyBlur: privacyBlur
              });
            } catch (e) {}
          }
          notifyState();
          var observer = new MutationObserver(notifyState);
          observer.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
          window.addEventListener('storage', notifyState);
          window.addEventListener('DOMContentLoaded', notifyState);
        })();
        """
        contentController.addUserScript(
            WKUserScript(source: themeObserverScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.applicationNameForUserAgent = "CobyFinanceiOS/1.0"

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.delegate = self
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        webView.scrollView.bouncesZoom = false
        webView.scrollView.minimumZoomScale = 1.0
        webView.scrollView.maximumZoomScale = 1.0
        webView.scrollView.zoomScale = 1.0
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.showsVerticalScrollIndicator = false

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func setupSplashOverlay() {
        splashView = UIView()
        splashView.translatesAutoresizingMaskIntoConstraints = false
        splashView.backgroundColor = isDarkMode ? darkBgColor : lightBgColor

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = "Coby Finance"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = isDarkMode ? .white : UIColor(red: 30 / 255, green: 41 / 255, blue: 59 / 255, alpha: 1)

        splashSpinner = UIActivityIndicatorView(style: .medium)
        splashSpinner.startAnimating()

        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(splashSpinner)
        splashView.addSubview(stack)
        view.addSubview(splashView)

        NSLayoutConstraint.activate([
            splashView.topAnchor.constraint(equalTo: view.topAnchor),
            splashView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            splashView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splashView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.centerXAnchor.constraint(equalTo: splashView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: splashView.centerYAnchor),
        ])
    }

    private func setupErrorOverlay() {
        errorOverlay = UIView()
        errorOverlay.translatesAutoresizingMaskIntoConstraints = false
        errorOverlay.backgroundColor = isDarkMode ? darkBgColor : lightBgColor
        errorOverlay.isHidden = true

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: "wifi.slash"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44),
        ])

        let title = UILabel()
        title.text = "Không thể kết nối Coby Finance"
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        title.textAlignment = .center
        title.numberOfLines = 0

        errorDetailLabel = UILabel()
        errorDetailLabel.text = "Vui lòng kiểm tra kết nối mạng và thử lại."
        errorDetailLabel.font = .systemFont(ofSize: 14, weight: .regular)
        errorDetailLabel.textColor = .secondaryLabel
        errorDetailLabel.textAlignment = .center
        errorDetailLabel.numberOfLines = 0

        let retryButton = UIButton(type: .system)
        var config = UIButton.Configuration.filled()
        config.title = "Thử lại"
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 28, bottom: 10, trailing: 28)
        retryButton.configuration = config
        retryButton.addTarget(self, action: #selector(handleRetryTapped), for: .touchUpInside)

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(errorDetailLabel)
        stack.setCustomSpacing(20, after: errorDetailLabel)
        stack.addArrangedSubview(retryButton)

        errorOverlay.addSubview(stack)
        view.addSubview(errorOverlay)

        NSLayoutConstraint.activate([
            errorOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            errorOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorOverlay.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorOverlay.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorOverlay.trailingAnchor, constant: -32),
        ])
    }

    private func loadInitialURL() {
        errorOverlay.isHidden = true
        var request = URLRequest(url: baseURL)
        request.cachePolicy = .useProtocolCachePolicy
        request.timeoutInterval = 20
        webView.load(request)
    }

    func navigateToPath(_ path: String) {
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        guard let targetURL = URL(string: normalized, relativeTo: baseURL)?.absoluteURL else { return }
        webView.load(URLRequest(url: targetURL))
    }

    @objc private func handleRetryTapped() {
        errorOverlay.isHidden = true
        splashView.alpha = 1
        splashView.isHidden = false
        splashSpinner.startAnimating()
        if webView.url != nil {
            webView.reload()
        } else {
            loadInitialURL()
        }
    }

    private func hideSplash() {
        guard !splashView.isHidden else { return }
        UIView.animate(withDuration: 0.16) {
            self.splashView.alpha = 0
        } completion: { _ in
            self.splashView.isHidden = true
            self.splashSpinner.stopAnimating()
        }
    }

    private func applyTheme(isDark: Bool) {
        guard isDark != isDarkMode else { return }
        isDarkMode = isDark
        let bg = isDark ? darkBgColor : lightBgColor
        view.backgroundColor = bg
        splashView.backgroundColor = bg
        errorOverlay.backgroundColor = bg
        overrideUserInterfaceStyle = isDark ? .dark : .light
        setNeedsStatusBarAppearanceUpdate()
    }

    private func triggerNativeHaptic(kind: String) {
        switch kind {
        case "medium":
            let gen = UIImpactFeedbackGenerator(style: .medium)
            gen.prepare()
            gen.impactOccurred()
        case "success":
            let gen = UINotificationFeedbackGenerator()
            gen.prepare()
            gen.notificationOccurred(.success)
        case "warning":
            let gen = UINotificationFeedbackGenerator()
            gen.prepare()
            gen.notificationOccurred(.warning)
        case "error":
            let gen = UINotificationFeedbackGenerator()
            gen.prepare()
            gen.notificationOccurred(.error)
        default:
            let gen = UIImpactFeedbackGenerator(style: .light)
            gen.prepare()
            gen.impactOccurred()
        }
    }

    // MARK: - Native Face ID / Touch ID (LocalAuthentication)
    private func handleNativeBiometric(body: [String: Any]) {
        guard let reqId = body["reqId"] as? String,
              let action = body["action"] as? String else { return }

        let context = LAContext()
        var authError: NSError?

        switch action {
        case "isSupported":
            let canBiometrics = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError)
            let canDeviceAuth = canBiometrics || context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
            let bioType: String
            switch context.biometryType {
            case .faceID:
                bioType = "faceID"
            case .touchID:
                bioType = "touchID"
            default:
                bioType = canDeviceAuth ? "faceID" : "none"
            }
            resolveNativeBiometric(reqId: reqId, payload: [
                "ok": true,
                "supported": canDeviceAuth,
                "biometryType": bioType,
            ])

        case "authenticate":
            let reason = (body["reason"] as? String) ?? "Mở khóa Coby Finance bằng Face ID"
            let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError)
                ? .deviceOwnerAuthenticationWithBiometrics
                : .deviceOwnerAuthentication

            guard context.canEvaluatePolicy(policy, error: &authError) else {
                resolveNativeBiometric(reqId: reqId, payload: [
                    "ok": false,
                    "error": "unsupported",
                ])
                return
            }

            context.localizedFallbackTitle = "Dùng mã PIN"
            context.evaluatePolicy(policy, localizedReason: reason) { [weak self] success, evalError in
                if success {
                    self?.resolveNativeBiometric(reqId: reqId, payload: ["ok": true])
                } else {
                    let laCode = (evalError as? LAError)?.code
                    let errKey = (laCode == .userCancel || laCode == .systemCancel || laCode == .appCancel)
                        ? "cancelled"
                        : "failed"
                    self?.resolveNativeBiometric(reqId: reqId, payload: [
                        "ok": false,
                        "error": errKey,
                    ])
                }
            }

        default:
            resolveNativeBiometric(reqId: reqId, payload: ["ok": false, "error": "unknown_action"])
        }
    }

    private func resolveNativeBiometric(reqId: String, payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else { return }
            let js = "window.__cobyNativeBioResolve && window.__cobyNativeBioResolve['\(reqId)'] && window.__cobyNativeBioResolve['\(reqId)'](\(json));"
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    // MARK: - Native Local Notifications (UNUserNotificationCenter)
    private func handleNativeNotify(body: [String: Any]) {
        guard let reqId = body["reqId"] as? String,
              let action = body["action"] as? String else { return }

        let center = UNUserNotificationCenter.current()
        let lang = (body["lang"] as? String) ?? "vi"

        switch action {
        case "status":
            center.getNotificationSettings { [weak self] settings in
                center.getPendingNotificationRequests { requests in
                    let perm = self?.mapAuthStatus(settings.authorizationStatus) ?? "default"
                    let daily = requests.first(where: { $0.identifier == self?.dailyReminderId })
                    var hour = 20
                    if let calTrigger = daily?.trigger as? UNCalendarNotificationTrigger,
                       let h = calTrigger.dateComponents.hour {
                        hour = h
                    }
                    self?.resolveNativeNotify(reqId: reqId, payload: [
                        "ok": true,
                        "permission": perm,
                        "subscribed": daily != nil && perm == "granted",
                        "hour": hour,
                    ])
                }
            }

        case "enable":
            let hour = (body["hour"] as? Int) ?? 20
            center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
                guard let self = self else { return }
                if !granted {
                    self.resolveNativeNotify(reqId: reqId, payload: [
                        "ok": false,
                        "permission": "denied",
                        "subscribed": false,
                        "error": error?.localizedDescription ?? "Quyền thông báo chưa được cấp trên iPhone.",
                    ])
                    return
                }

                center.removePendingNotificationRequests(withIdentifiers: [self.dailyReminderId])
                let content = UNMutableNotificationContent()
                content.title = lang == "en" ? "Coby Finance Reminder" : "Nhắc ghi sổ Coby Finance"
                content.body = lang == "en"
                    ? "Don't forget to log today's expenses and check your safe daily budget!"
                    : "Đừng quên ghi lại chi tiêu hôm nay để mèo Coby cập nhật hạn mức an toàn nhé!"
                content.sound = .default

                var dateComponents = DateComponents()
                dateComponents.hour = max(0, min(23, hour))
                dateComponents.minute = 0

                let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                let request = UNNotificationRequest(
                    identifier: self.dailyReminderId,
                    content: content,
                    trigger: trigger
                )
                center.add(request) { addError in
                    if let addError = addError {
                        self.resolveNativeNotify(reqId: reqId, payload: [
                            "ok": false,
                            "permission": "granted",
                            "subscribed": false,
                            "error": addError.localizedDescription,
                        ])
                    } else {
                        self.resolveNativeNotify(reqId: reqId, payload: [
                            "ok": true,
                            "permission": "granted",
                            "subscribed": true,
                            "hour": hour,
                        ])
                    }
                }
            }

        case "disable":
            center.removePendingNotificationRequests(withIdentifiers: [dailyReminderId])
            resolveNativeNotify(reqId: reqId, payload: [
                "ok": true,
                "subscribed": false,
            ])

        case "test":
            center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
                guard let self = self else { return }
                if !granted {
                    self.resolveNativeNotify(reqId: reqId, payload: [
                        "ok": false,
                        "permission": "denied",
                        "error": "Hãy bật quyền Thông báo cho Coby Finance trong Cài đặt iPhone.",
                    ])
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = "Coby Finance"
                content.body = lang == "en"
                    ? "Native iOS notifications are working great!"
                    : "Thông báo iOS trên Coby Finance đã hoạt động!"
                content.sound = .default

                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
                let request = UNNotificationRequest(
                    identifier: "coby_test_\(UUID().uuidString)",
                    content: content,
                    trigger: trigger
                )
                center.add(request) { addError in
                    self.resolveNativeNotify(reqId: reqId, payload: [
                        "ok": addError == nil,
                        "permission": "granted",
                        "error": addError?.localizedDescription ?? "",
                    ])
                }
            }

        default:
            resolveNativeNotify(reqId: reqId, payload: ["ok": false, "error": "Unknown action"])
        }
    }

    private func mapAuthStatus(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return "granted"
        case .denied:
            return "denied"
        default:
            return "default"
        }
    }

    private func resolveNativeNotify(reqId: String, payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else { return }
            let js = "window.__cobyNativeNotifyResolve && window.__cobyNativeNotifyResolve['\(reqId)'] && window.__cobyNativeNotifyResolve['\(reqId)'](\(json));"
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func isAllowedInAppHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if let baseHost = baseURL.host?.lowercased(), lower == baseHost || lower.hasSuffix(".\(baseHost)") {
            return true
        }
        return lower.hasSuffix(".supabase.co")
            || lower == "accounts.google.com"
            || lower == "appleid.apple.com"
    }

    private func openExternally(_ url: URL) {
        if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            let safari = SFSafariViewController(url: url)
            present(safari, animated: true)
        } else if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - UIScrollViewDelegate (Hard-lock zoom to 1.0 like a native iOS app)
extension WebViewController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        nil
    }
}

// MARK: - WKScriptMessageHandler
extension WebViewController: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        switch message.name {
        case "cobyReady":
            DispatchQueue.main.async { [weak self] in
                self?.hasFinishedInitialLoad = true
                self?.errorOverlay.isHidden = true
                self?.hideSplash()
            }
        case "cobyTheme":
            guard let body = message.body as? [String: Any] else { return }
            if let privacyBlur = body["privacyBlur"] as? Bool {
                UserDefaults.standard.set(privacyBlur, forKey: "coby_privacy_blur")
            }
            if let dark = body["dark"] as? Bool {
                DispatchQueue.main.async { [weak self] in
                    self?.applyTheme(isDark: dark)
                }
            }
        case "cobyHaptic":
            let kind = (message.body as? [String: Any])?["kind"] as? String ?? "light"
            DispatchQueue.main.async { [weak self] in
                self?.triggerNativeHaptic(kind: kind)
            }
        case "cobyNotify":
            guard let body = message.body as? [String: Any] else { return }
            handleNativeNotify(body: body)
        case "cobyBiometric":
            guard let body = message.body as? [String: Any] else { return }
            handleNativeBiometric(body: body)
        default:
            break
        }
    }
}

// MARK: - WKNavigationDelegate
extension WebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }

        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
            return
        }

        if scheme != "http" && scheme != "https" {
            openExternally(url)
            decisionHandler(.cancel)
            return
        }

        if let host = url.host, isAllowedInAppHost(host) {
            decisionHandler(.allow)
            return
        }

        if navigationAction.navigationType == .linkActivated {
            openExternally(url)
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Fast reveal once initial HTML commits (prevents waiting on slow external fonts)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.errorOverlay.isHidden else { return }
            self.hideSplash()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasFinishedInitialLoad = true
        errorOverlay.isHidden = true
        hideSplash()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        if !hasFinishedInitialLoad {
            errorDetailLabel.text = error.localizedDescription
            errorOverlay.isHidden = false
            hideSplash()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        if !hasFinishedInitialLoad {
            errorDetailLabel.text = error.localizedDescription
            errorOverlay.isHidden = false
            hideSplash()
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - WKDownloadDelegate (Native Share Sheet for CSV/JSON/ICS exports)
extension WebViewController: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let tempDir = FileManager.default.temporaryDirectory
        let safeName = suggestedFilename.isEmpty ? "coby-export.dat" : suggestedFilename
        let dest = tempDir.appendingPathComponent(safeName)
        try? FileManager.default.removeItem(at: dest)
        downloadDestinationURL = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let fileURL = downloadDestinationURL else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = self.view
                popover.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1, height: 1)
            }
            self.present(activity, animated: true)
        }
    }
}

// MARK: - WKUIDelegate
extension WebViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if let host = url.host, isAllowedInAppHost(host) {
                webView.load(navigationAction.request)
            } else {
                openExternally(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: "Coby Finance", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: "Coby Finance", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Đồng ý", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: "Coby Finance", message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
