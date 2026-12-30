import UIKit
import CarPlay
import WebKit
import AVFoundation
import AVKit
import CoreLocation
import SafariServices
import MapKit
import SwiftUI
import MediaPlayer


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
        w.rootViewController = UIHostingController(rootView: TabView {
            SettingsView().tabItem { Label("Websites", systemImage: "globe") }
            NavigationView { IPTVSettingsView() }.tabItem { Label("IPTV", systemImage: "tv") }
            YouTubeSignInView().tabItem { Label("YouTube", systemImage: "play.rectangle.fill") }
        })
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


final class TileMapView: UIView {
    var mapCenter = CLLocationCoordinate2D(latitude: 24.7136, longitude: 46.6753)
    var route: [CLLocationCoordinate2D] = []
    private var tiles: [String: UIImage] = [:]
    private let zoom = 14
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = UIColor(red: 0.93, green: 0.91, blue: 0.85, alpha: 1); contentMode = .redraw }
    required init?(coder: NSCoder) { fatalError() }
    func setCenter(_ c: CLLocationCoordinate2D) { mapCenter = c; loadTiles(); setNeedsDisplay() }
    override func layoutSubviews() { super.layoutSubviews(); loadTiles() }
    private func worldPoint(_ c: CLLocationCoordinate2D) -> CGPoint {
        let n = pow(2.0, Double(zoom)) * 256.0
        let x = (c.longitude + 180.0) / 360.0 * n
        let lat = c.latitude * Double.pi / 180.0
        let y = (1.0 - log(tan(lat) + 1.0 / cos(lat)) / Double.pi) / 2.0 * n
        return CGPoint(x: x, y: y)
    }
    private func loadTiles() {
        guard bounds.width > 0 else { return }
        let cp = worldPoint(mapCenter)
        let tx = Int(cp.x / 256), ty = Int(cp.y / 256)
        for dx in -2...2 { for dy in -3...3 {
            let x = tx + dx, y = ty + dy, key = "\(zoom)/\(x)/\(y)"
            if tiles[key] != nil { continue }
            tiles[key] = UIImage()
            guard let url = URL(string: "https://tile.openstreetmap.org/\(key).png") else { continue }
            var req = URLRequest(url: url); req.setValue("CarTubeCustom/1.0", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
                guard let data = data, let img = UIImage(data: data) else { return }
                DispatchQueue.main.async { self?.tiles[key] = img; self?.setNeedsDisplay() }
            }.resume()
        } }
    }
    override func draw(_ rect: CGRect) {
        let cp = worldPoint(mapCenter)
        let origin = CGPoint(x: bounds.midX - cp.x, y: bounds.midY - cp.y)
        for (key, img) in tiles where img.size.width > 0 {
            let parts = key.split(separator: "/").map { Int($0) ?? 0 }
            img.draw(in: CGRect(x: origin.x + CGFloat(parts[1] * 256), y: origin.y + CGFloat(parts[2] * 256), width: 256, height: 256))
        }
        if route.count > 1 {
            let path = UIBezierPath()
            for (i, c) in route.enumerated() { let wp = worldPoint(c); let pt = CGPoint(x: origin.x + wp.x, y: origin.y + wp.y); if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) } }
            UIColor.systemBlue.setStroke(); path.lineWidth = 5; path.stroke()
        }
        let dot = CGRect(x: bounds.midX - 9, y: bounds.midY - 9, width: 18, height: 18)
        UIColor.systemBlue.setFill(); UIBezierPath(ovalIn: dot).fill()
        UIColor.white.setStroke(); let ring = UIBezierPath(ovalIn: dot); ring.lineWidth = 3; ring.stroke()
    }
}

