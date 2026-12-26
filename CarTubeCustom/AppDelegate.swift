import UIKit
import CarPlay
import WebKit
import AVFoundation
import CoreLocation
import SafariServices
import MapKit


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
        w.rootViewController = MainCarPlayViewController(isCarPlay: false)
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
        w.rootViewController = MainCarPlayViewController(isCarPlay: true)
        w.isUserInteractionEnabled = true
        w.rootViewController?.view.isUserInteractionEnabled = true
        w.makeKeyAndVisible()
        window = w
    }
}

struct Place: Decodable { let display_name: String; let lat: String; let lon: String }
final class MainCarPlayViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, MKMapViewDelegate {
    private var webView: WKWebView!
    private let keyboardBar = UIStackView()
    private var arabic = true
    private var searchText = ""
    private let searchLabel = UILabel()
    private let isCarPlay: Bool
    private let toolbar = UIStackView()
    private var mapView: MKMapView!
    private var mapWidth: NSLayoutConstraint!
    private var webLeadingFull: NSLayoutConstraint!
    private var webLeadingSplit: NSLayoutConstraint!
    private var mapSwapped = false
    private let locationManager = CLLocationManager()
    private let mapBanner = UILabel()
    private var mapControls: UIStackView!
    init(isCarPlay: Bool) { self.isCarPlay = isCarPlay; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        if isCarPlay { config.defaultWebpagePreferences.preferredContentMode = .mobile }
        let script = WKUserScript(source: "setInterval(function(){var b=document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button');if(b)b.click();var a=document.querySelector('.ad-showing video');if(a){a.muted=true;a.playbackRate=16;}},500);", injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        if isCarPlay { config.userContentController.addUserScript(script) }
        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = true
        webView.backgroundColor = .white; webView.isOpaque = true; webView.overrideUserInterfaceStyle = .light
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(webView)
        webLeadingFull = webView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        NSLayoutConstraint.activate([webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 44), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor), webLeadingFull, webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        setupMap(); setupScrollButtons()
        if !isCarPlay { locationManager.requestWhenInUseAuthorization(); locationManager.startUpdatingLocation() }
        DebugLogger.log("loading youtube")
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!))
        setupKeyboard(); setupLogsButton(); if ProcessInfo.processInfo.arguments.contains("-showMap") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.toggleMap() } }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web fail \(error)") }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web provisional fail \(error)") }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { DebugLogger.log("web finished \(webView.url?.absoluteString ?? "")") }
    private func makeButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system); b.setTitle(title, for: .normal); b.setTitleColor(.white, for: .normal); b.backgroundColor = UIColor(white: 0.15, alpha: 1); b.layer.cornerRadius = 8; b.titleLabel?.adjustsFontSizeToFitWidth = true; b.titleLabel?.minimumScaleFactor = 0.6
        b.addAction(UIAction { _ in action() }, for: .touchUpInside); return b
    }
    private func setupLogsButton() {
        toolbar.axis = .horizontal; toolbar.spacing = 4; toolbar.distribution = .fillEqually; toolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)
        NSLayoutConstraint.activate([toolbar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4), toolbar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8), toolbar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8), toolbar.heightAnchor.constraint(equalToConstant: 36)])
        toolbar.addArrangedSubview(makeButton("Search") { [weak self] in self?.keyboardBar.isHidden.toggle(); self?.searchLabel.isHidden = self?.keyboardBar.isHidden ?? true; if let kb = self?.keyboardBar { self?.view.bringSubviewToFront(kb) } })
        toolbar.addArrangedSubview(makeButton("Home") { [weak self] in self?.webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!)) })
        if isCarPlay { let mapBtn = makeButton("Map") { [weak self] in self?.toggleMap() }; mapBtn.backgroundColor = .systemGreen; toolbar.addArrangedSubview(mapBtn); toolbar.addArrangedSubview(makeButton("Full") { [weak self] in self?.webView.evaluateJavaScript("var v=document.querySelector('video');if(v){v.play();if(v.webkitEnterFullscreen)v.webkitEnterFullscreen();else if(v.requestFullscreen)v.requestFullscreen();}", completionHandler: nil) }) }
        if isCarPlay {
            toolbar.addArrangedSubview(makeButton("Back") { [weak self] in self?.webView.goBack() })
            toolbar.addArrangedSubview(makeButton("Reload") { [weak self] in self?.webView.reload() })
            toolbar.addArrangedSubview(makeButton("Prev") { [weak self] in self?.webView.evaluateJavaScript("history.back()", completionHandler: nil) })
            toolbar.addArrangedSubview(makeButton("Next") { [weak self] in self?.webView.evaluateJavaScript("var links=[].slice.call(document.querySelectorAll('a[href*=watch]')); if(links.length>1)links[1].click(); else if(links.length)links[0].click();", completionHandler: nil) })
            toolbar.addArrangedSubview(makeButton("AddFav") { [weak self] in self?.addFavorite() })
            toolbar.addArrangedSubview(makeButton("Favs") { [weak self] in self?.showFavorites(delete: false) })
            toolbar.addArrangedSubview(makeButton("DelFav") { [weak self] in self?.showFavorites(delete: true) })
        } else {
            toolbar.addArrangedSubview(makeButton("SignIn") { [weak self] in self?.webView.load(URLRequest(url: URL(string: "https://www.youtube.com/account")!)) })
            toolbar.addArrangedSubview(makeButton("Logs") { [weak self] in self?.showLogs() })
        }
        searchLabel.textColor = .white; searchLabel.backgroundColor = UIColor(white: 0.15, alpha: 1); searchLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchLabel)
        NSLayoutConstraint.activate([searchLabel.bottomAnchor.constraint(equalTo: keyboardBar.topAnchor, constant: -8), searchLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), searchLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16), searchLabel.heightAnchor.constraint(equalToConstant: 32)])
    }
    private func setupMap() {
        mapView = MKMapView(frame: .zero)
        mapView.translatesAutoresizingMaskIntoConstraints = false; mapView.delegate = self; mapView.isHidden = true; mapView.showsUserLocation = true; mapView.userTrackingMode = .none; mapView.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 24.7136, longitude: 46.6753), latitudinalMeters: 5000, longitudinalMeters: 5000), animated: false); mapView.overrideUserInterfaceStyle = .light; mapView.mapType = .standard
        view.addSubview(mapView)
        mapWidth = mapView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.30)
        webLeadingSplit = webView.leadingAnchor.constraint(equalTo: mapView.trailingAnchor)
        NSLayoutConstraint.activate([mapView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 44), mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor), mapView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), mapWidth])
        mapBanner.text = "فعّل الموقع من الآيفون"; mapBanner.textColor = .white; mapBanner.backgroundColor = UIColor.black.withAlphaComponent(0.7); mapBanner.textAlignment = .center; mapBanner.isUserInteractionEnabled = false; mapBanner.isHidden = true; mapBanner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapBanner)
        NSLayoutConstraint.activate([mapBanner.topAnchor.constraint(equalTo: mapView.topAnchor), mapBanner.leadingAnchor.constraint(equalTo: mapView.leadingAnchor), mapBanner.trailingAnchor.constraint(equalTo: mapView.trailingAnchor), mapBanner.heightAnchor.constraint(equalToConstant: 28)])
        mapControls = UIStackView(); mapControls.axis = .horizontal; mapControls.spacing = 4; mapControls.isHidden = true; mapControls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapControls)
        NSLayoutConstraint.activate([mapControls.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8), mapControls.leadingAnchor.constraint(equalTo: mapView.leadingAnchor, constant: 8)])
        mapControls.addArrangedSubview(makeButton("Dest") { [weak self] in self?.keyboardBar.isHidden = false; self?.searchLabel.isHidden = false; if let kb = self?.keyboardBar { self?.view.bringSubviewToFront(kb) } })
        mapControls.addArrangedSubview(makeButton("Swap") { [weak self] in self?.swapMap() })
        mapControls.addArrangedSubview(makeButton("Close") { [weak self] in self?.toggleMap() })
    }
    private func setupScrollButtons() {
        let up = makeButton("^") { [weak self] in self?.webView.scrollView.setContentOffset(CGPoint(x: 0, y: max(0, (self?.webView.scrollView.contentOffset.y ?? 0) - 300)), animated: true) }
        let down = makeButton("v") { [weak self] in self?.webView.scrollView.setContentOffset(CGPoint(x: 0, y: (self?.webView.scrollView.contentOffset.y ?? 0) + 300), animated: true) }
        for (b, c) in [(up, -70.0), (down, -20.0)] { b.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(b); NSLayoutConstraint.activate([b.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8), b.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: c), b.widthAnchor.constraint(equalToConstant: 36), b.heightAnchor.constraint(equalToConstant: 36)]) }
    }
    private func toggleMap() {
        let show = mapView.isHidden
        mapView.isHidden = !show; mapControls.isHidden = !show
        webLeadingFull.isActive = !show; webLeadingSplit.isActive = show
        mapBanner.isHidden = !(show && locationManager.authorizationStatus != .authorizedWhenInUse && locationManager.authorizationStatus != .authorizedAlways)
        if show { locationManager.startUpdatingLocation(); if let c = locationManager.location?.coordinate { mapView.setRegion(MKCoordinateRegion(center: c, latitudinalMeters: 2000, longitudinalMeters: 2000), animated: false); mapView.userTrackingMode = .followWithHeading }; view.bringSubviewToFront(mapControls); view.bringSubviewToFront(mapBanner) }
        view.layoutIfNeeded()
    }
    private func swapMap() {
        mapSwapped.toggle(); mapWidth.isActive = false
        mapWidth = mapView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: mapSwapped ? 0.55 : 0.30); mapWidth.isActive = true; view.layoutIfNeeded()
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let scheme = navigationAction.request.url?.scheme, scheme != "http", scheme != "https", scheme != "about" { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.grant) }
    private func addFavorite() {
        guard let u = webView.url?.absoluteString else { return }
        var favs = UserDefaults.standard.stringArray(forKey: "favs") ?? []
        if !favs.contains(where: { ($0.components(separatedBy: "|").last ?? $0) == u }) { favs.append((webView.title ?? "Video") + "|" + u); UserDefaults.standard.set(favs, forKey: "favs") }
        showFavorites(delete: false)
    }
    private func showFavorites(delete: Bool) {
        var favs = UserDefaults.standard.stringArray(forKey: "favs") ?? []
        let alert = UIAlertController(title: delete ? "Delete Favorite" : "Favorites", message: favs.isEmpty ? "Empty" : nil, preferredStyle: .alert)
        for f in favs {
            alert.addAction(UIAlertAction(title: f.components(separatedBy: "|").first ?? f, style: delete ? .destructive : .default) { [weak self] _ in
                if delete { favs.removeAll { $0 == f }; UserDefaults.standard.set(favs, forKey: "favs") }
                else if let url = URL(string: f.components(separatedBy: "|").last ?? f) { self?.webView.load(URLRequest(url: url)) }
            })
        }
        alert.addAction(UIAlertAction(title: "Close", style: .cancel)); present(alert, animated: true)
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
        if !mapView.isHidden { routeTo(searchText); keyboardBar.isHidden = true; searchLabel.isHidden = true; return }
        let q = searchText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com/results?search_query=\(q)")!))
        keyboardBar.isHidden = true
        searchLabel.isHidden = true
    }
    private func routeTo(_ query: String) {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "https://nominatim.openstreetmap.org/search?format=json&limit=5&countrycodes=sa&q=\(q)") else { return }
        var req = URLRequest(url: url); req.setValue("CarTubeCustom/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self, let data = data else { return }
            guard let places = try? JSONDecoder().decode([Place].self, from: data), !places.isEmpty else { return }
            DispatchQueue.main.async {
                let alert = UIAlertController(title: "اختر الوجهة", message: nil, preferredStyle: .alert)
                for place in places { alert.addAction(UIAlertAction(title: String(place.display_name.prefix(60)), style: .default) { _ in
                    self.fetchRoute(to: CLLocationCoordinate2D(latitude: Double(place.lat) ?? 0, longitude: Double(place.lon) ?? 0))
                }) }
                alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
                self.present(alert, animated: true)
            }
        }.resume()
    }
    private func fetchRoute(to dest: CLLocationCoordinate2D) {
        guard let start = locationManager.location?.coordinate else { DispatchQueue.main.async { self.mapBanner.text = "بانتظار موقع GPS"; self.mapBanner.isHidden = false }; return }
        guard let url = URL(string: "https://router.project-osrm.org/route/v1/driving/\(start.longitude),\(start.latitude);\(dest.longitude),\(dest.latitude)?overview=full&geometries=geojson") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let routes = obj["routes"] as? [[String: Any]], let route = routes.first,
                  let geom = route["geometry"] as? [String: Any], let coords = geom["coordinates"] as? [[Double]] else { return }
            let pts = coords.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
            let dist = (route["distance"] as? Double ?? 0) / 1000; let mins = Int((route["duration"] as? Double ?? 0) / 60)
            DispatchQueue.main.async {
                self.mapView.removeOverlays(self.mapView.overlays)
                self.mapView.addOverlay(MKPolyline(coordinates: pts, count: pts.count))
                self.mapBanner.text = String(format: "%.1f كم • %d دقيقة", dist, mins); self.mapBanner.isHidden = false
                self.view.bringSubviewToFront(self.mapBanner)
            }
        }.resume()
    }
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        let r = MKPolylineRenderer(overlay: overlay); r.strokeColor = .systemBlue; r.lineWidth = 5; return r
    }
    private func typeJS(_ js: String) { webView.evaluateJavaScript(js, completionHandler: nil) }
}

final class SignInViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .white
        let config = WKWebViewConfiguration(); config.websiteDataStore = .default(); config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(webView)
        let close = UIButton(type: .system); close.setTitle("Close", for: .normal); close.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(close)
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        NSLayoutConstraint.activate([close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8), close.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16), webView.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 8), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor), webView.leadingAnchor.constraint(equalTo: view.leadingAnchor), webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        webView.load(URLRequest(url: URL(string: "https://www.youtube.com/account")!))
    }
}
