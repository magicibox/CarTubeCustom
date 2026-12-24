import UIKit
import CarPlay
import WebKit
import AVFoundation


enum DebugLogger {
    static let key = "debug_log"
    static func log(_ message: String) {
        let line = "[\(Date())] \(message)"
        var existing = UserDefaults.standard.string(forKey: key) ?? ""
        existing += line + "\n"
        if existing.count > 20000 { existing = String(existing.suffix(20000)) }
        UserDefaults.standard.set(existing, forKey: key)
    }
    static func install() {
        NSSetUncaughtExceptionHandler { ex in
            DebugLogger.log("EXCEPTION: \(ex.name.rawValue) \(ex.reason ?? "") \(ex.callStackSymbols.joined(separator: " | "))")
        }
        signal(SIGABRT, SIG_DFL)
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        DebugLogger.install(); DebugLogger.log("didFinishLaunching")
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        DebugLogger.install(); DebugLogger.log("didFinishLaunching")
        try? AVAudioSession.sharedInstance().setActive(true)
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        UISceneConfiguration(name: connectingSceneSession.configuration.name, sessionRole: connectingSceneSession.role)
    }
}

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        DebugLogger.log("phone scene willConnect")
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.rootViewController = MainCarPlayViewController()
        w.makeKeyAndVisible()
        window = w
    }
}

final class CarPlaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        DebugLogger.log("carplay window scene willConnect")
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.rootViewController = MainCarPlayViewController()
        w.isUserInteractionEnabled = true
        w.rootViewController?.view.isUserInteractionEnabled = true
        w.makeKeyAndVisible()
        window = w
    }
}