struct Place: Decodable { let display_name: String; let lat: String; let lon: String }
final class MainCarPlayViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, CLLocationManagerDelegate, MKLocalSearchCompleterDelegate {
    private var webView: WKWebView!
    private let keyboardBar = UIStackView()
    private var arabic = true
    private var searchText = ""
    private let searchLabel = UILabel()
    private let isCarPlay: Bool
    private let toolbar = UIStackView()
    private var mapView: TileMapView!
    private var mapWidth: NSLayoutConstraint!
    private var webLeadingFull: NSLayoutConstraint!
    private var webLeadingSplit: NSLayoutConstraint!
    private var mapSwapped = false
    private let locationManager = CLLocationManager()
    private let mapBanner = UILabel()
    private var mapControls: UIStackView!
    private let completer = MKLocalSearchCompleter()
    private var pendingQuery = ""
    private var completerHandled = false
    private var directResults: [(String, CLLocationCoordinate2D, Double)] = []
    private var routeDuration = 0.0
    private var routeDistance = 1.0
    private var routePoints: [CLLocationCoordinate2D] = []
    private var steps: [(CLLocationCoordinate2D, String, String)] = []
    private var lastDest: (String, CLLocationCoordinate2D)?
    private var routeTimer: Timer?
    init(isCarPlay: Bool) { self.isCarPlay = isCarPlay; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        if isCarPlay { config.defaultWebpagePreferences.preferredContentMode = .mobile }
        let script = WKUserScript(source: "setInterval(function(){var b=document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button');if(b)b.click();var a=document.querySelector('.ad-showing video');if(a){a.muted=true;a.playbackRate=16;}document.querySelectorAll('a,button,ytm-button-renderer').forEach(function(e){var t=(e.textContent||'').trim();if(t.includes('فتح تطبيق')||t.includes('Open app')){e.style.setProperty('display','none','important');}});document.querySelectorAll('video').forEach(function(v){if(v.paused)v.play().catch(function(){});});var pb=document.querySelector('.vjs-big-play-button,.plyr__control--overlaid,button[aria-label=Play],.play-button,.btn-play');if(pb)pb.click();if(document.activeElement&&(document.activeElement.tagName=='INPUT'||document.activeElement.tagName=='TEXTAREA')){window.webkit.messageHandlers.kb.postMessage('show');}},500);", injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.add(self, name: "kb")
        config.userContentController.addUserScript(script)
        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = true
        webView.backgroundColor = .white; webView.isOpaque = true; webView.overrideUserInterfaceStyle = .light
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(webView)
        webLeadingFull = webView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        NSLayoutConstraint.activate([webView.topAnchor.constraint(equalTo: view.topAnchor), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor), webLeadingFull, webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        setupMap(); locationManager.delegate = self; locationManager.desiredAccuracy = kCLLocationAccuracyBest
        if !isCarPlay { locationManager.requestWhenInUseAuthorization(); locationManager.startUpdatingLocation() }
        DebugLogger.log("loading youtube")
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!)); if isCarPlay { DispatchQueue.main.async { [weak self] in self?.showHome() } }
        setupKeyboard(); setupLogsButton(); if ProcessInfo.processInfo.arguments.contains("-showMap") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.toggleMap() } }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web fail \(error)") }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web provisional fail \(error)") }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DebugLogger.log("web finished \(webView.url?.absoluteString ?? "")")
        webView.evaluateJavaScript("document.querySelectorAll('a,button').forEach(function(e){if(e.textContent.includes('فتح تطبيق')||e.textContent.includes('Open app'))e.style.display='none';});", completionHandler: nil); if !mapView.isHidden { fillVideo() }
    }
    private func makeButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let icons = ["Search":"magnifyingglass","Home":"house.fill","Split":"rectangle.split.2x1.fill","Full":"arrow.up.left.and.arrow.down.right","Back":"chevron.backward","Reload":"arrow.clockwise","Prev":"backward.fill","Next":"forward.fill","AddFav":"star","Favs":"star.fill","DelFav":"trash","Dest":"mappin.and.ellipse","Swap":"arrow.left.arrow.right","Places":"bookmark.fill","Close":"xmark","FillSide":"rectangle.expand.vertical","SignIn":"person.crop.circle","Logs":"doc.text","Key":"key.fill","Web":"globe","Xtream":"tv.fill"]
        var cfg = UIButton.Configuration.filled(); cfg.baseBackgroundColor = UIColor(white: 0.45, alpha: 1); cfg.baseForegroundColor = .white; cfg.cornerStyle = .medium
        if let icon = icons[title] { cfg.image = UIImage(systemName: icon) } else { cfg.title = title }
        let b = UIButton(configuration: cfg); b.titleLabel?.adjustsFontSizeToFitWidth = true; b.titleLabel?.minimumScaleFactor = 0.6
        b.addAction(UIAction { _ in action() }, for: .touchUpInside); return b
    }
    private func setupLogsButton() {
        toolbar.axis = .horizontal; toolbar.spacing = 4; toolbar.distribution = .fillEqually; toolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)
        toolbar.backgroundColor = UIColor.black.withAlphaComponent(0.55); toolbar.layer.cornerRadius = 24; toolbar.isLayoutMarginsRelativeArrangement = true; toolbar.layoutMargins = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        NSLayoutConstraint.activate([toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10), toolbar.centerXAnchor.constraint(equalTo: view.centerXAnchor), toolbar.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.92), toolbar.heightAnchor.constraint(equalToConstant: 56)])
        toolbar.addArrangedSubview(makeButton("Search") { [weak self] in self?.keyboardBar.isHidden.toggle(); self?.searchLabel.isHidden = self?.keyboardBar.isHidden ?? true; if let kb = self?.keyboardBar { self?.view.bringSubviewToFront(kb) } })
        toolbar.addArrangedSubview(makeButton("Home") { [weak self] in self?.channelActive = false; self?.playerVC?.player?.pause(); self?.playerVC?.player?.replaceCurrentItem(with: nil); self?.channelBackBtn?.isHidden = true; self?.refreshBtn?.isHidden = true; self?.playerVC?.view.isHidden = true; self?.showHome() })
        if isCarPlay { toolbar.addArrangedSubview(makeButton("Web") { [weak self] in self?.showWebsites() }); toolbar.addArrangedSubview(makeButton("Xtream") { [weak self] in self?.showXtream() }) }
        if isCarPlay { let mapBtn = makeButton("Split") { [weak self] in self?.toggleSplit() }; mapBtn.backgroundColor = .darkGray; toolbar.addArrangedSubview(mapBtn); toolbar.addArrangedSubview(makeButton("Full") { [weak self] in if self?.mapView.isHidden == false { self?.fillVideo(); return }; self?.webView.evaluateJavaScript("var v=document.querySelector('video');if(v){v.play();if(v.webkitEnterFullscreen)v.webkitEnterFullscreen();else if(v.requestFullscreen)v.requestFullscreen();}", completionHandler: nil) }) }
        if isCarPlay {
            toolbar.addArrangedSubview(makeButton("Prev") { [weak self] in guard let self = self else { return }; if self.channelActive { self.showXtream() } else { self.webView.evaluateJavaScript("history.back()", completionHandler: nil) } })
            toolbar.addArrangedSubview(makeButton("Next") { [weak self] in self?.webView.evaluateJavaScript("var n=document.querySelector('.ytp-next-button');if(n)n.click();else{var links=[].slice.call(document.querySelectorAll('a[href*=watch]'));if(links.length)links[Math.floor(Math.random()*Math.min(5,links.length))].click();}", completionHandler: nil) })
            toolbar.addArrangedSubview(makeButton("Reload") { [weak self] in if let u = self?.lastXtreamURL { self?.playXtream(u) } else { self?.webView.reload() } })
            toolbar.addArrangedSubview(makeButton("Favs") { [weak self] in self?.showFavorites(delete: false) })
        } else {
            toolbar.addArrangedSubview(makeButton("SignIn") { [weak self] in
                guard let self = self else { return }
self.present(SignInViewController(), animated: true)
            })
            toolbar.addArrangedSubview(makeButton("Logs") { [weak self] in self?.showLogs() })
            toolbar.addArrangedSubview(makeButton("Key") { [weak self] in self?.showKeyPrompt() })
        }
        let handle = UIButton(type: .system); handle.setImage(UIImage(systemName: "ellipsis.circle.fill"), for: .normal); handle.tintColor = UIColor(white: 0.65, alpha: 1); handle.backgroundColor = UIColor.black.withAlphaComponent(0.45); handle.layer.cornerRadius = 22; handle.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(handle)
        NSLayoutConstraint.activate([handle.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12), handle.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12), handle.widthAnchor.constraint(equalToConstant: 44), handle.heightAnchor.constraint(equalToConstant: 44)])
        handle.addAction(UIAction { [weak self] _ in self?.showToolbar() }, for: .touchUpInside)
        showToolbar()
        searchLabel.textColor = .white; searchLabel.backgroundColor = UIColor(white: 0.15, alpha: 1); searchLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchLabel)
        NSLayoutConstraint.activate([searchLabel.bottomAnchor.constraint(equalTo: keyboardBar.topAnchor, constant: -8), searchLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), searchLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16), searchLabel.heightAnchor.constraint(equalToConstant: 32)])
    }
    private var toolbarTimer: Timer?
    private var channelActive = false
    private func showToolbar() {
        toolbar.isHidden = false
        UIView.animate(withDuration: 0.25) { self.toolbar.alpha = 1 }
        view.bringSubviewToFront(toolbar)
        toolbarTimer?.invalidate()
        toolbarTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            guard let self = self, !self.channelActive else { return }
            UIView.animate(withDuration: 0.35, animations: { self.toolbar.alpha = 0 }) { _ in self.toolbar.isHidden = true }
        }
    }
    private func setupMap() {
        mapView = TileMapView(frame: .zero)
        mapView.translatesAutoresizingMaskIntoConstraints = false; mapView.isHidden = true
        view.addSubview(mapView)
        mapWidth = mapView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.30)
        webLeadingSplit = webView.leadingAnchor.constraint(equalTo: mapView.trailingAnchor)
        NSLayoutConstraint.activate([mapView.topAnchor.constraint(equalTo: view.topAnchor), mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor), mapView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), mapWidth])
        mapBanner.text = "فعّل الموقع من الآيفون"; mapBanner.textColor = .white; mapBanner.backgroundColor = UIColor.black.withAlphaComponent(0.7); mapBanner.textAlignment = .center; mapBanner.numberOfLines = 2; mapBanner.font = .boldSystemFont(ofSize: 17); mapBanner.isUserInteractionEnabled = false; mapBanner.isHidden = true; mapBanner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapBanner)
        NSLayoutConstraint.activate([mapBanner.topAnchor.constraint(equalTo: mapView.topAnchor), mapBanner.leadingAnchor.constraint(equalTo: mapView.leadingAnchor), mapBanner.trailingAnchor.constraint(equalTo: mapView.trailingAnchor), mapBanner.heightAnchor.constraint(equalToConstant: 48)])
        mapControls = UIStackView(); mapControls.axis = .horizontal; mapControls.spacing = 4; mapControls.isHidden = true; mapControls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapControls)
        NSLayoutConstraint.activate([mapControls.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8), mapControls.leadingAnchor.constraint(equalTo: mapView.leadingAnchor, constant: 8)])
        mapControls.addArrangedSubview(makeButton("Dest") { [weak self] in self?.keyboardBar.isHidden = false; self?.searchLabel.isHidden = false; if let kb = self?.keyboardBar { self?.view.bringSubviewToFront(kb) } })
        mapControls.addArrangedSubview(makeButton("Swap") { [weak self] in self?.swapMap() })
        mapControls.addArrangedSubview(makeButton("FillSide") { [weak self] in self?.fillVideo() })
        mapControls.addArrangedSubview(makeButton("Places") { [weak self] in self?.showPlaces() })
        mapControls.addArrangedSubview(makeButton("Close") { [weak self] in self?.toggleMap() })
    }
    private var splitOn = false
    private func toggleSplit() { splitOn.toggle(); mapView.isHidden = true; mapControls.isHidden = true; if splitOn { showHome() } else { homeView?.removeFromSuperview(); homeView = nil } }
    private func toggleMap() {
        let show = mapView.isHidden
        mapView.isHidden = !show; mapControls.isHidden = !show
        webLeadingFull.isActive = !show; webLeadingSplit.isActive = show
        mapBanner.isHidden = !(show && locationManager.authorizationStatus != .authorizedWhenInUse && locationManager.authorizationStatus != .authorizedAlways)
        if show { locationManager.startUpdatingLocation(); if let c = locationManager.location?.coordinate { mapView.setCenter(c) }; view.bringSubviewToFront(mapControls); view.bringSubviewToFront(mapBanner) }
        view.layoutIfNeeded()
        if show { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.fillVideo() } }
    }
    private func fillVideo() {
        let js = "var st=document.getElementById('fillSideStyle');if(!st){st=document.createElement('style');st.id='fillSideStyle';document.head.appendChild(st);}st.textContent='video{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;object-fit:contain!important;background:#000!important;z-index:9999!important;max-width:100vw!important;max-height:100vh!important}';document.body.style.background='#000';"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
    private func showPlaces() {
        var places = UserDefaults.standard.stringArray(forKey: "mapPlaces") ?? []
        let alert = UIAlertController(title: "أماكني المفضلة", message: places.isEmpty ? "لا أماكن محفوظة" : nil, preferredStyle: .alert)
        for entry in places {
            let parts = entry.components(separatedBy: "|")
            alert.addAction(UIAlertAction(title: parts.first ?? entry, style: .default) { [weak self] _ in
                if parts.count == 3, let lat = Double(parts[1]), let lon = Double(parts[2]) {
                    self?.lastDest = (parts[0], CLLocationCoordinate2D(latitude: lat, longitude: lon))
                    self?.fetchRoute(to: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                }
            })
        }
        if let last = lastDest {
            alert.addAction(UIAlertAction(title: "➕ حفظ: \(last.0)", style: .default) { _ in
                let entry = "\(last.0)|\(last.1.latitude)|\(last.1.longitude)"
                if !places.contains(entry) { places.append(entry); UserDefaults.standard.set(places, forKey: "mapPlaces") }
            })
        }
        if !places.isEmpty {
            alert.addAction(UIAlertAction(title: "🗑 حذف مكان", style: .destructive) { [weak self] _ in
                let del = UIAlertController(title: "حذف", message: nil, preferredStyle: .alert)
                for entry in places {
                    del.addAction(UIAlertAction(title: entry.components(separatedBy: "|").first ?? entry, style: .destructive) { _ in
                        places.removeAll { $0 == entry }; UserDefaults.standard.set(places, forKey: "mapPlaces")
                    })
                }
                del.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
                self?.present(del, animated: true)
            })
        }
        alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
        present(alert, animated: true)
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
        let rows = ["1234567890"] + (arabic ? ["ضصثقفغعهخحجد", "شسيبلاتنمكط", "ئءؤرلاىةوزظ"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"])
        for row in rows {
            let stack = UIStackView(); stack.semanticContentAttribute = .forceLeftToRight; stack.axis = .horizontal; stack.spacing = 4; stack.distribution = .fillEqually
            for ch in row { stack.addArrangedSubview(keyButton(String(ch))) }
            keyboardBar.addArrangedSubview(stack)
        }
        let bottom = UIStackView(); bottom.axis = .horizontal; bottom.spacing = 4; bottom.distribution = .fill
        bottom.addArrangedSubview(actionButton(arabic ? "EN" : "AR") { [weak self] in self?.arabic.toggle(); self?.rebuildKeys() })
        let space = actionButton("Space") { [weak self] in self?.typeText(" ") }
        space.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        bottom.addArrangedSubview(space)
        bottom.addArrangedSubview(actionButton("⌫") { [weak self] in self?.searchText = String((self?.searchText ?? "").dropLast()); self?.searchLabel.text = self?.searchText })
        bottom.addArrangedSubview(actionButton("Search") { [weak self] in self?.doSearch() })
        keyboardBar.addArrangedSubview(bottom)
    }
    private func keyButton(_ title: String) -> UIButton { actionButton(title) { [weak self] in self?.typeText(title) } }
    private func actionButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        var cfg = UIButton.Configuration.filled(); cfg.title = title; cfg.baseBackgroundColor = UIColor(white: 0.45, alpha: 1); cfg.baseForegroundColor = .white; cfg.cornerStyle = .medium; cfg.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
        let b = UIButton(configuration: cfg); b.titleLabel?.font = .systemFont(ofSize: 20)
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
        pendingQuery = query; completerHandled = false
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
        if let c = locationManager.location?.coordinate {
            completer.region = MKCoordinateRegion(center: c, latitudinalMeters: 20000, longitudinalMeters: 20000)
        }
        directResults = []
        let categories: [String: MKPointOfInterestCategory] = ["مطعم": .restaurant, "محطة": .gasStation, "صيدلية": .pharmacy, "مقهى": .cafe, "كافيه": .cafe, "مستشفى": .hospital, "فندق": .hotel, "بنك": .bank, "مدرسة": .school]
        if let cat = categories[query.trimmingCharacters(in: .whitespaces)], let c = locationManager.location?.coordinate {
            let poiReq = MKLocalPointsOfInterestRequest(center: c, radius: 5000)
            poiReq.pointOfInterestFilter = MKPointOfInterestFilter(including: [cat])
            MKLocalSearch(request: poiReq).start { [weak self] resp, _ in
                guard let self = self else { return }
                self.directResults = (resp?.mapItems ?? []).map { item in
                    let km = (self.locationManager.location?.distance(from: CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)) ?? 0) / 1000
                    return ("\(item.name ?? query) — \(item.placemark.thoroughfare ?? "")", item.placemark.coordinate, km)
                }
            }
        }
        let req = MKLocalSearch.Request(); req.naturalLanguageQuery = query; req.resultTypes = [.pointOfInterest, .address]
        if let c = locationManager.location?.coordinate { req.region = MKCoordinateRegion(center: c, latitudinalMeters: 30000, longitudinalMeters: 30000) }
        MKLocalSearch(request: req).start { [weak self] resp, _ in
            guard let self = self else { return }
            self.directResults = (resp?.mapItems ?? []).map { item in
                let km = (self.locationManager.location?.distance(from: CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)) ?? 0) / 1000
                return ("\(item.name ?? query) — \(item.placemark.thoroughfare ?? item.placemark.locality ?? "")", item.placemark.coordinate, km)
            }
        }
        completer.queryFragment = query
    }
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        if completerHandled { return }
        completerHandled = true
        let results = Array(completer.results.prefix(12))
        if results.isEmpty { mapBanner.text = "No nearby results"; mapBanner.isHidden = false; return }
        var resolved: [(String, CLLocationCoordinate2D, Double)] = []
        let group = DispatchGroup()
        for r in results {
            group.enter()
            MKLocalSearch(request: MKLocalSearch.Request(completion: r)).start { [weak self] resp, _ in
                if let item = resp?.mapItems.first {
                    let km = (self?.locationManager.location?.distance(from: CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)) ?? 0) / 1000
                    resolved.append(("\(r.title) — \(item.placemark.thoroughfare ?? r.subtitle)", item.placemark.coordinate, km))
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            var merged = resolved + self.directResults
            merged.sort { $0.2 < $1.2 }
            var deduped: [(String, CLLocationCoordinate2D, Double)] = []
            for e in merged {
                let loc = CLLocation(latitude: e.1.latitude, longitude: e.1.longitude)
                if !deduped.contains(where: { CLLocation(latitude: $0.1.latitude, longitude: $0.1.longitude).distance(from: loc) < 300 }) { deduped.append(e) }
            }
            let sorted = Array(deduped.prefix(15))
            let alert = UIAlertController(title: "Choose destination", message: nil, preferredStyle: .alert)
            for entry in sorted {
                alert.addAction(UIAlertAction(title: String(format: "%@ • %.1f km", entry.0, entry.2), style: .default) { _ in
                    self.lastDest = (entry.0, entry.1); self.fetchRoute(to: entry.1)
                    self.routeTimer?.invalidate()
                    self.routeTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                        if let dest = self?.lastDest?.1, !(self?.mapView.isHidden ?? true) { self?.fetchRoute(to: dest) }
                    }
                })
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.showHome() })
            self.present(alert, animated: true)
        }
    }
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        mapBanner.text = "تعذر البحث"; mapBanner.isHidden = false
    }
    private func showWebsites() {
        let alert = UIAlertController(title: "Websites", message: nil, preferredStyle: .alert)
        for site in FavoritesStore.sites { alert.addAction(UIAlertAction(title: site.name, style: .default) { [weak self] _ in PageStore.urlString = site.urlString; if let u = URL(string: site.urlString) { self?.webView.isHidden = false; self?.webView.load(URLRequest(url: u)) } }) }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.showHome() }); present(alert, animated: true)
    }
    private static var cachedLibrary: IPTVLibrary?
    private var xtreamTable: UITableView?
    private var xtreamHeader: UIButton?
    private var playerVC: AVPlayerViewController?
    private var xtreamRows: [(String, () -> Void)] = []
    var selectedRow = -1
    private func showXtreamRows(_ title: String, _ rows: [(String, () -> Void)]) {
        xtreamRows = rows
        if xtreamTable == nil {
            let t = UITableView(frame: .zero, style: .plain); t.translatesAutoresizingMaskIntoConstraints = false; t.backgroundColor = UIColor(white: 0.12, alpha: 0.82); t.dataSource = self; t.delegate = self; t.register(UITableViewCell.self, forCellReuseIdentifier: "c"); view.addSubview(t)
            let h = UIButton(type: .system); h.setTitle("‹ Back    ✕", for: .normal); h.setTitleColor(.white, for: .normal); h.backgroundColor = UIColor(white: 0.25, alpha: 1); h.tintColor = .white; h.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(h); xtreamHeader = h
            h.addAction(UIAction { [weak self] _ in self?.xtreamRows.first?.1() }, for: .touchUpInside)
            NSLayoutConstraint.activate([h.topAnchor.constraint(equalTo: view.topAnchor), h.heightAnchor.constraint(equalToConstant: 48), h.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), h.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.55), t.topAnchor.constraint(equalTo: view.topAnchor), t.bottomAnchor.constraint(equalTo: view.bottomAnchor), t.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), t.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.55)])
            xtreamTable = t
            let r = UIButton(type: .system); r.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal); r.tintColor = .white; r.backgroundColor = UIColor(white: 0.25, alpha: 1); r.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(r); refreshBtn = r
            r.addAction(UIAction { [weak self] _ in if let u = self?.lastXtreamURL { self?.playXtream(u) } }, for: .touchUpInside)
            NSLayoutConstraint.activate([r.topAnchor.constraint(equalTo: view.topAnchor), r.heightAnchor.constraint(equalToConstant: 48), r.leadingAnchor.constraint(equalTo: h.trailingAnchor), r.widthAnchor.constraint(equalToConstant: 56)])
        }
        xtreamTable?.isHidden = false; xtreamHeader?.isHidden = true; refreshBtn?.isHidden = true; xtreamTable?.reloadData(); view.bringSubviewToFront(xtreamTable!); if let h = xtreamHeader { view.bringSubviewToFront(h) }; view.bringSubviewToFront(toolbar)
    }
    private func showXtream() {
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.pause();v.muted=true;})", completionHandler: nil)
        if playerVC == nil { let vc = AVPlayerViewController(); vc.showsPlaybackControls = false; vc.videoGravity = .resizeAspect; vc.view.backgroundColor = .black; vc.view.translatesAutoresizingMaskIntoConstraints = false; addChild(vc); view.addSubview(vc.view); vc.didMove(toParent: self); playerVC = vc
            NSLayoutConstraint.activate([vc.view.topAnchor.constraint(equalTo: view.topAnchor), vc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), vc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), vc.view.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 1.0)]) }
        playerVC?.view.isHidden = false; playerVC?.view.backgroundColor = .black
        if let lib = Self.cachedLibrary { showXtreamCategories(lib); return }
        Task { let lib = await IPTVLoader.loadLibrary(); Self.cachedLibrary = lib; await MainActor.run { self.showXtreamCategories(lib) } }
    }
    private var lastXtreamURL: URL?; private var channelURLs: [URL] = []
    private func playXtream(_ url: URL) { lastXtreamURL = url; channelActive = true
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.pause();v.muted=true;})", completionHandler: nil)
        if playerVC == nil { let vc = AVPlayerViewController(); vc.showsPlaybackControls = false; vc.videoGravity = .resizeAspect; vc.view.translatesAutoresizingMaskIntoConstraints = false; addChild(vc); view.addSubview(vc.view); vc.didMove(toParent: self); playerVC = vc
            NSLayoutConstraint.activate([vc.view.topAnchor.constraint(equalTo: view.topAnchor), vc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), vc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), vc.view.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 1.0)]) }
        if playerVC?.player == nil { playerVC?.player = AVPlayer() }
        playerVC?.player?.pause(); playerVC?.player?.replaceCurrentItem(with: AVPlayerItem(url: url)); playerVC?.player?.play(); playerVC?.view.isHidden = false
        if let t = xtreamTable { view.bringSubviewToFront(t) }; if let h = xtreamHeader { view.bringSubviewToFront(h) }
        fullBtn?.isHidden = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.xtreamTable?.isHidden = true; self?.xtreamHeader?.isHidden = true; self?.refreshBtn?.isHidden = true }
        toolbar.isHidden = true
        if playerVC?.view.gestureRecognizers?.isEmpty ?? true { let tap = UITapGestureRecognizer(target: self, action: #selector(toggleChannelList)); playerVC?.view.addGestureRecognizer(tap) }
        if channelBackBtn == nil { let b = UIButton(type: .system); b.setImage(UIImage(systemName: "chevron.backward"), for: .normal); b.tintColor = .white; b.backgroundColor = UIColor(white: 0.3, alpha: 0.9); b.layer.cornerRadius = 22; b.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(b); channelBackBtn = b
            b.addAction(UIAction { [weak self] _ in self?.xtreamTable?.isHidden = false; self?.xtreamHeader?.isHidden = false; self?.refreshBtn?.isHidden = false; if let t = self?.xtreamTable { self?.view.bringSubviewToFront(t) }; if let h = self?.xtreamHeader { self?.view.bringSubviewToFront(h) }; if let r = self?.refreshBtn { self?.view.bringSubviewToFront(r) } }, for: .touchUpInside)
            NSLayoutConstraint.activate([b.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12), b.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12), b.widthAnchor.constraint(equalToConstant: 44), b.heightAnchor.constraint(equalToConstant: 44)]) }
        channelBackBtn?.isHidden = true; if let b = channelBackBtn { view.bringSubviewToFront(b) }
        let rc = MPRemoteCommandCenter.shared()
        rc.nextTrackCommand.isEnabled = true; rc.previousTrackCommand.isEnabled = true
        rc.nextTrackCommand.removeTarget(nil); rc.previousTrackCommand.removeTarget(nil)
        rc.nextTrackCommand.addTarget { [weak self] _ in self?.stepChannel(1); return .success }
        rc.previousTrackCommand.addTarget { [weak self] _ in self?.stepChannel(-1); return .success }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: "Magicibox", MPNowPlayingInfoPropertyPlaybackRate: 1.0]
    }
    @objc private func toggleChannelList() { let show = xtreamTable?.isHidden ?? true; xtreamTable?.isHidden = !show; if show, let t = xtreamTable { view.bringSubviewToFront(t) } }
    private func stepChannel(_ d: Int) { guard !channelURLs.isEmpty, let cur = lastXtreamURL, let i = channelURLs.firstIndex(of: cur) else { return }; playXtream(channelURLs[(i + d + channelURLs.count) % channelURLs.count]) }
    private var fullBtn: UIButton?; private var channelBackBtn: UIButton?; private var refreshBtn: UIButton?
    private var playerFull = false
    private func togglePlayerFull() {
        playerFull.toggle()
        xtreamTable?.isHidden = playerFull; xtreamHeader?.isHidden = playerFull
        playerVC?.view.constraints.forEach { if $0.firstAttribute == .width { $0.isActive = false } }
        playerVC?.view.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: playerFull ? 1.0 : 0.62).isActive = true
    }
    private var closeBtn: UIButton?; private var backBtn: UIButton?
    private func addCloseBack() { closeBtn?.isHidden = true; backBtn?.isHidden = true }
    private var homeView: UIView?
    
    var splitStack: UIStackView?
    var mapsWebView: WKWebView?
    func showSplitMaps() {
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.addUserScript(WKUserScript(source: "setInterval(function(){document.querySelectorAll('video,audio').forEach(m=>m.muted=true)},1000)", injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        let maps = WKWebView(frame: .zero, configuration: cfg)
        maps.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        maps.load(URLRequest(url: URL(string: "https://www.google.com/maps")!))
        mapsWebView = maps
        webView.removeFromSuperview()
        let stack = UIStackView(arrangedSubviews: [webView, maps])
        stack.axis = .horizontal; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack); splitStack = stack
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.70),
            maps.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.30)
        ])
        maps.evaluateJavaScript("window.__isMuted=true", completionHandler: nil)
        webView.evaluateJavaScript("window.__isMuted=false", completionHandler: nil)
        addMapsSearchBar()
        let swap = UIButton(type: .system); swap.setTitle("⇄", for: .normal); swap.backgroundColor = UIColor(white: 0.3, alpha: 0.9); swap.layer.cornerRadius = 22; swap.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(swap); NSLayoutConstraint.activate([swap.centerXAnchor.constraint(equalTo: maps.leadingAnchor), swap.centerYAnchor.constraint(equalTo: view.centerYAnchor), swap.widthAnchor.constraint(equalToConstant: 44), swap.heightAnchor.constraint(equalToConstant: 44)]); swap.addAction(UIAction { [weak self] _ in self?.swapSplitSizes() }, for: .touchUpInside)
    }
    
    func swapSplitSizes() {
        guard let stack = splitStack, let maps = mapsWebView else { return }
        let first = stack.arrangedSubviews.first
        stack.removeArrangedSubview(webView); stack.removeArrangedSubview(maps)
        if first === webView { stack.addArrangedSubview(maps); stack.addArrangedSubview(webView) }
        else { stack.addArrangedSubview(webView); stack.addArrangedSubview(maps) }
        let big = stack.arrangedSubviews[0] as! WKWebView
        let small = stack.arrangedSubviews[1] as! WKWebView
        NSLayoutConstraint.activate([
            big.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.70),
            small.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.30)
        ])
        big.evaluateJavaScript("window.__isMuted=false", completionHandler: nil)
        small.evaluateJavaScript("window.__isMuted=true", completionHandler: nil)
    }
    func addMapsSearchBar() {
        guard let maps = mapsWebView else { return }
        let field = UITextField()
        field.placeholder = "ابحث في خرائط جوجل"; field.backgroundColor = .white; field.layer.cornerRadius = 22
        field.translatesAutoresizingMaskIntoConstraints = false
        maps.addSubview(field)
        NSLayoutConstraint.activate([field.topAnchor.constraint(equalTo: view.topAnchor, constant: 8), field.leadingAnchor.constraint(equalTo: maps.leadingAnchor, constant: 8), field.trailingAnchor.constraint(equalTo: maps.trailingAnchor, constant: -8), field.heightAnchor.constraint(equalToConstant: 44)])
        field.addAction(UIAction { _ in
            let q = field.text ?? ""
            let data = (try? JSONSerialization.data(withJSONObject: [q])) ?? Data()
            let json = String(data: data, encoding: .utf8) ?? "[\"\"]"
            maps.evaluateJavaScript("var i=document.querySelector('#searchboxinput');if(i){i.value=\(json)[0];i.dispatchEvent(new Event('input',{bubbles:true}));}", completionHandler: nil)
        }, for: .editingChanged)
        field.addAction(UIAction { _ in
            maps.evaluateJavaScript("document.querySelector('#searchbox-searchbutton')?.click()", completionHandler: nil)
            field.resignFirstResponder()
        }, for: .editingDidEndOnExit)
    }
    private func showHome() {
        homeView?.removeFromSuperview()
        let v = UIView(); v.backgroundColor = UIColor(white: 0.08, alpha: 1); v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v); homeView = v
        let title = UILabel(); title.text = "Magicibox"; title.textColor = .white; title.font = .boldSystemFont(ofSize: 34); title.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(title)
        let stack = UIStackView(); stack.axis = .horizontal; stack.spacing = 24; stack.distribution = .fillEqually; stack.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(stack)
        func tile(_ name: String, _ icon: String, _ action: @escaping () -> Void) {
            var cfg = UIButton.Configuration.filled(); cfg.title = name; cfg.image = UIImage(systemName: icon); cfg.imagePlacement = .top; cfg.imagePadding = 12; cfg.baseBackgroundColor = UIColor(white: 0.3, alpha: 1); cfg.baseForegroundColor = .white; cfg.cornerStyle = .large
            let b = UIButton(configuration: cfg); b.heightAnchor.constraint(equalToConstant: 110).isActive = true
            b.addAction(UIAction { [weak self] _ in self?.homeView?.removeFromSuperview(); self?.homeView = nil; self?.addCloseBack(); action() }, for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
        tile("YouTube", "play.rectangle.fill") { [weak self] in self?.playerVC?.player?.pause(); self?.playerVC?.view.isHidden = true; self?.webView.isHidden = false; self?.webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!)) }
        tile("TV", "tv.fill") { [weak self] in self?.webView.isHidden = true; self?.showXtream() }
        tile("Maps", "map.fill") { [weak self] in self?.playerVC?.player?.pause(); self?.playerVC?.view.isHidden = true; self?.webView.isHidden = false; self?.webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"; self?.webView.load(URLRequest(url: URL(string: "https://maps.google.com")!)) }
        tile("Web", "globe") { [weak self] in self?.playerVC?.player?.pause(); self?.playerVC?.view.isHidden = true; self?.view.backgroundColor = .black; self?.webView.isHidden = true; self?.showWebsites() }
        NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: view.topAnchor), v.bottomAnchor.constraint(equalTo: view.bottomAnchor), v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor), title.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 30), title.centerXAnchor.constraint(equalTo: v.centerXAnchor), stack.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 40), stack.leadingAnchor.constraint(equalTo: v.safeAreaLayoutGuide.leadingAnchor, constant: 60), stack.trailingAnchor.constraint(equalTo: v.safeAreaLayoutGuide.trailingAnchor, constant: -60)])
    }
    private func showXtreamCategories(_ lib: IPTVLibrary) {
        var rows: [(String, () -> Void)] = [("✕ Close", { [weak self] in self?.channelActive = false; self?.xtreamTable?.isHidden = true; self?.xtreamHeader?.isHidden = true; self?.playerVC?.player?.pause(); self?.playerVC?.player?.replaceCurrentItem(with: nil); self?.channelBackBtn?.isHidden = true; self?.refreshBtn?.isHidden = true; self?.playerVC?.view.isHidden = true; self?.showHome() })]
        for (title, items) in [("Live TV", lib.live), ("Movies", lib.movies), ("Series", lib.series)] {
            rows.append(("\(title) (\(items.count))", { [weak self] in self?.showXtreamGroups(title, items) }))
        }
        showXtreamRows("Xtream", rows)
    }
    private func showXtreamGroups(_ title: String, _ items: [IPTVChannel]) {
        var order: [String] = []; for ch in items { let g = ch.group.isEmpty ? "All" : ch.group; if !order.contains(g) { order.append(g) } }
        var rows: [(String, () -> Void)] = [("‹ Back", { [weak self] in self?.showXtream() })]
        for name in order { let chans = items.filter { ($0.group.isEmpty ? "All" : $0.group) == name }; rows.append(("\(name) (\(chans.count))", { [weak self] in self?.showXtreamGroup(name, chans, title, items) })) }
        showXtreamRows(title, rows)
    }
    private func showXtreamGroup(_ name: String, _ channels: [IPTVChannel], _ catTitle: String = "Live TV", _ catItems: [IPTVChannel] = []) {
        var rows: [(String, () -> Void)] = [("✕ Close", { [weak self] in self?.channelActive = false; self?.xtreamTable?.isHidden = true; self?.playerVC?.player?.pause(); self?.playerVC?.player?.replaceCurrentItem(with: nil); self?.playerVC?.view.isHidden = true; self?.showHome() }), ("↻ Refresh channel", { [weak self] in if let u = self?.lastXtreamURL { self?.playXtream(u) } }), ("‹ Back", { [weak self] in self?.showXtreamGroups(catTitle, catItems) })]
        channelURLs = channels.compactMap { URL(string: $0.urlString) }
        for ch in channels { rows.append((ch.name, { [weak self] in
            if ch.kind == "series" { Task { let eps = await IPTVLoader.loadEpisodes(seriesID: ch.seriesID); await MainActor.run { self?.showXtreamGroup(ch.name, eps, catTitle, catItems) } }; return }
            if let u = URL(string: ch.urlString) { self?.playXtream(u) } })) }
        showXtreamRows(name, rows)
    }
    private func showKeyPrompt() {
        let alert = UIAlertController(title: "TomTom Key", message: "Paste your TomTom API key once", preferredStyle: .alert)
        alert.addTextField { $0.text = UserDefaults.standard.string(forKey: "tomtomKey"); $0.placeholder = "API key" }
        alert.addAction(UIAlertAction(title: "Save", style: .default) { _ in
            UserDefaults.standard.set(alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "tomtomKey")
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.showHome() })
        present(alert, animated: true)
    }
    private func fetchRoute(to dest: CLLocationCoordinate2D) {
        if let key = UserDefaults.standard.string(forKey: "tomtomKey"), !key.isEmpty {
            fetchRouteTomTom(to: dest, key: key); return
        }
        guard let start = locationManager.location?.coordinate else { DispatchQueue.main.async { self.mapBanner.text = "Waiting for GPS"; self.mapBanner.isHidden = false }; return }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: dest))
        req.transportType = .automobile
        MKDirections(request: req).calculate { [weak self] resp, _ in
            guard let self = self else { return }
            if let route = resp?.routes.first, !route.steps.isEmpty {
                let pts = route.polyline.coordinates
                DispatchQueue.main.async {
                    self.routeDuration = route.expectedTravelTime; self.routeDistance = max(route.distance, 1)
                    self.steps = route.steps.map { ($0.polyline.coordinates.first ?? dest, $0.instructions.lowercased().contains("left") ? "left" : ($0.instructions.lowercased().contains("right") ? "right" : "straight"), $0.instructions) }
                    self.routePoints = pts; self.mapView.route = pts; self.mapView.setNeedsDisplay(); self.updateGuidance()
                    self.mapBanner.text = String(format: "%.1f km • %d min", route.distance / 1000, max(1, Int(ceil(route.expectedTravelTime / 60)))); self.mapBanner.isHidden = false
                    self.view.bringSubviewToFront(self.mapBanner)
                }
            } else {
                self.fetchRouteOSRM(to: dest)
            }
        }
    }
    private func fetchRouteTomTom(to dest: CLLocationCoordinate2D, key: String) {
        guard let start = locationManager.location?.coordinate else { return }
        let urlString = "https://api.tomtom.com/routing/1/calculateRoute/\(start.latitude),\(start.longitude):\(dest.latitude),\(dest.longitude)/json?key=\(key)&traffic=true&travelMode=car&routeType=fastest&instructionsType=text&language=en-US"
        guard let url = URL(string: urlString) else { fetchRouteOSRM(to: dest); return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let routes = obj["routes"] as? [[String: Any]], let route = routes.first,
                  let summary = route["summary"] as? [String: Any],
                  let legs = route["legs"] as? [[String: Any]], let leg = legs.first,
                  let points = leg["points"] as? [[String: Any]] else { self?.fetchRouteOSRM(to: dest); return }
            let pts = points.compactMap { pt -> CLLocationCoordinate2D? in
                guard let lat = pt["latitude"] as? Double, let lon = pt["longitude"] as? Double else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            var parsed: [(CLLocationCoordinate2D, String, String)] = []
            if let guidance = route["guidance"] as? [String: Any], let instructions = guidance["instructions"] as? [[String: Any]] {
                for ins in instructions {
                    if let pt = ins["point"] as? [String: Any], let lat = pt["latitude"] as? Double, let lon = pt["longitude"] as? Double {
                        let msg = ins["message"] as? String ?? ""
                        let maneuver = (ins["maneuver"] as? String ?? "").lowercased()
                        parsed.append((CLLocationCoordinate2D(latitude: lat, longitude: lon), maneuver.contains("left") ? "left" : (maneuver.contains("right") ? "right" : "straight"), msg))
                    }
                }
            }
            let dist = summary["lengthInMeters"] as? Double ?? 0
            let duration = summary["travelTimeInSeconds"] as? Double ?? 0
            DispatchQueue.main.async {
                self.routeDuration = duration; self.routeDistance = max(dist, 1); self.steps = parsed; self.routePoints = pts
                self.mapView.route = pts; self.mapView.setNeedsDisplay(); self.updateGuidance()
                self.mapBanner.text = String(format: "TomTom %.1f km • %d min", dist / 1000, max(1, Int(ceil(duration / 60))))
                self.mapBanner.isHidden = false; self.view.bringSubviewToFront(self.mapBanner)
            }
        }.resume()
    }
    private func fetchRouteOSRM(to dest: CLLocationCoordinate2D) {
        guard let start = locationManager.location?.coordinate else { return }
        guard let url = URL(string: "https://router.project-osrm.org/route/v1/driving/\(start.longitude),\(start.latitude);\(dest.longitude),\(dest.latitude)?overview=full&geometries=geojson&steps=true") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let routes = obj["routes"] as? [[String: Any]], let route = routes.first,
                  let geom = route["geometry"] as? [String: Any], let coords = geom["coordinates"] as? [[Double]] else { return }
            let pts = coords.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
            let dist = (route["distance"] as? Double ?? 0) / 1000; let mins = max(1, Int(ceil((route["duration"] as? Double ?? 0) / 60)))
            var parsed: [(CLLocationCoordinate2D, String, String)] = []
            if let legs = route["legs"] as? [[String: Any]], let rawSteps = legs.first?["steps"] as? [[String: Any]] {
                for st in rawSteps {
                    if let man = st["maneuver"] as? [String: Any], let loc = man["location"] as? [Double], loc.count == 2 {
                        parsed.append((CLLocationCoordinate2D(latitude: loc[1], longitude: loc[0]), man["modifier"] as? String ?? "straight", st["name"] as? String ?? ""))
                    }
                }
            }
            DispatchQueue.main.async {
                
                self.routeDuration = route["duration"] as? Double ?? 0; self.routeDistance = max(route["distance"] as? Double ?? 1, 1); self.steps = parsed; self.routePoints = pts; self.mapView.route = pts; self.mapView.setNeedsDisplay(); self.updateGuidance()
                self.mapBanner.text = String(format: "%.1f km • %d min", dist, mins); self.mapBanner.isHidden = false
                self.view.bringSubviewToFront(self.mapBanner)
            }
        }.resume()
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let c = locations.last?.coordinate, !mapView.isHidden { mapView.setCenter(c); updateGuidance() }
    }
    private func updateGuidance() {
        guard let here = locationManager.location, !steps.isEmpty else { return }
        var nearestIdx = 0; var bestD = Double.greatestFiniteMagnitude
        for (i, pt) in routePoints.enumerated() { let dd = here.distance(from: CLLocation(latitude: pt.latitude, longitude: pt.longitude)); if dd < bestD { bestD = dd; nearestIdx = i } }
        for step in steps.dropFirst() {
            var stepIdx = 0; var sb = Double.greatestFiniteMagnitude
            for (i, pt) in routePoints.enumerated() { let dd = CLLocation(latitude: step.0.latitude, longitude: step.0.longitude).distance(from: CLLocation(latitude: pt.latitude, longitude: pt.longitude)); if dd < sb { sb = dd; stepIdx = i } }
            var along = 0.0
            if stepIdx > nearestIdx { for i in nearestIdx..<stepIdx { along += CLLocation(latitude: routePoints[i].latitude, longitude: routePoints[i].longitude).distance(from: CLLocation(latitude: routePoints[i+1].latitude, longitude: routePoints[i+1].longitude)) } }
            let d = along
            if stepIdx > nearestIdx && d > 25 {
                let arrow = step.1.contains("left") ? "⬅️ Turn left" : (step.1.contains("right") ? "➡️ Turn right" : "⬆️ Continue straight")
                let distText = d >= 1000 ? String(format: "%.1f km", d / 1000) : "\(Int(d)) m"
                var remainKm = 0.0
                if routePoints.count > 1 {
                    var nearest = 0; var best = Double.greatestFiniteMagnitude
                    for (i, pt) in routePoints.enumerated() {
                        let d = here.distance(from: CLLocation(latitude: pt.latitude, longitude: pt.longitude))
                        if d < best { best = d; nearest = i }
                    }
                    var sum = best
                    for i in nearest..<(routePoints.count - 1) {
                        sum += CLLocation(latitude: routePoints[i].latitude, longitude: routePoints[i].longitude).distance(from: CLLocation(latitude: routePoints[i+1].latitude, longitude: routePoints[i+1].longitude))
                    }
                    remainKm = sum / 1000
                }
                let remainMin = Int(routeDuration * min(1, (remainKm * 1000) / routeDistance) / 60)
                mapBanner.text = "\(arrow) in \(distText) • \(String(format: "%.1f", remainKm)) km • \(remainMin) min left\n\(step.2)"
                mapBanner.isHidden = false
                view.bringSubviewToFront(mapBanner)
                return
            }
        }
        mapBanner.text = "🏁 You have arrived"; mapBanner.isHidden = false
    }
    private func typeJS(_ js: String) { webView.evaluateJavaScript(js, completionHandler: nil) }
}

