import UIKit
import CarPlay
import WebKit
import AVFoundation
import AVKit
import CoreLocation
import MapKit
import SafariServices
import SwiftUI
import MediaPlayer
import CoreMedia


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
        UIApplication.shared.isIdleTimerDisabled = true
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
    func sceneDidBecomeActive(_ scene: UIScene) { UIApplication.shared.isIdleTimerDisabled = true }
    func sceneDidEnterBackground(_ scene: UIScene) { UIApplication.shared.isIdleTimerDisabled = false }
    var window: UIWindow?
    private let phoneLocationManager = CLLocationManager()
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        DebugLogger.log("phone scene willConnect")
        phoneLocationManager.desiredAccuracy = kCLLocationAccuracyBest
        phoneLocationManager.requestWhenInUseAuthorization()
        phoneLocationManager.startUpdatingLocation()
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
    func sceneDidBecomeActive(_ scene: UIScene) { UIApplication.shared.isIdleTimerDisabled = true; NotificationCenter.default.post(name: Notification.Name("MagiciboxEnterForeground"), object: nil) }
    func sceneDidEnterBackground(_ scene: UIScene) { UIApplication.shared.isIdleTimerDisabled = false; NotificationCenter.default.post(name: Notification.Name("MagiciboxEnterBackground"), object: nil) }
    func sceneWillResignActive(_ scene: UIScene) { NotificationCenter.default.post(name: Notification.Name("MagiciboxResignActive"), object: nil) }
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


final class SampleBufferVideoCallView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var sampleBufferDisplayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

final class NoInputAccessoryWebView: WKWebView {
    override var inputAccessoryView: UIView? { nil }
}