final class MainCarPlayViewController: UIViewController, WKNavigationDelegate {
    private var webView: WKWebView!
    private let keyboardBar = UIStackView()
    private var arabic = true
    private var searchText = ""
    private let searchLabel = UILabel()
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); if view.window?.windowScene?.session.role.rawValue.contains("CarPlay") == true { view.subviews.forEach { if ["Logs","SignIn"].contains(($0 as? UIButton)?.title(for: .normal) ?? "") { $0.isHidden = true } } } }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        let script = WKUserScript(source: "setInterval(function(){var b=document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button');if(b)b.click();var a=document.querySelector('.ad-showing video');if(a){a.muted=true;a.playbackRate=16;}},500); var m=document.createElement('meta');m.name='viewport';m.content='width=device-width,initial-scale=1';document.head.appendChild(m);", injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = true
        webView.backgroundColor = .white
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        view.addSubview(webView)
        NSLayoutConstraint.activate([webView.topAnchor.constraint(equalTo: view.topAnchor), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor), webView.leadingAnchor.constraint(equalTo: view.leadingAnchor), webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        DebugLogger.log("loading youtube")
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!))
        setupKeyboard(); setupLogsButton()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web fail \(error)") }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web provisional fail \(error)") }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { DebugLogger.log("web finished \(webView.url?.absoluteString ?? "")") }
    private func setupLogsButton() {
        let b = UIButton(type: .system)
        b.setTitle("Logs", for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.backgroundColor = UIColor(white: 0.15, alpha: 1)
        b.layer.cornerRadius = 8
        b.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(b)
        NSLayoutConstraint.activate([b.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8), b.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16), b.heightAnchor.constraint(equalToConstant: 36)])
        b.addAction(UIAction { [weak self] _ in self?.showLogs() }, for: .touchUpInside)
        let signBtn = UIButton(type: .system); signBtn.setTitle("SignIn", for: .normal); signBtn.setTitleColor(.white, for: .normal); signBtn.backgroundColor = UIColor(white: 0.15, alpha: 1); signBtn.layer.cornerRadius = 8; signBtn.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(signBtn); NSLayoutConstraint.activate([signBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 44), signBtn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), signBtn.heightAnchor.constraint(equalToConstant: 28)]); signBtn.addAction(UIAction { [weak self] _ in self?.webView.load(URLRequest(url: URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://m.youtube.com/")!)) }, for: .touchUpInside)
        let searchBtn = UIButton(type: .system)
        searchBtn.setTitle("Search", for: .normal); searchBtn.setTitleColor(.white, for: .normal); searchBtn.backgroundColor = UIColor(white: 0.15, alpha: 1); searchBtn.layer.cornerRadius = 8
        searchBtn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBtn)
        NSLayoutConstraint.activate([searchBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4), searchBtn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), searchBtn.heightAnchor.constraint(equalToConstant: 28)])
        searchBtn.addAction(UIAction { [weak self] _ in self?.keyboardBar.isHidden.toggle(); self?.searchLabel.isHidden = self?.keyboardBar.isHidden ?? true; if let kb = self?.keyboardBar { self?.view.bringSubviewToFront(kb) } }, for: .touchUpInside)
        for (title, action) in [("Home", 0), ("Back", 1), ("Reload", 2), ("Prev", 3), ("Next", 4), ("AddFav", 5), ("Favs", 6), ("DelFav", 7)] {
            let btn = UIButton(type: .system); btn.setTitle(title, for: .normal); btn.setTitleColor(.white, for: .normal); btn.backgroundColor = UIColor(white: 0.15, alpha: 1); btn.layer.cornerRadius = 8; btn.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(btn)
            NSLayoutConstraint.activate([btn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4), btn.heightAnchor.constraint(equalToConstant: 28)])
            if action == 0 { btn.leadingAnchor.constraint(equalTo: searchBtn.trailingAnchor, constant: 8).isActive = true; btn.addAction(UIAction { [weak self] _ in self?.webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!)) }, for: .touchUpInside) }
            if action == 1 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 190).isActive = true; btn.addAction(UIAction { [weak self] _ in self?.webView.goBack() }, for: .touchUpInside) }
            if action == 2 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 260).isActive = true; btn.addAction(UIAction { [weak self] _ in self?.webView.reload() }, for: .touchUpInside) }
            if action == 3 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 330).isActive = true; btn.addAction(UIAction { [weak self] _ in self?.webView.evaluateJavaScript("history.back()", completionHandler: nil) }, for: .touchUpInside) }
            if action == 4 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 400).isActive = true; btn.addAction(UIAction { [weak self] _ in self?.webView.evaluateJavaScript("var links=[].slice.call(document.querySelectorAll('a[href*=watch]')); if(links.length>1)links[1].click(); else if(links.length)links[0].click();", completionHandler: nil) }, for: .touchUpInside) }
            if action == 7 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 600).isActive = true; btn.addAction(UIAction { [weak self] _ in var favs = UserDefaults.standard.stringArray(forKey: "favs") ?? []; let alert = UIAlertController(title: "Delete Favorite", message: nil, preferredStyle: .alert); for f in favs { alert.addAction(UIAlertAction(title: f.components(separatedBy: "|").first ?? f, style: .destructive) { _ in favs.removeAll { $0 == f }; UserDefaults.standard.set(favs, forKey: "favs") }) }; alert.addAction(UIAlertAction(title: "Close", style: .cancel)); self?.present(alert, animated: true) }, for: .touchUpInside) }
            if action == 6 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 530).isActive = true; btn.addAction(UIAction { [weak self] _ in let favs = UserDefaults.standard.stringArray(forKey: "favs") ?? []; let alert = UIAlertController(title: "Favorites", message: favs.isEmpty ? "Empty" : nil, preferredStyle: .alert); for f in favs { alert.addAction(UIAlertAction(title: f.components(separatedBy: "|").first ?? f, style: .default) { _ in if let url = URL(string: f.components(separatedBy: "|").last ?? f) { self?.webView.load(URLRequest(url: url)) } }) }; alert.addAction(UIAlertAction(title: "Close", style: .cancel)); self?.present(alert, animated: true) }, for: .touchUpInside) }
            if action == 5 { btn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 460).isActive = true; btn.addAction(UIAction { [weak self] _ in if let u = self?.webView.url?.absoluteString { var favs = UserDefaults.standard.stringArray(forKey: "favs") ?? []; if !favs.contains(u) { favs.append((self?.webView.title ?? "Video") + "|" + u); UserDefaults.standard.set(favs, forKey: "favs") }; let alert = UIAlertController(title: "Favorites", message: favs.joined(separator: "\n"), preferredStyle: .alert); alert.addAction(UIAlertAction(title: "Open Last", style: .default) { _ in if let last = favs.last, let url = URL(string: last) { self?.webView.load(URLRequest(url: url)) } }); alert.addAction(UIAlertAction(title: "Close", style: .cancel)); self?.present(alert, animated: true) } }, for: .touchUpInside) }
        }
        searchLabel.textColor = .white; searchLabel.backgroundColor = UIColor(white: 0.15, alpha: 1); searchLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchLabel)
        NSLayoutConstraint.activate([searchLabel.bottomAnchor.constraint(equalTo: keyboardBar.topAnchor, constant: -8), searchLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), searchLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16), searchLabel.heightAnchor.constraint(equalToConstant: 32)])
    }
    private func showLogs() {
        let text = UserDefaults.standard.string(forKey: DebugLogger.key) ?? "No log"
        let alert = UIAlertController(title: "Logs", message: String(text.suffix(3000)), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Copy", style: .default) { _ in UIPasteboard.general.string = text })
        alert.addAction(UIAlertAction(title: "Clear", style: .destructive) { _ in UserDefaults.standard.removeObject(forKey: DebugLogger.key) })
        alert.addAction(UIAlertAction(title: "Close", style: .cancel))
        present(alert, animated: true)
    }
    private func setupKeyboard() {
        keyboardBar.axis = .vertical
        keyboardBar.semanticContentAttribute = .forceLeftToRight
        keyboardBar.isHidden = true
        searchLabel.isHidden = true
        keyboardBar.spacing = 4
        keyboardBar.backgroundColor = UIColor.black.withAlphaComponent(0.85)
        keyboardBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboardBar)
        NSLayoutConstraint.activate([
            keyboardBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            keyboardBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            keyboardBar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8)
        ])
        rebuildKeys()
    }
    private func rebuildKeys() {
        keyboardBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rows = arabic ? ["ضصثقفغعهخحجد", "شسيبلاتنمكط", "ئءؤرلاىةوزظ"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        for row in rows {
            let stack = UIStackView(); stack.semanticContentAttribute = .forceLeftToRight; stack.axis = .horizontal; stack.spacing = 4; stack.distribution = .fillEqually
            for ch in row { stack.addArrangedSubview(keyButton(String(ch))) }
            keyboardBar.addArrangedSubview(stack)
        }
        let bottom = UIStackView(); bottom.axis = .horizontal; bottom.spacing = 4; bottom.distribution = .fillEqually
        bottom.addArrangedSubview(actionButton(arabic ? "EN" : "AR") { [weak self] in self?.arabic.toggle(); self?.rebuildKeys() })
        bottom.addArrangedSubview(actionButton("⌫") { [weak self] in self?.searchText = String((self?.searchText ?? "").dropLast()); self?.searchLabel.text = self?.searchText })
        bottom.addArrangedSubview(actionButton("Space") { [weak self] in self?.typeText(" ") })
        bottom.addArrangedSubview(actionButton("Search") { [weak self] in self?.doSearch() })
        keyboardBar.addArrangedSubview(bottom)
    }
    private func keyButton(_ title: String) -> UIButton { actionButton(title) { [weak self] in self?.typeText(title) } }
    private func actionButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.backgroundColor = UIColor(white: 0.15, alpha: 1)
        b.layer.cornerRadius = 6
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }
    private func typeText(_ text: String) {
        searchText += text
        searchLabel.text = searchText
    }
    private func doSearch() {
        let q = searchText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com/results?search_query=\(q)")!))
        keyboardBar.isHidden = true
        searchLabel.isHidden = true
    }
    private func typeJS(_ js: String) { webView.evaluateJavaScript(js, completionHandler: nil) }
}