final class SignInViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .white
        let config = WKWebViewConfiguration(); config.websiteDataStore = .default(); config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        webView.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(webView)
        let close = UIButton(type: .system); close.setTitle("Close", for: .normal); close.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(close)
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        NSLayoutConstraint.activate([close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8), close.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16), webView.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 8), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor), webView.leadingAnchor.constraint(equalTo: view.leadingAnchor), webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        webView.load(URLRequest(url: URL(string: "https://www.youtube.com")!))
    }
}

// rebuild check

extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}

// Magicibox phone interface

enum PageStore {
    static let defaultURL = "https://magicibox.netlify.app"
    static var urlString: String {
        get { UserDefaults.standard.string(forKey: "pageURL") ?? defaultURL }
        set { UserDefaults.standard.set(newValue, forKey: "pageURL") }
    }
}

struct FavoriteSite: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var urlString: String
}

enum FavoritesStore {
    static let defaults: [FavoriteSite] = [
        FavoriteSite(name: "Magicibox", urlString: "https://magicibox.netlify.app"),
        FavoriteSite(name: "YouTube", urlString: "https://www.youtube.com")
    ]
    static var sites: [FavoriteSite] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "favoriteSites"),
                  let decoded = try? JSONDecoder().decode([FavoriteSite].self, from: data),
                  !decoded.isEmpty else { return defaults }
            if !decoded.contains(where: { $0.urlString.contains("youtube.com") }) {
                return decoded + [FavoriteSite(
                    name: "YouTube", urlString: "https://www.youtube.com")]
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: "favoriteSites")
            }
        }
    }
}
struct SettingsView: View {
    @State private var sites = FavoritesStore.sites
    @State private var savedSite = false
    @State private var newName = ""
    @State private var newURL = ""
    @State private var savedKey = false
    @State private var tomtomKey = UserDefaults.standard.string(forKey: "tomtomKey") ?? ""