final class MainCarPlayViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, CLLocationManagerDelegate, MKMapViewDelegate, AVPlayerViewControllerDelegate, AVPictureInPictureControllerDelegate {
    private var webView: WKWebView!
    private let keyboardBar = UIStackView()
    private var arabic = true
    private var searchText = ""
    private enum SearchTarget { case youtube, googleMaps }
    private var searchTarget: SearchTarget = .youtube
    private let searchLabel = UILabel()
    private let isCarPlay: Bool
    private let toolbar = UIStackView()
    private var mapView: WKWebView!
    private var mapLoaded = false
    private var mapWidth: NSLayoutConstraint!
    private var webLeadingFull: NSLayoutConstraint!
    private var webLeadingSplit: NSLayoutConstraint!
    private var playerLeadingFull: NSLayoutConstraint?
    private var playerLeadingSplit: NSLayoutConstraint?
    private var mapSwapped = false
    private let locationManager = CLLocationManager()
    private let mapBanner = UILabel()
    private var mapControls: UIStackView!
    private var goButton: UIButton!
    private var routeMapView: MKMapView!
    private let routeLabel = UILabel()
    private var activeRouteCoords: [CLLocationCoordinate2D] = []
    private var activeSteps: [(String, CLLocationCoordinate2D)] = []
    private var activeRouteDistance: Double = 0
    private var activeDestinationItem: MKMapItem?
    private var activeDestinationName = ""
    private var lastRerouteAt = Date.distantPast
    private var googleRouteTimer: Timer?
    private var googleRouteDestination = ""
    private var embedMapShown = false
    private var lastEmbedLocation: CLLocation?
    private var webNativeKeyboard = false
    private var splitButton: UIButton?
    private var channelPiPButton: UIButton?
    private var homeButton: UIButton?
    private var floatingPlayer = false
    private var tableLeadingFull: NSLayoutConstraint?
    private var tableLeadingSplit: NSLayoutConstraint?
    private var headerLeadingFull: NSLayoutConstraint?
    private var headerLeadingSplit: NSLayoutConstraint?
    private let turnBanner = UILabel()
    private let tripCard = UIView()
    private let arrivalValue = UILabel(); private let minutesValue = UILabel(); private let kmValue = UILabel()
    private var tripScrapeTimer: Timer?
    private var tripMinutes = 0.0; private var tripKm = 0.0; private var tripArrival = "--:--"
    private var tripSteps: [String] = []; private var tripStepIndex = 0
    private var tripStartKm = 0.0; private var tripStartLocation: CLLocation?
    private var openingCoordinate: CLLocationCoordinate2D?
    private var latestLocation: CLLocation?
    private var pendingDestination: String?
    private var lastDestination = ""
    private var waitingForFreshLocation = false
    private var lastDirectionsKey = ""
    private var lastDirectionsAt = Date.distantPast
    init(isCarPlay: Bool) { self.isCarPlay = isCarPlay; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        if isCarPlay { config.defaultWebpagePreferences.preferredContentMode = .mobile }
        let script = WKUserScript(source: "setInterval(function(){var b=document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button');if(b)b.click();var a=document.querySelector('.ad-showing video');if(a){a.muted=true;a.playbackRate=16;}document.querySelectorAll('a,button,ytm-button-renderer').forEach(function(e){var t=(e.textContent||'').trim();if(t.includes('فتح تطبيق')||t.includes('Open app')){e.style.setProperty('display','none','important');}});document.querySelectorAll('video').forEach(function(v){v.muted=(window.__isMuted===true);});if(document.activeElement&&(document.activeElement.tagName=='INPUT'||document.activeElement.tagName=='TEXTAREA')){window.webkit.messageHandlers.kb.postMessage('show');}},500);", injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.add(self, name: "kb")
        config.userContentController.addUserScript(script)
        webView = NoInputAccessoryWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = true
        webView.backgroundColor = .white; webView.isOpaque = true; webView.overrideUserInterfaceStyle = .light
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(webView)
        webLeadingFull = webView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        NSLayoutConstraint.activate([webView.topAnchor.constraint(equalTo: view.topAnchor), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor), webLeadingFull, webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        setupMap(); locationManager.delegate = self; locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation; locationManager.requestWhenInUseAuthorization(); locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.startUpdatingLocation()
        DebugLogger.log("loading youtube")
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!)); if isCarPlay { DispatchQueue.main.async { [weak self] in self?.showHome() } }
        NotificationCenter.default.addObserver(self, selector: #selector(enterBackgroundForPiP), name: Notification.Name("MagiciboxEnterBackground"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(enterForegroundFromPiP), name: Notification.Name("MagiciboxEnterForeground"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumeChannelAudio), name: Notification.Name("MagiciboxResignActive"), object: nil)
        setupKeyboard(); setupLogsButton(); if ProcessInfo.processInfo.arguments.contains("-showMap") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.toggleMap() } }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web fail \(error)") }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { DebugLogger.log("web provisional fail \(error)") }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DebugLogger.log("web finished \(webView.url?.absoluteString ?? "")")
        if webView === mapView {
            if searchTarget == .googleMaps && !keyboardBar.isHidden { syncGoogleMapsSearch() }
            return
        }
        webView.evaluateJavaScript("document.querySelectorAll('a,button').forEach(function(e){if(e.textContent.includes('فتح تطبيق')||e.textContent.includes('Open app'))e.style.display='none';});", completionHandler: nil); if !mapView.isHidden { fillVideo() }
    }
    private func makeButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let icons = ["Search":"magnifyingglass","Home":"house.fill","Map":"map.fill","Full":"arrow.up.left.and.arrow.down.right","Back":"chevron.backward","Reload":"arrow.clockwise","Prev":"backward.fill","Next":"forward.fill","AddFav":"star","Favs":"star.fill","DelFav":"trash","Dest":"mappin.and.ellipse","Swap":"arrow.left.arrow.right","Close":"xmark","FillSide":"rectangle.expand.vertical","SignIn":"person.crop.circle","Logs":"doc.text","Web":"globe","Xtream":"tv.fill"]
        var cfg = UIButton.Configuration.filled(); cfg.baseBackgroundColor = UIColor(white: 0.45, alpha: 1); cfg.baseForegroundColor = .white; cfg.cornerStyle = .medium
        if let icon = icons[title] { cfg.image = UIImage(systemName: icon) } else { cfg.title = title }
        let b = UIButton(configuration: cfg); b.titleLabel?.adjustsFontSizeToFitWidth = true; b.titleLabel?.minimumScaleFactor = 0.6
        b.addAction(UIAction { _ in action() }, for: .touchUpInside); return b
    }
    private func setupLogsButton() {
        toolbar.axis = .horizontal; toolbar.spacing = 4; toolbar.distribution = .fillEqually; toolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)
        toolbar.backgroundColor = UIColor.black.withAlphaComponent(0.55); toolbar.layer.cornerRadius = 24; toolbar.isLayoutMarginsRelativeArrangement = true; toolbar.layoutMargins = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        NSLayoutConstraint.activate([toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10), toolbar.centerXAnchor.constraint(equalTo: view.centerXAnchor), toolbar.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.72), toolbar.heightAnchor.constraint(equalToConstant: 56)])
        toolbar.addArrangedSubview(makeButton("Search") { [weak self] in self?.toggleSearchKeyboard() })
        toolbar.addArrangedSubview(makeButton("Home") { [weak self] in self?.channelActive = false; self?.playerVC?.player?.pause(); self?.playerVC?.player?.replaceCurrentItem(with: nil); self?.channelBackBtn?.isHidden = true; self?.refreshBtn?.isHidden = true; self?.playerVC?.view.isHidden = true; self?.showHome() })
        if isCarPlay { toolbar.addArrangedSubview(makeButton("Web") { [weak self] in self?.showWebsites() }); toolbar.addArrangedSubview(makeButton("Xtream") { [weak self] in self?.showXtream() }) }
        if isCarPlay { let mapBtn = makeButton("Map") { [weak self] in self?.toggleMap() }; mapBtn.backgroundColor = .systemGreen; toolbar.addArrangedSubview(mapBtn); toolbar.addArrangedSubview(makeButton("Full") { [weak self] in if self?.mapView.isHidden == false { self?.fillVideo(); return }; self?.webView.evaluateJavaScript("var v=document.querySelector('video');if(v){v.play();if(v.webkitEnterFullscreen)v.webkitEnterFullscreen();else if(v.requestFullscreen)v.requestFullscreen();}", completionHandler: nil) }) }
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
        }
        let handle = UIButton(type: .system); handle.setImage(UIImage(systemName: "ellipsis.circle.fill"), for: .normal); handle.tintColor = UIColor(white: 0.65, alpha: 1); handle.backgroundColor = UIColor.black.withAlphaComponent(0.45); handle.layer.cornerRadius = 22; handle.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(handle)
        NSLayoutConstraint.activate([handle.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12), handle.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12), handle.widthAnchor.constraint(equalToConstant: 44), handle.heightAnchor.constraint(equalToConstant: 44)])
        handle.addAction(UIAction { [weak self] _ in self?.showToolbar() }, for: .touchUpInside)
        if isCarPlay {
            let split = UIButton(type: .system); split.setTitleColor(.white, for: .normal); split.titleLabel?.font = .boldSystemFont(ofSize: 13); split.backgroundColor = UIColor(white: 0.15, alpha: 0.95); split.layer.cornerRadius = 22; split.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(split); splitButton = split
            NSLayoutConstraint.activate([split.centerYAnchor.constraint(equalTo: view.centerYAnchor), split.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8), split.widthAnchor.constraint(equalToConstant: 44), split.heightAnchor.constraint(equalToConstant: 44)])
            styleSideButton(split, title: "Split", symbol: "rectangle.split.2x1.fill"); split.addAction(UIAction { [weak self] _ in self?.toggleMap() }, for: .touchUpInside)
            let pip = UIButton(type: .system); pip.setTitleColor(.white, for: .normal); pip.titleLabel?.font = .boldSystemFont(ofSize: 15); pip.backgroundColor = UIColor(white: 0.15, alpha: 0.95); pip.layer.cornerRadius = 22; pip.translatesAutoresizingMaskIntoConstraints = false; pip.isHidden = true; view.addSubview(pip); channelPiPButton = pip
            NSLayoutConstraint.activate([pip.bottomAnchor.constraint(equalTo: split.topAnchor, constant: -10), pip.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8), pip.widthAnchor.constraint(equalToConstant: 44), pip.heightAnchor.constraint(equalToConstant: 44)])
            styleSideButton(pip, title: "PiP", symbol: "pip.fill"); pip.addAction(UIAction { [weak self] _ in self?.toggleFloatingPlayer() }, for: .touchUpInside)
            let home = UIButton(type: .system); home.setTitleColor(.white, for: .normal); home.titleLabel?.font = .boldSystemFont(ofSize: 13); home.backgroundColor = UIColor(white: 0.15, alpha: 0.95); home.layer.cornerRadius = 22; home.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(home); homeButton = home
            NSLayoutConstraint.activate([home.topAnchor.constraint(equalTo: split.bottomAnchor, constant: 10), home.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8), home.widthAnchor.constraint(equalToConstant: 44), home.heightAnchor.constraint(equalToConstant: 44)])
            styleSideButton(home, title: "Home", symbol: "house.fill"); home.addAction(UIAction { [weak self] _ in self?.channelActive = false; self?.playerVC?.player?.pause(); self?.playerVC?.view.isHidden = true; self?.showHome() }, for: .touchUpInside)
        }
        showToolbar()
        searchLabel.textColor = .white; searchLabel.backgroundColor = UIColor(white: 0.15, alpha: 1); searchLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchLabel)
        NSLayoutConstraint.activate([searchLabel.bottomAnchor.constraint(equalTo: keyboardBar.topAnchor, constant: -8), searchLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), searchLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16), searchLabel.heightAnchor.constraint(equalToConstant: 24)])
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
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.userContentController.addUserScript(WKUserScript(source: "setInterval(function(){document.querySelectorAll('video,audio').forEach(function(m){m.muted=(window.__isMuted===true);});},500);", injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        config.userContentController.addUserScript(WKUserScript(source: """
        setInterval(function(){
          function shown(e){var r=e.getBoundingClientRect(),s=getComputedStyle(e);return r.width>0&&r.height>0&&s.display!=='none'&&s.visibility!=='hidden';}
          var inputs=Array.from(document.querySelectorAll('input')).filter(function(e){return shown(e)&&e.id!=='searchboxinput';});
          if(inputs.length>=2){
            var origin=inputs[0],destination=inputs[inputs.length-1],branch=origin;
            while(branch.parentElement&&!branch.parentElement.contains(destination))branch=branch.parentElement;
            branch.style.setProperty('display','none','important');
            origin.style.setProperty('display','none','important');
          }
          document.querySelectorAll('button,[role=button]').forEach(function(e){
            var t=((e.innerText||e.textContent||'')+' '+(e.getAttribute('aria-label')||'')).trim();
            if(/Reverse starting point|Swap starting point|Add destination|Add stop/i.test(t))e.style.setProperty('display','none','important');
          });
        },200);
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        mapView = NoInputAccessoryWebView(frame: .zero, configuration: config)
        mapView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        mapView.translatesAutoresizingMaskIntoConstraints = false; mapView.isHidden = true
        mapView.navigationDelegate = self; mapView.uiDelegate = self
        mapView.isUserInteractionEnabled = true
        mapView.backgroundColor = .white; mapView.isOpaque = true; mapView.overrideUserInterfaceStyle = .light
        mapView.scrollView.contentInsetAdjustmentBehavior = .never
        mapView.pageZoom = 0.65
        view.addSubview(mapView)
        mapWidth = mapView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.30)
        webLeadingSplit = webView.leadingAnchor.constraint(equalTo: mapView.trailingAnchor)
        NSLayoutConstraint.activate([mapView.topAnchor.constraint(equalTo: view.topAnchor), mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor), mapView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), mapWidth])
        mapBanner.text = "Enable location on iPhone"; mapBanner.textColor = .white; mapBanner.backgroundColor = UIColor.black.withAlphaComponent(0.7); mapBanner.textAlignment = .center; mapBanner.numberOfLines = 2; mapBanner.font = .boldSystemFont(ofSize: 17); mapBanner.isUserInteractionEnabled = false; mapBanner.isHidden = true; mapBanner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapBanner)
        NSLayoutConstraint.activate([mapBanner.topAnchor.constraint(equalTo: mapView.topAnchor), mapBanner.leadingAnchor.constraint(equalTo: mapView.leadingAnchor), mapBanner.trailingAnchor.constraint(equalTo: mapView.trailingAnchor), mapBanner.heightAnchor.constraint(equalToConstant: 48)])
        mapControls = UIStackView(); mapControls.axis = .horizontal; mapControls.spacing = 4; mapControls.isHidden = true; mapControls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapControls)
        NSLayoutConstraint.activate([mapControls.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8), mapControls.leadingAnchor.constraint(equalTo: mapView.leadingAnchor, constant: 8)])
        mapControls.addArrangedSubview(makeButton("Dest") { [weak self] in self?.activeRouteCoords = []; self?.activeSteps = []; self?.routeMapView.setUserTrackingMode(.none, animated: false); self?.routeMapView.isHidden = true; self?.routeLabel.isHidden = true; self?.stopGoogleRoute(); self?.goButton.isHidden = false; self?.restoreGoogleSearchPage(); self?.openGoogleMapsSearchKeyboard() })
        mapControls.addArrangedSubview(makeButton("Swap") { [weak self] in self?.swapMap() })
        mapControls.addArrangedSubview(makeButton("FillSide") { [weak self] in self?.fillVideo() })
        mapControls.addArrangedSubview(makeButton("PiP") { [weak self] in self?.toggleFloatingWeb() })
        mapControls.addArrangedSubview(makeButton("Close") { [weak self] in self?.toggleMap() })
        var goConfig = UIButton.Configuration.filled()
        goConfig.title = "Go"
        goConfig.baseBackgroundColor = .systemGreen
        goConfig.baseForegroundColor = .white
        goConfig.cornerStyle = .capsule
        goButton = UIButton(configuration: goConfig)
        goButton.isHidden = true
        goButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(goButton)
        NSLayoutConstraint.activate([goButton.bottomAnchor.constraint(equalTo: mapControls.topAnchor, constant: -8), goButton.leadingAnchor.constraint(equalTo: mapView.leadingAnchor, constant: 8), goButton.widthAnchor.constraint(equalToConstant: 120), goButton.heightAnchor.constraint(equalToConstant: 52)])
        goButton.addAction(UIAction { [weak self] _ in self?.startGoogleNavigation() }, for: .touchUpInside)
        routeMapView = MKMapView(); routeMapView.translatesAutoresizingMaskIntoConstraints = false; routeMapView.isHidden = true
        routeMapView.showsUserLocation = true; routeMapView.showsTraffic = true; routeMapView.delegate = self
        view.addSubview(routeMapView)
        NSLayoutConstraint.activate([routeMapView.topAnchor.constraint(equalTo: mapView.topAnchor), routeMapView.bottomAnchor.constraint(equalTo: mapView.bottomAnchor), routeMapView.leadingAnchor.constraint(equalTo: mapView.leadingAnchor), routeMapView.trailingAnchor.constraint(equalTo: mapView.trailingAnchor)])
        routeLabel.textColor = .white; routeLabel.backgroundColor = UIColor.black.withAlphaComponent(0.75); routeLabel.textAlignment = .center
        routeLabel.numberOfLines = 3; routeLabel.font = .boldSystemFont(ofSize: 17); routeLabel.isHidden = true; routeLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(routeLabel)
        NSLayoutConstraint.activate([routeLabel.topAnchor.constraint(equalTo: routeMapView.topAnchor), routeLabel.leadingAnchor.constraint(equalTo: routeMapView.leadingAnchor), routeLabel.trailingAnchor.constraint(equalTo: routeMapView.trailingAnchor), routeLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 56)])
        turnBanner.textColor = .white; turnBanner.backgroundColor = UIColor(red: 0.05, green: 0.45, blue: 0.35, alpha: 0.95); turnBanner.textAlignment = .center
        turnBanner.numberOfLines = 2; turnBanner.font = .boldSystemFont(ofSize: 20); turnBanner.isHidden = true; turnBanner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(turnBanner)
        NSLayoutConstraint.activate([turnBanner.topAnchor.constraint(equalTo: mapView.topAnchor), turnBanner.leadingAnchor.constraint(equalTo: mapView.leadingAnchor), turnBanner.trailingAnchor.constraint(equalTo: mapView.trailingAnchor), turnBanner.heightAnchor.constraint(greaterThanOrEqualToConstant: 64)])
        tripCard.backgroundColor = UIColor.black.withAlphaComponent(0.72); tripCard.layer.cornerRadius = 20; tripCard.layer.shadowColor = UIColor.black.cgColor; tripCard.layer.shadowOpacity = 0.35; tripCard.layer.shadowRadius = 10; tripCard.layer.shadowOffset = CGSize(width: 0, height: 3); tripCard.isHidden = true; tripCard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tripCard)
        NSLayoutConstraint.activate([tripCard.leadingAnchor.constraint(equalTo: mapView.leadingAnchor, constant: 24), tripCard.trailingAnchor.constraint(equalTo: mapView.trailingAnchor, constant: -24), tripCard.bottomAnchor.constraint(equalTo: mapControls.topAnchor, constant: -14), tripCard.heightAnchor.constraint(equalToConstant: 60)])
        let tripStack = UIStackView(); tripStack.axis = .horizontal; tripStack.distribution = .fillEqually; tripStack.translatesAutoresizingMaskIntoConstraints = false
        tripCard.addSubview(tripStack)
        NSLayoutConstraint.activate([tripStack.topAnchor.constraint(equalTo: tripCard.topAnchor), tripStack.bottomAnchor.constraint(equalTo: tripCard.bottomAnchor), tripStack.leadingAnchor.constraint(equalTo: tripCard.leadingAnchor), tripStack.trailingAnchor.constraint(equalTo: tripCard.trailingAnchor)])
        for (value, caption) in [(arrivalValue, "arrival"), (minutesValue, "min"), (kmValue, "km")] {
            let column = UIStackView(); column.axis = .vertical; column.alignment = .center; column.distribution = .fillEqually
            value.textColor = .white; value.font = .boldSystemFont(ofSize: 26); value.textAlignment = .center; value.text = "--"; value.adjustsFontSizeToFitWidth = true; value.minimumScaleFactor = 0.6; value.numberOfLines = 1
            let cap = UILabel(); cap.text = caption; cap.textColor = .white; cap.font = .systemFont(ofSize: 15); cap.textAlignment = .center
            column.addArrangedSubview(value); column.addArrangedSubview(cap); tripStack.addArrangedSubview(column)
        }
    }
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let line = overlay as? MKPolyline {
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = .systemBlue; renderer.lineWidth = 7
            return renderer
        }
        return MKOverlayRenderer(overlay: overlay)
    }
    private func freshLocation() -> CLLocation? {
        let candidate = latestLocation ?? locationManager.location
        guard let loc = candidate, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 200, abs(loc.timestamp.timeIntervalSinceNow) <= 60 else { return nil }
        return loc
    }
    private func currentLocationOrigin() -> String {
        if let c = (freshLocation() ?? latestLocation ?? locationManager.location)?.coordinate { return "\(c.latitude),\(c.longitude)" }
        if let c = openingCoordinate { return "\(c.latitude),\(c.longitude)" }
        return "Current Location"
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0 else { return }
        latestLocation = loc; openingCoordinate = loc.coordinate
        updateNavigationLabel(location: loc)
        if !googleRouteDestination.isEmpty, tripStartKm > 0, let start = tripStartLocation {
            let travelledKm = loc.distance(from: start) / 1000
            let remaining = max(0, tripStartKm - travelledKm)
            if remaining < tripKm { tripKm = remaining }
            if tripStartKm > 0 { tripMinutes = max(0, tripMinutes * remaining / tripStartKm) }
            let currentStep = tripSteps.indices.contains(tripStepIndex) ? tripSteps[tripStepIndex] : ""
            var stepKm = 0.3
            if let range = currentStep.range(of: #"([0-9]+(?:\.[0-9]+)?)\s*(km|m|كم|م)"#, options: .regularExpression) {
                let token = String(currentStep[range])
                let value = Double(token.filter { $0.isNumber || $0 == "." }) ?? 0.3
                stepKm = (token.contains("km") || token.contains("كم")) ? value : value / 1000
            }
            if travelledKm >= stepKm, tripStepIndex + 1 < tripSteps.count { tripStepIndex += 1; tripStartLocation = loc; tripStartKm = tripKm }
            updateTripUI()
        }
        guard waitingForFreshLocation, abs(loc.timestamp.timeIntervalSinceNow) <= 60 else { return }
        waitingForFreshLocation = false
        if let destination = pendingDestination { pendingDestination = nil; loadDirections(destination: destination) }
        else { startGoogleNavigation(force: true) }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard waitingForFreshLocation else { return }
        waitingForFreshLocation = false
        if let destination = pendingDestination { pendingDestination = nil; loadDirections(destination: destination) }
        else { startGoogleNavigation(force: true) }
    }
    private func enlargeMapForDirections() {
        if !mapSwapped { swapMap() }
    }
    private func loadDirections(destination: String) {
        enlargeMapForDirections()
        lastDestination = destination
        lastDirectionsKey = currentLocationOrigin() + "|" + destination
        lastDirectionsAt = Date()
        goButton.isHidden = true
        routeMapView.isHidden = true; routeLabel.isHidden = true
        googleRouteDestination = destination; embedMapShown = false
        tripMinutes = 0; tripKm = 0; tripStartKm = 0; tripArrival = "--:--"; tripSteps = []; tripStepIndex = 0
        loadGoogleWebDirections(destination: destination)
        tripScrapeTimer?.invalidate()
        tripScrapeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.scrapeGoogleTrip() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.scrapeGoogleTrip() }
        googleRouteTimer?.invalidate()
        googleRouteTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self = self, !self.mapView.isHidden, !self.googleRouteDestination.isEmpty else { return }
            if self.embedMapShown { if let loc = self.latestLocation, self.lastEmbedLocation == nil || loc.distance(from: self.lastEmbedLocation!) >= 250 { self.loadEmbedRouteMap() } } else { self.loadGoogleWebDirections(destination: self.googleRouteDestination) }
        }
        view.bringSubviewToFront(mapControls)
    }
    private func loadGoogleWebDirections(destination: String) {
        if destination.hasPrefix("http") { return }
        routeMapView.isHidden = true; routeLabel.isHidden = true
        mapView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encodedDestination = destination.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let encodedOrigin = currentLocationOrigin().addingPercentEncoding(withAllowedCharacters: allowed) ?? "Current%20Location"
        mapView.pageZoom = 1.0
        mapView.load(URLRequest(url: URL(string: "https://www.google.com/maps/dir/?api=1&origin=\(encodedOrigin)&destination=\(encodedDestination)&travelmode=driving&hl=en&dirflg=d")!))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.mapView.evaluateJavaScript("setInterval(function(){document.querySelectorAll('a,button,div').forEach(function(e){var t=(e.textContent||'').trim();if(t==='Open in the app'||t==='Start'){e.style.setProperty('display','none','important');}});},500);", completionHandler: nil)
        }
    }
    private func loadEmbedRouteMap() {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let dest = googleRouteDestination.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let origin = currentLocationOrigin().addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let src = "https://maps.google.com/maps?saddr=\(origin)&daddr=\(dest)&dirflg=d&hl=en&z=16&output=embed"
        let html = "<html><head><meta name=viewport content='width=device-width,initial-scale=1'></head><body style='margin:0'><iframe src='\(src)' style='border:0;width:100vw;height:100vh' loading='lazy'></iframe></body></html>"
        lastEmbedLocation = latestLocation
        mapView.loadHTMLString(html, baseURL: URL(string: "https://www.google.com"))
    }
    private func restoreGoogleSearchPage() {
        mapView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        if let c = openingCoordinate {
            mapView.load(URLRequest(url: URL(string: "https://www.google.com/maps/@\(c.latitude),\(c.longitude),15z?hl=en")!))
        } else {
            mapView.load(URLRequest(url: URL(string: "https://www.google.com/maps?hl=en")!))
        }
    }
    private func scrapeGoogleTrip() {
        let js = #"""
        (function(){
          var text=(document.body?document.body.innerText:'').replace(/[٠-٩]/g,function(c){return '٠١٢٣٤٥٦٧٨٩'.indexOf(c);}).replace(/٫/g,'.');
          var pair=text.match(/(\d+)\s*(?:min|دقيقة|دقائق)\s*\(?\s*([\d.]+)\s*(?:km|كم)/i)||text.match(/([\d.]+)\s*(?:km|كم)[^\n]{0,30}?(\d+)\s*(?:min|دقيقة|دقائق)/i);
          var hr=text.match(/(\d+)\s*(?:hr|ساعة|ساعات)/i); var min=pair?(pair[0].match(/(\d+)\s*(?:min|دقيقة|دقائق)/i)):text.match(/(\d+)\s*(?:min|دقيقة|دقائق)/i); if(hr&&min){min[1]=String(parseInt(hr[1])*60+parseInt(min[1]));}
          var km=pair?(pair[0].match(/([\d.]+)\s*(?:km|كم)/i)):text.match(/([\d.]+)\s*(?:km|كم)/i);
          var arr=text.match(/(?:Arrive|الوصول)\s*:?\s*([0-9]{1,2}:[0-9]{2}\s*(?:AM|PM|ص|م)?)/i);
          var driving=Array.from(document.querySelectorAll('button,a,[role=button]')).find(function(e){var t=((e.getAttribute('aria-label')||'')+' '+(e.textContent||'')).trim();return /(Driving|بالسيارة|القيادة)/i.test(t)&&t.length<40;});
          if(driving&&!window.__drivingForced){window.__drivingForced=true;driving.click();}
          var btn=Array.from(document.querySelectorAll('button,a,[role=button],div')).find(function(e){var t=(e.textContent||'').trim();return /(Steps|Preview|Details|الخطوات|معاينة|التفاصيل)/i.test(t)&&t.length<30;});
          if(btn&&!window.__stepsOpened){window.__stepsOpened=true;btn.click();}
          if(!window.__groupOpened){var grp=Array.from(document.querySelectorAll('button,a,[role=button],div')).find(function(e){var t=(e.textContent||'').trim();return /^Take .+ to .+/.test(t)&&t.length<160;}); if(grp){window.__groupOpened=true;grp.click();}}
          var scriptText=Array.from(document.querySelectorAll('script')).map(function(e){return e.textContent||'';}).join(' ');
          var scriptSteps=[]; var re=/(Turn (?:left|right)[^"]{0,80}|Head (?:north|south|east|west|toward)[^"]{0,80}|Continue (?:on|onto|straight)[^"]{0,80}|Merge onto[^"]{0,80}|Take the[^"]{0,80}|Keep (?:left|right)[^"]{0,80}|At the roundabout[^"]{0,80})/g; var m; while((m=re.exec(scriptText))&&scriptSteps.length<12){scriptSteps.push(m[1]);}
          var domSteps=scriptSteps.concat(Array.from(document.querySelectorAll('[aria-label],div,span,li')).map(function(e){return ((e.getAttribute&&e.getAttribute('aria-label'))||e.textContent||'').trim();})); var steps=(text.split('\n').concat(domSteps)).map(function(x){return x.trim();}).filter(function(x){return /(Turn (left|right)|Head (north|south|east|west|toward)|Continue (on|onto|straight)|Merge onto|Take the|Keep (left|right)|At the roundabout|اتجه|اسلك|استمر|ادخل|مخرج|دوار)/i.test(x)&&x.length<110;});
          document.querySelectorAll('a,button,div').forEach(function(e){var t=(e.textContent||'').trim();if(t==='Open in the app'||t==='Open in App'||t==='Use the app'||t==='Start'||t==='الفتح في التطبيق'||t==='استخدم التطبيق'){e.style.setProperty('display','none','important');}});
          return [min?min[1]:'',km?km[1]:'',arr?arr[1]:'',steps.slice(0,12).join('~')].join('|');
        })()
        """#
        mapView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self, let raw = result as? String else { return }
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 4 else { return }
            if let m = Double(parts[0]) { self.tripMinutes = m }
            if let k = Double(parts[1]) { self.tripKm = k; if self.tripStartKm == 0 { self.tripStartKm = k; self.tripStartLocation = self.latestLocation } }
            if !parts[2].isEmpty { self.tripArrival = parts[2] }
            var seen = Set<String>(); let steps = parts[3].split(separator: "~").map(String.init).filter { !$0.isEmpty && seen.insert($0).inserted }
            if !steps.isEmpty && steps != self.tripSteps { self.tripSteps = steps; self.tripStepIndex = 0 }
            if !steps.isEmpty && self.tripMinutes > 0 && self.tripKm > 0 && !self.embedMapShown { self.embedMapShown = true; self.loadEmbedRouteMap() }
            self.updateTripUI()
        }
    }
    private func updateTripUI() {
        if tripMinutes == 0 && tripKm > 0 { tripMinutes = max(1, Int((tripKm * 1.6).rounded())) }
        guard !googleRouteDestination.isEmpty, !mapView.isHidden else { return }
        turnBanner.isHidden = false; tripCard.isHidden = false
        view.bringSubviewToFront(turnBanner); view.bringSubviewToFront(tripCard); view.bringSubviewToFront(mapControls)
        var step = tripSteps.indices.contains(tripStepIndex) ? tripSteps[tripStepIndex] : "Continue"
        step = step.replacingOccurrences(of: "Turn Turn", with: "Turn").replacingOccurrences(of: "leftleft", with: "left").replacingOccurrences(of: "onto onto", with: "onto").replacingOccurrences(of: "Head toward Head toward", with: "Head toward")
        let arrow = (step.localizedCaseInsensitiveContains("right") || step.contains("يمين")) ? "\u{21B1}" : ((step.localizedCaseInsensitiveContains("left") || step.contains("يسار")) ? "\u{21B0}" : "\u{2191}")
        turnBanner.text = "\(arrow) \(step)"
        if tripArrival == "--:--" || tripArrival.isEmpty {
            let formatter = DateFormatter(); formatter.dateFormat = "HH:mm"
            arrivalValue.text = formatter.string(from: Date().addingTimeInterval(tripMinutes * 60))
        } else {
            arrivalValue.text = tripArrival.replacingOccurrences(of: " AM", with: "").replacingOccurrences(of: " PM", with: "")
        }
        minutesValue.text = tripMinutes > 0 ? String(Int(tripMinutes.rounded())) : "--"
        kmValue.text = tripKm > 0 ? String(format: "%.1f", tripKm) : "--"
    }
    private func stopGoogleRoute() {
        googleRouteTimer?.invalidate(); googleRouteTimer = nil
        tripScrapeTimer?.invalidate(); tripScrapeTimer = nil
        googleRouteDestination = ""
        turnBanner.isHidden = true; tripCard.isHidden = true
    }
    private func calculateRoute(to destinationItem: MKMapItem, name: String, alternatives: [MKMapItem] = [], attempt: Int = 0) {
        guard let origin = (freshLocation() ?? latestLocation ?? locationManager.location)?.coordinate ?? openingCoordinate else {
            showRouteError("No current location", fallback: name); return
        }
        let dest = destinationItem.placemark.coordinate
        let urlString = "https://router.project-osrm.org/route/v1/driving/\(origin.longitude),\(origin.latitude);\(dest.longitude),\(dest.latitude)?overview=full&geometries=geojson&steps=true"
        guard let url = URL(string: urlString) else { showRouteError("Bad route URL", fallback: name); return }
        var request = URLRequest(url: url); request.timeoutInterval = 20
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let routes = json["routes"] as? [[String: Any]],
                      let route = routes.first,
                      let geometry = route["geometry"] as? [String: Any],
                      let rawCoords = geometry["coordinates"] as? [[Double]], rawCoords.count > 1 else {
                    DebugLogger.log("osrm fail to=[\(name)] error=\(String(describing: error))")
                    if let next = alternatives.first {
                        self.calculateRoute(to: next, name: next.name ?? name, alternatives: Array(alternatives.dropFirst()))
                    } else {
                        self.showRouteError("Route failed: \(error?.localizedDescription ?? "no route")", fallback: name)
                    }
                    return
                }
                let coords = rawCoords.compactMap { pair -> CLLocationCoordinate2D? in
                    pair.count >= 2 ? CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0]) : nil
                }
                var steps: [(String, CLLocationCoordinate2D)] = []
                if let legs = route["legs"] as? [[String: Any]], let leg = legs.first, let rawSteps = leg["steps"] as? [[String: Any]] {
                    for step in rawSteps {
                        let maneuver = step["maneuver"] as? [String: Any] ?? [:]
                        let type = maneuver["type"] as? String ?? ""
                        let modifier = maneuver["modifier"] as? String ?? ""
                        let road = step["name"] as? String ?? ""
                        let loc = maneuver["location"] as? [Double] ?? []
                        let coord = loc.count >= 2 ? CLLocationCoordinate2D(latitude: loc[1], longitude: loc[0]) : dest
                        let verb: String
                        switch type {
                        case "depart": verb = "Head"
                        case "arrive": verb = "Arrive"
                        case "turn", "end of road", "fork", "merge", "on ramp", "off ramp": verb = "Turn \(modifier)"
                        case "roundabout", "rotary": verb = "Roundabout \(modifier)"
                        case "continue", "new name": verb = "Continue"
                        default: verb = type.isEmpty ? "Continue" : type
                        }
                        steps.append((road.isEmpty ? verb : "\(verb) - \(road)", coord))
                    }
                }
                let distance = route["distance"] as? Double ?? 0
                let duration = route["duration"] as? Double ?? 0
                self.activeRouteCoords = coords; self.activeSteps = steps; self.activeRouteDistance = distance
                self.activeDestinationItem = destinationItem; self.activeDestinationName = name
                self.routeMapView.removeOverlays(self.routeMapView.overlays)
                self.routeMapView.removeAnnotations(self.routeMapView.annotations.filter { !($0 is MKUserLocation) })
                self.routeMapView.addOverlay(MKPolyline(coordinates: coords, count: coords.count))
                let pin = MKPointAnnotation(); pin.coordinate = dest; pin.title = name
                self.routeMapView.addAnnotation(pin)
                let minutes = Int((duration / 60).rounded())
                self.routeLabel.text = "\(minutes) min - \(String(format: "%.1f", distance / 1000)) km\n\(steps.first?.0 ?? "")"
                let camera = MKMapCamera(lookingAtCenter: origin, fromDistance: 900, pitch: 45, heading: self.latestLocation?.course ?? 0)
                self.routeMapView.setCamera(camera, animated: true)
                self.routeMapView.setUserTrackingMode(.followWithHeading, animated: true)
                self.locationManager.startUpdatingLocation()
                DebugLogger.log("osrm route ok \(minutes)min \(distance / 1000)km points=\(coords.count) to \(name)")
            }
        }.resume()
    }
    private func showRouteError(_ message: String, fallback: String) {
        routeMapView.isHidden = false; routeLabel.isHidden = false
        routeLabel.text = message
        view.bringSubviewToFront(routeMapView); view.bringSubviewToFront(routeLabel)
        view.bringSubviewToFront(mapControls); view.bringSubviewToFront(goButton)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self = self, self.activeRouteCoords.isEmpty else { return }
            self.loadEmbedFallback(destination: fallback)
        }
    }
    private func updateNavigationLabel(location: CLLocation) {
        guard !activeRouteCoords.isEmpty, !routeMapView.isHidden else { return }
        let destination = activeDestinationItem?.placemark.coordinate
        let remainingKm = destination.map { location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) / 1000 } ?? activeRouteDistance / 1000
        let nextStep = activeSteps.first(where: { step in
            location.distance(from: CLLocation(latitude: step.1.latitude, longitude: step.1.longitude)) > 40
        })?.0 ?? activeSteps.last?.0 ?? ""
        routeLabel.text = "\(String(format: "%.1f", remainingKm)) km to \(activeDestinationName)\n\(nextStep)"
        var nearest = Double.greatestFiniteMagnitude
        for c in activeRouteCoords {
            nearest = min(nearest, location.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)))
        }
        if nearest > 90, Date().timeIntervalSince(lastRerouteAt) > 30, let item = activeDestinationItem {
            lastRerouteAt = Date()
            DebugLogger.log("reroute off-route \(Int(nearest))m")
            calculateRoute(to: item, name: activeDestinationName)
        }
    }
    private func loadEmbedFallback(destination: String) {
        if destination.hasPrefix("http") {
            routeLabel.text = "Choose a destination first"
            DebugLogger.log("embed fallback blocked url destination")
            return
        }
        routeMapView.isHidden = true; routeLabel.isHidden = true
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encodedDestination = destination.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let encodedOrigin = currentLocationOrigin().addingPercentEncoding(withAllowedCharacters: allowed) ?? "Current%20Location"
        let src = "https://maps.google.com/maps?saddr=\(encodedOrigin)&daddr=\(encodedDestination)&dirflg=d&hl=en&layer=t&ll=\(encodedOrigin)&z=16&output=embed"
        let html = "<html><head><meta name=viewport content='width=device-width,initial-scale=1'><style>html,body{margin:0;padding:0;height:100%}iframe{border:0;width:100%;height:100%}</style></head><body><iframe src='\(src)'></iframe></body></html>"
        mapView.pageZoom = 1.0
        mapView.loadHTMLString(html, baseURL: URL(string: "https://maps.google.com/"))
    }
    private func startGoogleNavigation(force: Bool = false) {
        enlargeMapForDirections()
        if !force && freshLocation() == nil {
            waitingForFreshLocation = true; pendingDestination = nil
            locationManager.requestLocation()
            return
        }
        let js = """
        (function(){
          function shown(e){var r=e.getBoundingClientRect(),s=getComputedStyle(e);return r.width>0&&r.height>0&&s.display!=='none'&&s.visibility!=='hidden';}
          var inputs=Array.from(document.querySelectorAll('input')).filter(function(e){return shown(e)&&e.id!=='searchboxinput'&&e.value.trim();});
          if(inputs.length)return inputs[inputs.length-1].value.trim()+'|'+location.href;
          var search=document.querySelector('#searchboxinput');
          if(search&&search.value.trim())return search.value.trim()+'|'+location.href;
          var title=document.querySelector('h1');
          return (title?title.textContent.trim():'')+'|'+location.href;
        })()
        """
        mapView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self else { return }
            let raw = (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pieces = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let extracted = pieces.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let pageURL = pieces.count > 1 ? pieces[1] : ""
            var destination = extracted.isEmpty ? self.lastDestination : extracted
            if let regex = try? NSRegularExpression(pattern: "!3d(-?[0-9.]+)!4d(-?[0-9.]+)"),
               let match = regex.firstMatch(in: pageURL, range: NSRange(pageURL.startIndex..., in: pageURL)),
               let latRange = Range(match.range(at: 1), in: pageURL),
               let lngRange = Range(match.range(at: 2), in: pageURL) {
                destination = "\(pageURL[latRange]),\(pageURL[lngRange])"
            }
            DebugLogger.log("go extracted=[\(extracted)] destination=[\(destination)] url=[\(pageURL)]")
            if !destination.isEmpty && !destination.hasPrefix("http") { self.loadDirections(destination: destination) }
        }
    }
    private func toggleMap() {
        let show = mapView.isHidden
        mapView.isHidden = !show; mapControls.isHidden = !show; goButton.isHidden = !show || !googleRouteDestination.isEmpty
        webLeadingFull.isActive = !show; webLeadingSplit.isActive = show
        playerLeadingFull?.isActive = !show; playerLeadingSplit?.isActive = show
        tableLeadingFull?.isActive = !show; tableLeadingSplit?.isActive = show
        headerLeadingFull?.isActive = !show; headerLeadingSplit?.isActive = show
        if show { view.bringSubviewToFront(mapView) }
        mapBanner.isHidden = !(show && locationManager.authorizationStatus != .authorizedWhenInUse && locationManager.authorizationStatus != .authorizedAlways)
        if show {
            openingCoordinate = locationManager.location?.coordinate ?? openingCoordinate
            searchTarget = .googleMaps
            if !mapLoaded {
                mapLoaded = true
                if let c = openingCoordinate {
                    mapView.load(URLRequest(url: URL(string: "https://www.google.com/maps/@\(c.latitude),\(c.longitude),15z?hl=en")!))
                } else {
                    mapView.load(URLRequest(url: URL(string: "https://www.google.com/maps?hl=en")!))
                }
            }
            locationManager.startUpdatingLocation()
            view.bringSubviewToFront(mapControls); view.bringSubviewToFront(goButton); view.bringSubviewToFront(mapBanner); view.bringSubviewToFront(toolbar)
            if !keyboardBar.isHidden { view.bringSubviewToFront(searchLabel); view.bringSubviewToFront(keyboardBar) }
        } else {
            stopGoogleRoute(); activeRouteCoords = []; activeSteps = []; routeMapView.setUserTrackingMode(.none, animated: false)
            routeMapView.isHidden = true; routeLabel.isHidden = true
            searchTarget = .youtube
            searchText = ""; searchLabel.text = ""
            keyboardBar.isHidden = true; searchLabel.isHidden = true
        }
        updateSplitAudio()
        view.layoutIfNeeded()
        if show { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.fillVideo() } }
    }
    private func updateSplitAudio() {
        webView.evaluateJavaScript("window.__isMuted=false;document.querySelectorAll('video,audio').forEach(function(m){m.muted=false;});", completionHandler: nil)
        mapView.evaluateJavaScript("window.__isMuted=true;document.querySelectorAll('video,audio').forEach(function(m){m.muted=true;});", completionHandler: nil)
        if channelActive { playerVC?.player?.isMuted = false }
    }
    private func fillVideo() {
        let js = "var st=document.getElementById('fillSideStyle');if(!st){st=document.createElement('style');st.id='fillSideStyle';document.head.appendChild(st);}st.textContent='video{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;object-fit:contain!important;background:#000!important;z-index:9999!important;max-width:100vw!important;max-height:100vh!important}';document.body.style.background='#000';"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
    private func swapMap() {
        mapSwapped.toggle(); mapWidth.isActive = false
        mapWidth = mapView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: mapSwapped ? 0.55 : 0.30); mapWidth.isActive = true; mapView.pageZoom = mapSwapped ? 0.80 : 0.65; updateSplitAudio(); view.layoutIfNeeded()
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
        bottom.addArrangedSubview(actionButton("⌫") { [weak self] in self?.deleteSearchCharacter() })
        let clearBtn = actionButton("Clear") { [weak self] in self?.searchText = ""; self?.searchLabel.text = ""; if self?.searchTarget == .googleMaps { self?.syncGoogleMapsSearch() } }; clearBtn.widthAnchor.constraint(equalToConstant: 56).isActive = true; bottom.addArrangedSubview(clearBtn)
        bottom.addArrangedSubview(actionButton("Search") { [weak self] in self?.doSearch() })
        bottom.addArrangedSubview(actionButton("✕") { [weak self] in self?.keyboardBar.isHidden = true; self?.searchLabel.isHidden = true; self?.view.endEditing(true) })
        keyboardBar.addArrangedSubview(bottom)
    }
    private func keyButton(_ title: String) -> UIButton { actionButton(title) { [weak self] in self?.typeText(title) } }
    private func actionButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        var cfg = UIButton.Configuration.filled(); cfg.title = title; cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = .boldSystemFont(ofSize: 15); a.foregroundColor = .white; return a }; cfg.baseBackgroundColor = UIColor(white: 0.45, alpha: 1); cfg.baseForegroundColor = .white; cfg.cornerStyle = .medium
        let b = UIButton(configuration: cfg)
        b.heightAnchor.constraint(equalToConstant: 28); b.titleLabel?.font = .systemFont(ofSize: 13).isActive = true
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }
    private func toggleSearchKeyboard() {
        if webNativeKeyboard { keyboardBar.isHidden = true; searchLabel.isHidden = true; return }
        if !keyboardBar.isHidden {
            keyboardBar.isHidden = true; searchLabel.isHidden = true; return
        }
        searchTarget = mapView.isHidden ? .youtube : .googleMaps
        searchText = ""; searchLabel.text = ""
        keyboardBar.isHidden = false; searchLabel.isHidden = false
        view.bringSubviewToFront(searchLabel); view.bringSubviewToFront(keyboardBar)
        if searchTarget == .googleMaps { syncGoogleMapsSearch() }
    }
    private func openGoogleMapsSearchKeyboard() {
        searchTarget = .googleMaps
        searchText = ""; searchLabel.text = ""
        keyboardBar.isHidden = false; searchLabel.isHidden = false
        view.bringSubviewToFront(searchLabel); view.bringSubviewToFront(keyboardBar)
        syncGoogleMapsSearch()
    }
    private func typeText(_ text: String) {
        searchText += text
        searchLabel.text = searchText
        if searchTarget == .googleMaps { syncGoogleMapsSearch() }
    }
    private func deleteSearchCharacter() {
        searchText = String(searchText.dropLast())
        searchLabel.text = searchText
        if searchTarget == .googleMaps { syncGoogleMapsSearch() }
    }
    private func jsonArray(_ values: [String]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: values)) ?? Data()
        return String(data: data, encoding: .utf8) ?? "[\"\"]"
    }
    private func syncGoogleMapsSearch() {
        guard mapLoaded, !mapView.isHidden else { return }
        let json = jsonArray([searchText])
        mapView.evaluateJavaScript("var i=document.querySelector('#searchboxinput')||document.querySelector('input[aria-label*=Search i]')||document.querySelector('input[type=text]');if(i){i.focus();var setter=Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype,'value').set;setter.call(i,\(json)[0]);i.dispatchEvent(new InputEvent('input',{bubbles:true,inputType:'insertText'}));i.dispatchEvent(new KeyboardEvent('keydown',{bubbles:true}));i.dispatchEvent(new KeyboardEvent('keyup',{bubbles:true}));i.dispatchEvent(new Event('change',{bubbles:true}));}", completionHandler: nil)
    }
    private func doSearch() {
        if searchTarget == .googleMaps {
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return }
            keyboardBar.isHidden = true; searchLabel.isHidden = true
            enlargeMapForDirections()
            if freshLocation() == nil {
                pendingDestination = query; waitingForFreshLocation = true
                locationManager.requestLocation()
            } else {
                loadDirections(destination: query)
            }
            return
        }
        let q = searchText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        webView.load(URLRequest(url: URL(string: "https://m.youtube.com/results?search_query=\(q)")!))
        keyboardBar.isHidden = true
        searchLabel.isHidden = true
    }
    private func showWebsites() {
        let alert = UIAlertController(title: "Websites", message: nil, preferredStyle: .alert)
        for site in FavoritesStore.sites { alert.addAction(UIAlertAction(title: site.name, style: .default) { [weak self] _ in PageStore.urlString = site.urlString; if site.urlString.lowercased().contains("alfajertv") { self?.playAlfajerNative(); return }; if let u = URL(string: site.urlString) { self?.resetFloatingWeb(); self?.webNativeKeyboard = true; self?.keyboardBar.isHidden = true; self?.searchLabel.isHidden = true; self?.webView.isHidden = false; self?.webView.load(URLRequest(url: u)) } }) }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.showHome() }); present(alert, animated: true)
    }
    private static var cachedLibrary: IPTVLibrary?
    private var xtreamTable: UITableView?
    private var xtreamHeader: UIButton?
    private var playerVC: AVPlayerViewController?
    private var pipController: AVPictureInPictureController?
    private var sampleBufferView: SampleBufferVideoCallView?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var videoOutputItem: AVPlayerItem?
    private var pipDisplayLink: CADisplayLink?
    private var floatingWeb = false
    private func resetFloatingWeb() {
        floatingWeb = false
        webView.transform = .identity
        webView.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        webView.layer.cornerRadius = 0
        webView.clipsToBounds = false
        view.layoutIfNeeded()
    }
    private func styleSideButton(_ button: UIButton, title: String, symbol: String) {
        var cfg = UIButton.Configuration.gray()
        cfg.title = nil
        cfg.image = UIImage(systemName: symbol)
        cfg.imagePlacement = .leading
        cfg.imagePadding = 6
        cfg.cornerStyle = .capsule
        cfg.baseForegroundColor = .white
        cfg.background.backgroundColor = UIColor(white: 0.12, alpha: 0.88)
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        button.configuration = cfg
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.35
        button.layer.shadowRadius = 8
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
    }
    private func toggleFloatingWeb() {
        if floatingWeb { resetFloatingWeb(); return }
        floatingWeb = true
        webView.layer.cornerRadius = 24
        webView.clipsToBounds = true
        let dx = view.bounds.width * 0.275
        let dy = view.bounds.height * 0.275
        webView.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: 0.45, y: 0.45)
        view.bringSubviewToFront(webView)
        if let splitButton = splitButton { view.bringSubviewToFront(splitButton) }
    }
    private func setupPictureInPicture() {
        guard AVPictureInPictureController.isPictureInPictureSupported(), let playerVC = playerVC, let item = playerVC.player?.currentItem else { return }
        playerVC.allowsPictureInPicturePlayback = false
        playerVC.canStartPictureInPictureAutomaticallyFromInline = false
        if let old = videoOutput, let oldItem = videoOutputItem { oldItem.remove(old) }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(output); videoOutput = output; videoOutputItem = item
        sampleBufferView?.sampleBufferDisplayLayer.flush()
        if pipController == nil {
            let callVC = AVPictureInPictureVideoCallViewController()
            callVC.preferredContentSize = CGSize(width: 640, height: 360)
            let sbView = SampleBufferVideoCallView(frame: callVC.view.bounds)
            sbView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            sbView.sampleBufferDisplayLayer.videoGravity = .resizeAspect
            callVC.view.addSubview(sbView); sampleBufferView = sbView
            let source = AVPictureInPictureController.ContentSource(activeVideoCallSourceView: playerVC.view, contentViewController: callVC)
            pipController = AVPictureInPictureController(contentSource: source)
            pipController?.delegate = self
            pipController?.canStartPictureInPictureAutomaticallyFromInline = true
        }
    }
    private func startPiPFrameTimer() {
        guard pipDisplayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(copyFrameToSampleBuffer))
        link.preferredFramesPerSecond = 30
        link.add(to: .main, forMode: .common)
        pipDisplayLink = link
    }
    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) { startPiPFrameTimer() }
    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) { stopPiPFrameTimer() }
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        playerVC?.view.isHidden = false
        playerVC?.player?.play()
        completionHandler(true)
    }
    private func stopPiPFrameTimer() {
        pipDisplayLink?.invalidate(); pipDisplayLink = nil
    }
    @objc private func copyFrameToSampleBuffer() {
        guard let output = videoOutput, let layer = sampleBufferView?.sampleBufferDisplayLayer else { return }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let pixelBuffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        var formatDescription: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &formatDescription)
        guard let formatDescription = formatDescription else { return }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescription: formatDescription, sampleTiming: &timing, sampleBufferOut: &sampleBuffer)
        if let sampleBuffer = sampleBuffer, layer.isReadyForMoreMediaData {
            layer.enqueue(sampleBuffer)
        }
    }
    @objc private func dragFloatingPlayer(_ gesture: UIPanGestureRecognizer) {
        guard floatingPlayer, let playerView = playerVC?.view else { return }
        let t = gesture.translation(in: view)
        playerView.transform = playerView.transform.translatedBy(x: t.x, y: t.y)
        gesture.setTranslation(.zero, in: view)
    }
    private func toggleFloatingPlayer() {
        guard let playerView = playerVC?.view else { return }
        floatingPlayer.toggle()
        playerView.layer.cornerRadius = floatingPlayer ? 24 : 0
        playerView.clipsToBounds = floatingPlayer
        if floatingPlayer {
            if mapView.isHidden { toggleMap() }
            let dx = view.bounds.width * 0.275
            let dy = view.bounds.height * 0.275
            playerView.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: 0.45, y: 0.45)
            if playerView.gestureRecognizers?.contains(where: { $0 is UIPanGestureRecognizer }) != true { playerView.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragFloatingPlayer(_:)))) }
            view.bringSubviewToFront(playerView)
            if let b = channelPiPButton { view.bringSubviewToFront(b) }
            if let splitButton = splitButton { view.bringSubviewToFront(splitButton) }
            if let homeButton = homeButton { view.bringSubviewToFront(homeButton) }
        } else {
            playerView.transform = .identity
        }
        view.layoutIfNeeded()
    }
    @objc private func enterForegroundFromPiP() {
        if pipController?.isPictureInPictureActive != true { stopPiPFrameTimer() }
        if channelActive { playerVC?.view.isHidden = false; playerVC?.player?.play() }
    }
    @objc private func resumeChannelAudio() {
        guard channelActive else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); try? AVAudioSession.sharedInstance().setActive(true); playerVC?.player?.isMuted = false; playerVC?.player?.volume = 1; playerVC?.player?.play()
    }
    @objc private func enterBackgroundForPiP() {
        if channelActive { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); try? AVAudioSession.sharedInstance().setActive(true); playerVC?.player?.isMuted = false; playerVC?.player?.volume = 1; playerVC?.player?.play(); return }
        webView.evaluateJavaScript("var v=document.querySelector('video');if(v&&!v.paused&&v.webkitSupportsPresentationMode&&v.webkitSupportsPresentationMode('picture-in-picture')){v.webkitSetPresentationMode('picture-in-picture');}", completionHandler: nil)
    }
    private var xtreamRows: [(String, () -> Void)] = []
    private var xtreamLogos: [String] = []
    private var selectedRow = -1
    private func showXtreamRows(_ title: String, _ rows: [(String, () -> Void)], logos: [String] = []) {
        xtreamRows = rows; xtreamLogos = logos; selectedRow = -1
        if xtreamTable == nil {
            let t = UITableView(frame: .zero, style: .plain); t.translatesAutoresizingMaskIntoConstraints = false; t.backgroundColor = UIColor(white: 0.12, alpha: 0.82); t.dataSource = self; t.delegate = self; t.register(UITableViewCell.self, forCellReuseIdentifier: "c"); view.addSubview(t)
            let h = UIButton(type: .system); h.setTitle("‹ Back    ✕", for: .normal); h.setTitleColor(.white, for: .normal); h.backgroundColor = UIColor(white: 0.25, alpha: 1); h.tintColor = .white; h.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(h); xtreamHeader = h
            h.addAction(UIAction { [weak self] _ in self?.xtreamRows.first?.1() }, for: .touchUpInside)
            NSLayoutConstraint.activate([h.topAnchor.constraint(equalTo: view.topAnchor), h.heightAnchor.constraint(equalToConstant: 48), h.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.55), t.topAnchor.constraint(equalTo: view.topAnchor), t.bottomAnchor.constraint(equalTo: view.bottomAnchor), t.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.55)]); tableLeadingFull = t.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor); tableLeadingSplit = t.leadingAnchor.constraint(equalTo: mapView.trailingAnchor); headerLeadingFull = h.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor); headerLeadingSplit = h.leadingAnchor.constraint(equalTo: mapView.trailingAnchor); (mapView.isHidden ? tableLeadingFull : tableLeadingSplit)?.isActive = true; (mapView.isHidden ? headerLeadingFull : headerLeadingSplit)?.isActive = true
            xtreamTable = t
            let r = UIButton(type: .system); r.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal); r.tintColor = .white; r.backgroundColor = UIColor(white: 0.25, alpha: 1); r.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(r); refreshBtn = r
            r.addAction(UIAction { [weak self] _ in if let u = self?.lastXtreamURL { self?.playXtream(u) } }, for: .touchUpInside)
            NSLayoutConstraint.activate([r.topAnchor.constraint(equalTo: view.topAnchor), r.heightAnchor.constraint(equalToConstant: 48), r.leadingAnchor.constraint(equalTo: h.trailingAnchor), r.widthAnchor.constraint(equalToConstant: 56)])
        }
        xtreamTable?.isHidden = false; xtreamHeader?.isHidden = true; refreshBtn?.isHidden = true; xtreamTable?.reloadData(); view.bringSubviewToFront(xtreamTable!); if let h = xtreamHeader { view.bringSubviewToFront(h) }; view.bringSubviewToFront(toolbar)
    }
    private func playAlfajerNative() {
        Task { @MainActor in
            guard let pageURL = URL(string: "https://tv.alfajertv.com/webos/?channel=fajer1-hd2"),
                  let (data, _) = try? await URLSession.shared.data(from: pageURL),
                  let html = String(data: data, encoding: .utf8),
                  let range = html.range(of: "https://live.alfajertv.com"),
                  let end = html[range.lowerBound...].firstIndex(of: "\""),
                  let streamURL = URL(string: String(html[range.lowerBound..<end]).replacingOccurrences(of: "&amp;", with: "&"))
            else {
                self.resetFloatingWeb(); self.webNativeKeyboard = true; self.keyboardBar.isHidden = true; self.searchLabel.isHidden = true; self.webView.isHidden = false; self.showToolbar()
                if let u = URL(string: "https://tv.alfajertv.com/webos/?channel=fajer1-hd2") { self.webView.load(URLRequest(url: u)) }
                return
            }
            self.webView.isHidden = true; self.floatingPlayer = false; self.playerVC?.view.transform = .identity; self.playerVC?.videoGravity = .resizeAspect
            self.playXtream(streamURL)
        }
    }
    private func showXtream() {
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.pause();v.muted=true;})", completionHandler: nil)
        if playerVC == nil { let vc = AVPlayerViewController(); vc.showsPlaybackControls = false; vc.view.backgroundColor = .black; vc.view.translatesAutoresizingMaskIntoConstraints = false; addChild(vc); view.addSubview(vc.view); vc.didMove(toParent: self); playerVC = vc
            playerLeadingFull = vc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor); playerLeadingSplit = vc.view.leadingAnchor.constraint(equalTo: mapView.trailingAnchor); NSLayoutConstraint.activate([vc.view.topAnchor.constraint(equalTo: view.topAnchor), vc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), vc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), mapView.isHidden ? playerLeadingFull! : playerLeadingSplit!]) }
        playerVC?.view.isHidden = false; playerVC?.view.backgroundColor = .black
        if let lib = Self.cachedLibrary { showXtreamCategories(lib); return }
        Task { let lib = await IPTVLoader.loadLibrary(); Self.cachedLibrary = lib; await MainActor.run { self.showXtreamCategories(lib) } }
    }
    private var lastXtreamURL: URL?; private var channelURLs: [URL] = []
    private func playXtream(_ url: URL) { lastXtreamURL = url; channelActive = true
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.pause();v.muted=true;})", completionHandler: nil)
        if playerVC == nil { let vc = AVPlayerViewController(); vc.showsPlaybackControls = false; vc.view.translatesAutoresizingMaskIntoConstraints = false; addChild(vc); view.addSubview(vc.view); vc.didMove(toParent: self); playerVC = vc
            playerLeadingFull = vc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor); playerLeadingSplit = vc.view.leadingAnchor.constraint(equalTo: mapView.trailingAnchor); NSLayoutConstraint.activate([vc.view.topAnchor.constraint(equalTo: view.topAnchor), vc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), vc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), mapView.isHidden ? playerLeadingFull! : playerLeadingSplit!]) }
        if playerVC?.player == nil { playerVC?.player = AVPlayer() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); try? AVAudioSession.sharedInstance().setActive(true); playerVC?.player?.pause(); playerVC?.player?.replaceCurrentItem(with: AVPlayerItem(url: url)); playerVC?.player?.isMuted = false; playerVC?.player?.volume = 1; playerVC?.player?.play(); playerVC?.view.isHidden = false; setupPictureInPicture(); channelPiPButton?.isHidden = false; if let b = channelPiPButton { view.bringSubviewToFront(b) }; if let splitButton = splitButton { view.bringSubviewToFront(splitButton) }
        if let t = xtreamTable { view.bringSubviewToFront(t) }; if let h = xtreamHeader { view.bringSubviewToFront(h) }; if let b = channelPiPButton { view.bringSubviewToFront(b) }; if let splitButton = splitButton { view.bringSubviewToFront(splitButton) }
        fullBtn?.isHidden = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.xtreamTable?.isHidden = true; self?.xtreamHeader?.isHidden = true; self?.refreshBtn?.isHidden = true }
        toolbar.isHidden = true
        if let splitButton = splitButton { view.bringSubviewToFront(splitButton) }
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
    private func showHome() {
        xtreamTable?.isHidden = true; xtreamHeader?.isHidden = true; refreshBtn?.isHidden = true; channelBackBtn?.isHidden = true
        webView.isUserInteractionEnabled = true
        stopPiPFrameTimer(); resetFloatingWeb(); floatingPlayer = false; playerVC?.view.transform = .identity; channelPiPButton?.isHidden = true
        webNativeKeyboard = false
        searchTarget = .youtube; keyboardBar.isHidden = true; searchLabel.isHidden = true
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
        tile("YouTube", "play.rectangle.fill") { [weak self] in self?.xtreamTable?.isHidden = true; self?.xtreamHeader?.isHidden = true; self?.channelActive = false; self?.webView.isUserInteractionEnabled = true; self?.resetFloatingWeb(); self?.webNativeKeyboard = false; self?.searchTarget = .youtube; self?.playerVC?.player?.pause(); self?.playerVC?.view.isHidden = true; self?.webView.isHidden = false; self?.webView.load(URLRequest(url: URL(string: "https://m.youtube.com")!)) }
        tile("TV", "tv.fill") { [weak self] in self?.webView.isHidden = true; self?.showXtream() }
        tile("Web", "globe") { [weak self] in self?.playerVC?.player?.pause(); self?.playerVC?.view.isHidden = true; self?.view.backgroundColor = .black; self?.webView.isHidden = true; self?.showWebsites() }
        NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: view.topAnchor), v.bottomAnchor.constraint(equalTo: view.bottomAnchor), v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor), title.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 30), title.centerXAnchor.constraint(equalTo: v.centerXAnchor), stack.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 40), stack.leadingAnchor.constraint(equalTo: v.safeAreaLayoutGuide.leadingAnchor, constant: 60), stack.trailingAnchor.constraint(equalTo: v.safeAreaLayoutGuide.trailingAnchor, constant: -60)])
    }
    private func storedChannels(_ key: String) -> [IPTVChannel] {
        guard let data = UserDefaults.standard.data(forKey: key), let v = try? JSONDecoder().decode([IPTVChannel].self, from: data) else { return [] }
        return v
    }
    private func saveChannels(_ key: String, _ v: [IPTVChannel]) {
        if let data = try? JSONEncoder().encode(v) { UserDefaults.standard.set(data, forKey: key) }
    }
    private func recordRecent(_ ch: IPTVChannel) {
        var v = storedChannels("recentChannels").filter { $0.urlString != ch.urlString }
        v.insert(ch, at: 0); saveChannels("recentChannels", Array(v.prefix(30)))
    }
    private func toggleFavoriteCurrent() {
        guard let u = lastXtreamURL else { return }
        var v = storedChannels("favoriteChannels")
        if v.contains(where: { $0.urlString == u.absoluteString }) { v.removeAll { $0.urlString == u.absoluteString } }
        else if let ch = storedChannels("recentChannels").first(where: { $0.urlString == u.absoluteString }) { v.insert(ch, at: 0) }
        saveChannels("favoriteChannels", v)
    }
    private func showXtreamCategories(_ lib: IPTVLibrary) {
        var rows: [(String, () -> Void)] = [("✕ Close", { [weak self] in self?.channelActive = false; self?.xtreamTable?.isHidden = true; self?.xtreamHeader?.isHidden = true; self?.playerVC?.player?.pause(); self?.playerVC?.player?.replaceCurrentItem(with: nil); self?.channelBackBtn?.isHidden = true; self?.refreshBtn?.isHidden = true; self?.playerVC?.view.isHidden = true; self?.showHome() })]
        rows.append(("Recent (\(storedChannels("recentChannels").count))", { [weak self] in self?.showXtreamGroup("Recent", self?.storedChannels("recentChannels") ?? [], "Live TV", lib.live) }))
        rows.append(("Favorites (\(storedChannels("favoriteChannels").count))", { [weak self] in self?.showXtreamGroup("Favorites", self?.storedChannels("favoriteChannels") ?? [], "Live TV", lib.live) }))
        for (title, items) in [("Live TV", lib.live), ("Movies", lib.movies), ("Series", lib.series)] {
            rows.append(("\(title) (\(items.count))", { [weak self] in self?.showXtreamGroups(title, items) }))
        }
        showXtreamRows("Xtream", rows)
        selectedRow = rows.count > 1 ? 1 : 0; xtreamTable?.reloadData()
    }
    private func showXtreamGroups(_ title: String, _ items: [IPTVChannel]) {
        var order: [String] = []; for ch in items { let g = ch.group.isEmpty ? "All" : ch.group; if !order.contains(g) { order.append(g) } }
        var rows: [(String, () -> Void)] = [("‹ Back", { [weak self] in self?.showXtream() })]
        for name in order { let chans = items.filter { ($0.group.isEmpty ? "All" : $0.group) == name }; rows.append(("\(name) (\(chans.count))", { [weak self] in self?.showXtreamGroup(name, chans, title, items) })) }
        showXtreamRows(title, rows)
        selectedRow = rows.count > 1 ? 1 : 0; xtreamTable?.reloadData()
    }
    private func showXtreamGroup(_ name: String, _ channels: [IPTVChannel], _ catTitle: String = "Live TV", _ catItems: [IPTVChannel] = []) {
        var rows: [(String, () -> Void)] = [("✕ Close", { [weak self] in self?.channelActive = false; self?.xtreamTable?.isHidden = true; self?.playerVC?.player?.pause(); self?.playerVC?.player?.replaceCurrentItem(with: nil); self?.playerVC?.view.isHidden = true; self?.showHome() }), ("↻ Refresh channel", { [weak self] in if let u = self?.lastXtreamURL { self?.playXtream(u) } }), ("‹ Back", { [weak self] in self?.showXtreamGroups(catTitle, catItems) })]
        rows.append(("★ Favorite current channel", { [weak self] in self?.toggleFavoriteCurrent() }))
        channelURLs = channels.compactMap { URL(string: $0.urlString) }
        for ch in channels { rows.append((ch.name, { [weak self] in
            if ch.kind == "series" { Task { let eps = await IPTVLoader.loadEpisodes(seriesID: ch.seriesID); await MainActor.run { self?.showXtreamGroup(ch.name, eps, catTitle, catItems) } }; return }
            self?.recordRecent(ch)
            if let u = URL(string: ch.urlString) { self?.playXtream(u) } })) }
        showXtreamRows(name, rows, logos: ["", "", "", ""] + channels.map { $0.logo })
        if let cur = lastXtreamURL, let idx = channels.firstIndex(where: { $0.urlString == cur.absoluteString }) { selectedRow = idx + 4 }
        else if !channels.isEmpty { selectedRow = 4 }
        xtreamTable?.reloadData()
        if selectedRow >= 0 { xtreamTable?.scrollToRow(at: IndexPath(row: selectedRow, section: 0), at: .middle, animated: false) }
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
        FavoriteSite(name: "YouTube", urlString: "https://www.youtube.com"),
        FavoriteSite(name: "Google Maps", urlString: "https://www.google.com/maps?hl=en")
    ]
    static var sites: [FavoriteSite] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "favoriteSites"),
                  let decoded = try? JSONDecoder().decode([FavoriteSite].self, from: data),
                  !decoded.isEmpty else { return defaults }
            var result = decoded
            if !result.contains(where: { $0.urlString.contains("youtube.com") }) {
                result.append(FavoriteSite(name: "YouTube", urlString: "https://www.youtube.com"))
            }
            if !result.contains(where: { $0.urlString.contains("google.com/maps") }) {
                result.append(FavoriteSite(name: "Google Maps", urlString: "https://www.google.com/maps?hl=en"))
            }
            return result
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
    var logo: String = ""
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
                group: liveCategories[categoryID] ?? "Live TV", logo: (stream["stream_icon"] as? String) ?? ""))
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
                group: vodCategories[categoryID] ?? "Movies", kind: "movie", logo: (stream["stream_icon"] as? String) ?? ""))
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
        if message.name == "kb" { if webNativeKeyboard { return }; keyboardBar.isHidden = false; searchLabel.isHidden = false; view.bringSubviewToFront(keyboardBar) }
    }
}

extension MainCarPlayViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { xtreamRows.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath); c.textLabel?.text = xtreamRows[indexPath.row].0; c.textLabel?.textColor = .white; c.textLabel?.font = .systemFont(ofSize: 14); c.textLabel?.numberOfLines = 1; c.backgroundColor = indexPath.row == selectedRow ? UIColor.systemBlue.withAlphaComponent(0.55) : .clear; c.selectionStyle = .none
        let logoSize = CGSize(width: 44, height: 28); c.imageView?.image = UIGraphicsImageRenderer(size: logoSize).image { _ in UIImage(systemName: "tv.fill")?.withTintColor(.systemBlue, renderingMode: .alwaysOriginal).draw(in: CGRect(x: 10, y: 2, width: 24, height: 24)) }; c.imageView?.contentMode = .scaleAspectFit
        if indexPath.row < xtreamLogos.count, let logoURL = URL(string: xtreamLogos[indexPath.row]), !xtreamLogos[indexPath.row].isEmpty {
            let row = indexPath.row
            URLSession.shared.dataTask(with: logoURL) { data, _, _ in
                guard let data = data, let img = UIImage(data: data) else { return }
                DispatchQueue.main.async { if tableView.indexPath(for: c)?.row == row { let size = CGSize(width: 44, height: 28); let scale = min(size.width / max(img.size.width, 1), size.height / max(img.size.height, 1)); let fitted = CGSize(width: img.size.width * scale, height: img.size.height * scale); let origin = CGPoint(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2); c.imageView?.image = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: origin, size: fitted)) }; c.setNeedsLayout() } }
            }.resume()
        }
        return c
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { 28 }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { selectedRow = indexPath.row; tableView.reloadData(); xtreamRows[indexPath.row].1() }
}

// rebuild 104

// rebuild 107
