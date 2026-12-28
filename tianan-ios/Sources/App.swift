import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = ReaderController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

private final class Receiver: NSObject, WKScriptMessageHandler {
    weak var owner: ReaderController?
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let owner = owner, owner.trusted(message.frameInfo),
              let data = message.body as? [String: Any] else { return }
        owner.handle(data)
    }
}

final class ReaderController: UIViewController, WKUIDelegate, WKNavigationDelegate {
    private let network = Transport()
    private lazy var storage = Storage(scope: Storage.hash(Data((network.origin?.absoluteString ?? "offline").utf8)))
    private let entry = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web")
    private var web: WKWebView!
    private var dark = false
    private var started = false
    override var preferredStatusBarStyle: UIStatusBarStyle { dark ? .lightContent : .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let config = WKWebViewConfiguration()
        let receiver = Receiver()
        receiver.owner = self
        config.userContentController.add(receiver, name: "tianan")
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: .zero, configuration: config)
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        web.addInteraction(pencil)
        web.uiDelegate = self
        web.navigationDelegate = self
        web.allowsLinkPreview = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.keyboardDismissMode = .interactive
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: safe.topAnchor),
            web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        ])
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(goBack(_:)))
        edge.edges = .left
        web.addGestureRecognizer(edge)
        web.scrollView.panGestureRecognizer.require(toFail: edge)
        network.reply = { [weak self] id, status, text in
            DispatchQueue.main.async {
                self?.web.callAsyncJavaScript("receive(id, status, text)",
                    arguments: ["id": id, "status": status, "text": text],
                    in: nil, in: .page, completionHandler: nil)
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !started { loadPage() }
    }

    private func loadPage() {
        guard let entry = entry else {
            let label = UILabel(frame: view.bounds)
            label.textAlignment = .center
            label.text = "缺少应用资源，请重新安装题岸。"
            view.addSubview(label)
            return
        }
        started = true
        web.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadPage() }

    private func allowed(_ url: URL?) -> Bool {
        guard let url = url, url.isFileURL, let entry = entry else { return false }
        return url.standardizedFileURL.path == entry.standardizedFileURL.path
    }

    func trusted(_ frame: WKFrameInfo) -> Bool {
        frame.isMainFrame && allowed(frame.request.url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && allowed(action.request.url) ? .allow : .cancel)
    }

    // WebKit's prompt delegate returns local values synchronously without a visible dialog.
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        guard trusted(frame), prompt == "tianan.local", let raw = defaultText,
              let fields = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)),
              fields.count == 3 else { completionHandler(nil); return }
        completionHandler(storage.perform(fields[0], fields[1], fields[2]))
    }

    func handle(_ message: [String: Any]) {
        switch message["op"] as? String {
        case "exportPaper":
            if let markdown = message["markdown"] as? String { exportPaper(markdown) }
        case "request": network.send(message)
        case "cancel":
            if let id = message["id"] as? Int { network.cancel(id) }
        case "appearance":
            dark = message["dark"] as? Bool ?? false
            let color = dark ? UIColor(red: 16/255, green: 21/255, blue: 22/255, alpha: 1)
                             : UIColor(red: 249/255, green: 251/255, blue: 250/255, alpha: 1)
            view.backgroundColor = color
            web.scrollView.backgroundColor = color
            web.underPageBackgroundColor = color
            setNeedsStatusBarAppearanceUpdate()
        default: break
        }
    }

    @objc private func goBack(_ pan: UIScreenEdgePanGestureRecognizer) {
        if pan.state == .ended && pan.translation(in: web).x > 65 {
            web.evaluateJavaScript("if (typeof back === 'function') back()", completionHandler: nil)
        }
    }

    private func exportPaper(_ markdown: String) {
        guard presentedViewController == nil, markdown.utf8.count <= 1_048_576 else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("题岸试卷.md")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(markdown.utf8).write(to: file, options: [.atomic, .completeFileProtection])
            let panel = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            panel.popoverPresentationController?.sourceView = web
            panel.popoverPresentationController?.sourceRect = CGRect(x: web.bounds.midX, y: web.bounds.midY, width: 1, height: 1)
            panel.completionWithItemsHandler = { _, _, _, _ in
                try? FileManager.default.removeItem(at: folder)
            }
            present(panel, animated: true)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            web.evaluateJavaScript("toast('无法创建导出文件，请检查本机空间')")
        }
    }

    deinit { network.stop() }
}

extension ReaderController: UIPencilInteractionDelegate {
    private func pencilEvent(_ action: String) {
        guard presentedViewController == nil, allowed(web.url) else { return }
        web.callAsyncJavaScript("pencilGesture(action)", arguments: ["action": action],
                                in: nil, in: .page, completionHandler: nil)
    }

    // Fallback for iPadOS 17.0–17.4. Newer systems prefer didReceiveTap.
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        if UIPencilInteraction.preferredTapAction != .ignore { pencilEvent("tap") }
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        if UIPencilInteraction.preferredTapAction != .ignore { pencilEvent("tap") }
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended && UIPencilInteraction.preferredSqueezeAction != .ignore {
            pencilEvent("squeeze")
        }
    }
}