    var body: some View {
        NavigationView {
            Form {
                Section("Websites") {
                    ForEach(sites) { site in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(site.name)
                                Text(site.urlString)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if PageStore.urlString == site.urlString {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { PageStore.urlString = site.urlString }
                    }
                    .onDelete { offsets in
                        sites.remove(atOffsets: offsets)
                        FavoritesStore.sites = sites
                    }
                }
                Section("Add Website") {
                    TextField("Name", text: $newName)
                    TextField("https://…", text: $newURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button(savedSite ? "Saved ✓" : "Add") { savedSite = true;
                        let url = newURL.trimmingCharacters(in: .whitespaces)
                        guard !url.isEmpty else { return }
                        sites.append(FavoriteSite(
                            name: newName.isEmpty ? url : newName,
                            urlString: url.hasPrefix("http") ? url : "https://" + url
                        ))
                        FavoritesStore.sites = sites
                        newName = ""
                        newURL = ""
                    }
                }
                Section("TomTom Maps Key") {
                    SecureField("Paste TomTom API key", text: $tomtomKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                    Button(savedKey ? "Saved ✓" : "Save Key") { UserDefaults.standard.set(tomtomKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "tomtomKey"); savedKey = true }
                }
                Section {
                    Text("Websites appear as buttons on the car screen. Swipe a website left to delete it.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("CarBrowser")
        }
    }
}

struct IPTVChannel: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var urlString: String
    var group: String = ""
    var kind: String = "live" // live | movie | series
    var seriesID: String = ""
}

struct IPTVLibrary {
    var live: [IPTVChannel] = []
    var movies: [IPTVChannel] = []
    var series: [IPTVChannel] = []
}

struct XtreamAccount: Codable, Equatable {
    var server: String = ""
    var username: String = ""
    var password: String = ""
    var isConfigured: Bool { !server.isEmpty && !username.isEmpty && !password.isEmpty }
}

enum IPTVStore {
    static var manualChannels: [IPTVChannel] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "iptvChannels"),
                  let decoded = try? JSONDecoder().decode([IPTVChannel].self, from: data)
            else { return [] }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: "iptvChannels")
            }
        }
    }
    static var playlistURL: String {
        get { UserDefaults.standard.string(forKey: "iptvPlaylistURL") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "iptvPlaylistURL") }
    }
    static var xtream: XtreamAccount {
        get {
            guard let data = UserDefaults.standard.data(forKey: "xtreamAccount"),
                  let decoded = try? JSONDecoder().decode(XtreamAccount.self, from: data)
            else { return XtreamAccount() }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: "xtreamAccount")
            }
        }
    }
}

enum IPTVLoader {
    static var lastError = ""
    /// Loads channels from manual entries, an m3u playlist URL, and
    /// Xtream Codes live streams (whichever are configured).
    static func loadChannels() async -> [IPTVChannel] {
        var channels = IPTVStore.manualChannels
        let playlist = IPTVStore.playlistURL.trimmingCharacters(in: .whitespaces)
        if !playlist.isEmpty, let url = URL(string: playlist),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let text = String(data: data, encoding: .utf8) {
            channels += parseM3U(text)
        }
        let account = IPTVStore.xtream
        if account.isConfigured {
            channels += await loadXtream(account)
        }
        return channels
    }

    static func loadLibrary() async -> IPTVLibrary {
        var library = IPTVLibrary()
        library.live = IPTVStore.manualChannels
        let playlist = IPTVStore.playlistURL.trimmingCharacters(in: .whitespaces)
        if !playlist.isEmpty, let url = URL(string: playlist),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let text = String(data: data, encoding: .utf8) {
            library.live += parseM3U(text)
        }
        let account = IPTVStore.xtream
        if account.isConfigured {
            let xtream = await loadXtreamLibrary(account)
            library.live += xtream.live
            library.movies += xtream.movies
            library.series += xtream.series
        }
        return library
    }

    private static func xtreamBase(_ account: XtreamAccount) -> (server: String, user: String, pass: String) {
        var server = account.server.trimmingCharacters(in: .whitespaces)
        if server.hasSuffix("/") { server.removeLast() }
        if !server.hasPrefix("http") { server = "http://" + server }
        let user = account.username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? account.username
        let pass = account.password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? account.password
        return (server, user, pass)
    }

    private static func xtreamJSON(_ account: XtreamAccount, action: String,
                                   extra: String = "") async -> [[String: Any]] {
        let base = xtreamBase(account)
        let api = "\(base.server)/player_api.php?username=\(base.user)&password=\(base.pass)&action=\(action)\(extra)"
        guard let url = URL(string: api),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        return array
    }

    private static func categoryNames(_ account: XtreamAccount, action: String) async -> [String: String] {
        var names: [String: String] = [:]
        for category in await xtreamJSON(account, action: action) {
            let id = (category["category_id"] as? String)
                ?? (category["category_id"] as? Int).map(String.init) ?? ""
            if let name = category["category_name"] as? String, !id.isEmpty {
                names[id] = name
            }
        }
        return names
    }

    private static func loadXtreamLibrary(_ account: XtreamAccount) async -> IPTVLibrary {
        let base = xtreamBase(account)
        var library = IPTVLibrary()
        async let liveCatsTask = categoryNames(account, action: "get_live_categories")
        async let liveStreamsTask = xtreamJSON(account, action: "get_live_streams")
        async let vodCatsTask = categoryNames(account, action: "get_vod_categories")
        async let vodStreamsTask = xtreamJSON(account, action: "get_vod_streams")
        async let seriesCatsTask = categoryNames(account, action: "get_series_categories")
        async let seriesTask = xtreamJSON(account, action: "get_series")
        let liveCategories = await liveCatsTask
        for stream in await liveStreamsTask {
            guard let name = stream["name"] as? String else { continue }
            let streamID = (stream["stream_id"] as? Int).map(String.init)
                ?? (stream["stream_id"] as? String) ?? ""
            guard !streamID.isEmpty else { continue }
            let categoryID = (stream["category_id"] as? String)
                ?? (stream["category_id"] as? Int).map(String.init) ?? ""
            library.live.append(IPTVChannel(
                name: name,
                urlString: "\(base.server)/live/\(base.user)/\(base.pass)/\(streamID).m3u8",
                group: liveCategories[categoryID] ?? "Live TV"))
        }
        if library.live.isEmpty { lastError = "Xtream login failed or no live channels — check server, username, password" }
        let vodCategories = await vodCatsTask
        for stream in await vodStreamsTask {
            guard let name = stream["name"] as? String else { continue }
            let streamID = (stream["stream_id"] as? Int).map(String.init)
                ?? (stream["stream_id"] as? String) ?? ""
            guard !streamID.isEmpty else { continue }
            let ext = (stream["container_extension"] as? String) ?? "mp4"
            let categoryID = (stream["category_id"] as? String)
                ?? (stream["category_id"] as? Int).map(String.init) ?? ""
            library.movies.append(IPTVChannel(
                name: name,
                urlString: "\(base.server)/movie/\(base.user)/\(base.pass)/\(streamID).\(ext)",
                group: vodCategories[categoryID] ?? "Movies", kind: "movie"))
        }
        let seriesCategories = await seriesCatsTask
        for stream in await seriesTask {
            guard let name = stream["name"] as? String else { continue }
            let seriesID = (stream["series_id"] as? Int).map(String.init)
                ?? (stream["series_id"] as? String) ?? ""
            guard !seriesID.isEmpty else { continue }
            let categoryID = (stream["category_id"] as? String)
                ?? (stream["category_id"] as? Int).map(String.init) ?? ""
            library.series.append(IPTVChannel(
                name: name, urlString: "",
                group: seriesCategories[categoryID] ?? "Series",
                kind: "series", seriesID: seriesID))
        }
        return library
    }

    static func loadEpisodes(seriesID: String) async -> [IPTVChannel] {
        let account = IPTVStore.xtream
        guard account.isConfigured else { return [] }
        let base = xtreamBase(account)
        let api = "\(base.server)/player_api.php?username=\(base.user)&password=\(base.pass)&action=get_series_info&series_id=\(seriesID)"
        guard let url = URL(string: api),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let seasons = root["episodes"] as? [String: Any]
        else { return [] }
        var episodes: [IPTVChannel] = []
        for season in seasons.keys.sorted(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
            for episode in (seasons[season] as? [[String: Any]] ?? []) {
                let episodeID = (episode["id"] as? Int).map(String.init)
                    ?? (episode["id"] as? String) ?? ""
                guard !episodeID.isEmpty else { continue }
                let ext = (episode["container_extension"] as? String) ?? "mp4"
                let title = (episode["title"] as? String) ?? "Episode"
                episodes.append(IPTVChannel(
                    name: title,
                    urlString: "\(base.server)/series/\(base.user)/\(base.pass)/\(episodeID).\(ext)",
                    group: "Season \(season)", kind: "movie"))
            }
        }
        return episodes
    }

    static func parseM3U(_ text: String) -> [IPTVChannel] {
        var channels: [IPTVChannel] = []
        var pendingName = ""
        var pendingGroup = ""
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTINF") {
                if let comma = line.lastIndex(of: ",") {
                    pendingName = String(line[line.index(after: comma)...])
                        .trimmingCharacters(in: .whitespaces)
                }
                if let range = line.range(of: "group-title=\"") {
                    let rest = line[range.upperBound...]
                    if let end = rest.firstIndex(of: "\"") {
                        pendingGroup = String(rest[..<end])
                    }
                }
            } else if line.hasPrefix("http") {
                channels.append(IPTVChannel(
                    name: pendingName.isEmpty ? line : pendingName,
                    urlString: line,
                    group: pendingGroup
                ))
                pendingName = ""
                pendingGroup = ""
            }
        }
        return channels
    }

    private static func loadXtream(_ account: XtreamAccount) async -> [IPTVChannel] {
        var server = account.server.trimmingCharacters(in: .whitespaces)
        if server.hasSuffix("/") { server.removeLast() }
        if !server.hasPrefix("http") { server = "http://" + server }
        let user = account.username.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? account.username
        let pass = account.password.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? account.password
        let api = "\(server)/player_api.php?username=\(user)"
            + "&password=\(pass)&action=get_live_streams"
        guard let url = URL(string: api) else {
            lastError = "Invalid Xtream server URL"
            return []
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                lastError = "Xtream server replied HTTP \(http.statusCode)"
                return []
            }
            guard let streams = try JSONSerialization.jsonObject(with: data)
                    as? [[String: Any]] else {
                lastError = "Xtream login failed or unexpected reply — check server, username, password"
                return []
            }
            return streams.compactMap { stream in
                guard let name = stream["name"] as? String else { return nil }
                let streamID: String
                if let id = stream["stream_id"] as? Int { streamID = String(id) }
                else if let id = stream["stream_id"] as? String { streamID = id }
                else { return nil }
                return IPTVChannel(
                    name: name,
                    urlString: "\(server)/live/\(user)/\(pass)/\(streamID).m3u8",
                    group: "Xtream"
                )
            }
        } catch {
            lastError = "Xtream connection failed: \(error.localizedDescription)"
            return []
        }
    }
}

struct IPTVSettingsView: View {
    @State private var channels = IPTVStore.manualChannels
    @State private var playlistURL = IPTVStore.playlistURL
    @State private var xtream = IPTVStore.xtream
    @State private var newName = ""
    @State private var newURL = ""
    @State private var status = ""
    @State private var savedPlaylist = false
    @State private var savedXtream = false
    @State private var savedChannel = false

    var body: some View {
        Form {
            Section("Direct m3u8 Channel") {
                TextField("Channel name", text: $newName)
                TextField("https://…/stream.m3u8", text: $newURL)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Button(savedChannel ? "Saved ✓" : "Add Channel") { savedChannel = true;
                    let url = newURL.trimmingCharacters(in: .whitespaces)
                    guard !url.isEmpty else { return }
                    channels.append(IPTVChannel(
                        name: newName.isEmpty ? url : newName, urlString: url))
                    IPTVStore.manualChannels = channels
                    newName = ""; newURL = ""
                }
                ForEach(channels) { channel in
                    VStack(alignment: .leading) {
                        Text(channel.name)
                        Text(channel.urlString)
                            .font(.caption).foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                .onDelete { offsets in
                    channels.remove(atOffsets: offsets)
                    IPTVStore.manualChannels = channels
                }
            }
            Section("M3U Playlist URL") {
                TextField("https://…/playlist.m3u", text: $playlistURL)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Button(savedPlaylist ? "Saved ✓" : "Save Playlist URL") { IPTVStore.playlistURL = playlistURL; savedPlaylist = true }
            }
            Section("Xtream Codes") {
                TextField("Server (http://host:port)", text: $xtream.server)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("Username", text: $xtream.username)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                SecureField("Password", text: $xtream.password)
                Button(savedXtream ? "Saved ✓" : "Save Xtream Account") { IPTVStore.xtream = xtream; savedXtream = true }
            }
            Section {
                Button("Test Loading Channels") {
                    status = "Loading…"
                    Task {
                        let loaded = await IPTVLoader.loadChannels()
                        status = loaded.isEmpty && !IPTVLoader.lastError.isEmpty ? IPTVLoader.lastError : "Found \(loaded.count) channels"
                    }
                }
                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundColor(.secondary)
                }
                Text("Channels appear in the Channels list on the car screen; tapping one plays it there.")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
        .navigationTitle("IPTV")
    }
}


/// YouTube sign-in on the iPhone. Uses the default website data store,
/// so the session is shared with the car screen.
struct YouTubeSignInView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        webView.load(URLRequest(url: URL(string: "https://www.youtube.com")!))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// build 76 retry
// merge retry

extension MainCarPlayViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "kb" { keyboardBar.isHidden = false; searchLabel.isHidden = false; view.bringSubviewToFront(keyboardBar) }
    }
}

extension MainCarPlayViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { xtreamRows.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath); c.textLabel?.text = xtreamRows[indexPath.row].0; c.textLabel?.textColor = .white; c.textLabel?.font = .systemFont(ofSize: 14); c.textLabel?.numberOfLines = 1; c.backgroundColor = indexPath.row == selectedRow ? UIColor.systemBlue.withAlphaComponent(0.55) : .clear; c.selectionStyle = .none; return c
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { 28 }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { selectedRow = indexPath.row; tableView.reloadData(); xtreamRows[indexPath.row].1() }
}

// rebuild 104

// rebuild 107
