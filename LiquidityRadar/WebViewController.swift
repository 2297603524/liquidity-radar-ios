import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

private enum AppTheme: String, CaseIterable {
    case obsidian
    case paper
    case arctic

    var title: String {
        switch self {
        case .obsidian: return "墨曜终端（深色）"
        case .paper: return "金融时报（暖纸）"
        case .arctic: return "极昼冰川（日光）"
        }
    }

    var isDark: Bool { self == .obsidian }

    var bg: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 6/255, green: 8/255, blue: 13/255, alpha: 1)
        case .paper:    return UIColor(red: 245/255, green: 240/255, blue: 230/255, alpha: 1)
        case .arctic:   return UIColor(red: 242/255, green: 245/255, blue: 249/255, alpha: 1)
        }
    }

    var barBg: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 11/255, green: 15/255, blue: 24/255, alpha: 0.96)
        case .paper:    return UIColor(red: 249/255, green: 245/255, blue: 237/255, alpha: 0.96)
        case .arctic:   return UIColor(red: 255/255, green: 255/255, blue: 255/255, alpha: 0.96)
        }
    }

    var ink: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 242/255, green: 245/255, blue: 252/255, alpha: 1)
        case .paper:    return UIColor(red: 23/255, green: 20/255, blue: 17/255, alpha: 1)
        case .arctic:   return UIColor(red: 11/255, green: 19/255, blue: 36/255, alpha: 1)
        }
    }

    var muted: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 130/255, green: 144/255, blue: 172/255, alpha: 1)
        case .paper:    return UIColor(red: 122/255, green: 112/255, blue: 101/255, alpha: 1)
        case .arctic:   return UIColor(red: 100/255, green: 116/255, blue: 139/255, alpha: 1)
        }
    }

    var accent: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 229/255, green: 169/255, blue: 60/255, alpha: 1)
        case .paper:    return UIColor(red: 191/255, green: 46/255, blue: 33/255, alpha: 1)
        case .arctic:   return UIColor(red: 33/255, green: 84/255, blue: 229/255, alpha: 1)
        }
    }

    var hairline: UIColor {
        isDark ? UIColor(white: 1, alpha: 0.09) : UIColor(white: 0, alpha: 0.08)
    }

    var segBg: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 20/255, green: 26/255, blue: 40/255, alpha: 1)
        case .paper:    return UIColor(red: 235/255, green: 228/255, blue: 214/255, alpha: 1)
        case .arctic:   return UIColor(red: 232/255, green: 238/255, blue: 247/255, alpha: 1)
        }
    }

    var segSelected: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 34/255, green: 44/255, blue: 66/255, alpha: 1)
        case .paper:    return UIColor(red: 255/255, green: 253/255, blue: 249/255, alpha: 1)
        case .arctic:   return UIColor(red: 255/255, green: 255/255, blue: 255/255, alpha: 1)
        }
    }
}

private struct NativeTabSpec {
    let title: String
    let navTitle: String
    let symbol: String
    let subItems: [(key: String, label: String)]
}

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UITabBarDelegate {
    private let targetURL = URL(string: "https://modelscope.cn/studios/wwwwwewe/liquidity-radar?mode=full")!
    private let themeStorageKey = "lr.native.theme"

    private let tabs: [NativeTabSpec] = [
        NativeTabSpec(title: "总览", navTitle: "市场总览", symbol: "square.grid.2x2.fill",
                      subItems: [("overview", "市场总览")]),
        NativeTabSpec(title: "A股", navTitle: "A 股资金面", symbol: "chart.bar.xaxis",
                      subItems: [("rzrq", "融资余额"), ("etf", "ETF 份额"), ("fundind", "基金持仓")]),
        NativeTabSpec(title: "大宗", navTitle: "大宗与波动", symbol: "flame.fill",
                      subItems: [("gold", "黄金储备"), ("cu", "铜价库存"), ("vix", "VIX 恐慌")]),
        NativeTabSpec(title: "宏观", navTitle: "全球宏观估值", symbol: "chart.xyaxis.line",
                      subItems: [("macro", "美国宏观"), ("fed", "美联储"), ("eva", "指数估值")]),
        NativeTabSpec(title: "流动性", navTitle: "全球流动性", symbol: "globe.asia.australia.fill",
                      subItems: [("liq", "GLI / CLI / BTC")]),
    ]

    private var currentTheme: AppTheme = .obsidian
    private var currentTabIndex: Int = 0
    private var lastKeyByTab: [Int: String] = [0: "overview", 1: "rzrq", 2: "gold", 3: "macro", 4: "liq"]
    private var activeSectionKey: String = "overview"

    // Native Chrome UI
    private let topChrome = UIView()
    private let topBarRow = UIView()
    private let titleLabel = UILabel()
    private let liveDot = UIView()
    private let searchBtn = UIButton(type: .system)
    private let themeBtn = UIButton(type: .system)
    private let healthBtn = UIButton(type: .system)
    private let syncBtn = UIButton(type: .system)
    private let subBarContainer = UIView()
    private var subBarHeightConstraint: NSLayoutConstraint!
    private let subSegment = UISegmentedControl()
    private let topHairline = UIView()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let bottomTabBar = UITabBar()
    private let bottomBackdrop = UIView()
    private let bottomHairline = UIView()

    // WebView + Overlays
    private var webView: WKWebView!
    private let refreshControl = UIRefreshControl()
    private let splashOverlay = UIView()
    private let splashTitle = UILabel()
    private let splashSpinner = UIActivityIndicatorView(style: .medium)
    private let splashSubtitle = UILabel()
    private let errorOverlay = UIView()
    private let errorMessageLabel = UILabel()

    private var progressObservation: NSKeyValueObservation?
    private var splashDismissed = false
    private let hapticLight = UIImpactFeedbackGenerator(style: .light)
    private let hapticSoft = UISelectionFeedbackGenerator()

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return currentTheme.isDark ? .lightContent : .darkContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let saved = UserDefaults.standard.string(forKey: themeStorageKey),
           let t = AppTheme(rawValue: saved) {
            currentTheme = t
        }
        setupTopChrome()
        setupBottomTabBar()
        setupWebView()
        setupProgressBar()
        setupSplashOverlay()
        setupErrorOverlay()
        applyNativeTheme(currentTheme, pushToWeb: false)
        selectTab(0, sendToWeb: false)
        loadTarget()
    }

    deinit {
        progressObservation?.invalidate()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "lrNative")
    }

    // MARK: - Full-Frame Injected Bridge & Native Layout Engine

    /// 注入到外层 modelscope.cn 以及内层 *.ms.show 看板 iframe（forMainFrameOnly: false）：
    /// 1) 外层：隐藏魔搭悬浮球/页头/水印，把看板 iframe 铺满 100vw×100vh，并转发原生指令；
    /// 2) 内层：彻底隐藏网页自带顶栏/侧栏/底栏，按原生 iOS App 卡片视觉重构全站移动端排版，并建立双向联动。
    private func makeNativeBridgeScript(initialTheme: String) -> WKUserScript {
        let js = """
        (function() {
          var host = location.hostname || '';
          var isOuter = host.indexOf('modelscope.cn') >= 0;
          var isInner = !isOuter;

          if (isOuter) {
            var outerCSS = [
              'html, body { background: #06080d !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; height: 100% !important; width: 100% !important; }',
              'header, nav, footer, [class*="float" i], [class*="Float"], [class*="suspend" i], [class*="watermark" i], [class*="StudioFloat"], [class*="drawer-btn" i], [class*="sideBtn" i], [class*="right-bar" i], [class*="feedback" i] { display: none !important; visibility: hidden !important; pointer-events: none !important; }',
              'iframe#iFrameResizer0, iframe[src*="ms.show"] { position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100dvh !important; border: 0 !important; z-index: 99999 !important; background: transparent !important; }'
            ].join('\\n');
            function cleanOuter() {
              if (!document.getElementById('lr-ios-outer')) {
                var st = document.createElement('style');
                st.id = 'lr-ios-outer';
                st.textContent = outerCSS;
                (document.head || document.documentElement).appendChild(st);
              }
              var frame = document.querySelector('iframe#iFrameResizer0, iframe[src*="ms.show"]');
              document.querySelectorAll('div, button, a, aside').forEach(function(el) {
                if (frame && (el === frame || el.contains(frame))) return;
                var cs = window.getComputedStyle(el);
                if (cs && cs.position === 'fixed') {
                  var r = el.getBoundingClientRect();
                  if (r.width > 0 && r.width < 200 && r.height > 0 && r.height < 200) {
                    el.style.setProperty('display', 'none', 'important');
                  }
                }
              });
            }
            cleanOuter();
            new MutationObserver(cleanOuter).observe(document.documentElement, { childList: true, subtree: true });
            // 转发原生指令给内嵌看板 iframe
            window.__lrSendToInner = function(msg) {
              var f = document.querySelector('iframe#iFrameResizer0, iframe[src*="ms.show"]');
              if (f && f.contentWindow) {
                try { f.contentWindow.postMessage(msg, '*'); } catch (e) {}
              }
            };
            // 把内层上报回传给 Swift Native
            window.addEventListener('message', function(ev) {
              if (!ev || !ev.data || ev.data.__lrFromInner !== 1) return;
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.lrNative) {
                  window.webkit.messageHandlers.lrNative.postMessage(ev.data);
                }
              } catch (e) {}
            });
            return;
          }

          if (isInner) {
            var appCSS = [
              /* 1. 彻底隐藏网页自身的顶栏、侧栏、底栏与回顶按钮（全部由原生 UIKit 接管） */
              '.topbar-shell, .sidebar, .mob-tabbar, .to-top { display: none !important; }',
              'html, body { overscroll-behavior-y: auto !important; }',
              '.app { display: block !important; min-height: 100vh !important; }',
              '.main { padding: 10px 14px 28px !important; max-width: 100% !important; }',
              '.wrap { padding-bottom: 16px !important; }',

              /* 2. 重构板块页头：标题已上移至原生导航栏，页内只留极简时间胶囊与周期切换条 */
              '.topbar { padding: 4px 0 12px !important; gap: 8px !important; border-bottom: 1px solid var(--line-soft); margin-bottom: 12px; }',
              '.topbar > div:first-child { display: none !important; }',
              '.tools { width: 100% !important; display: flex !important; flex-wrap: wrap !important; align-items: center !important; justify-content: space-between !important; gap: 8px !important; }',
              '.updated { font-size: 11.5px !important; padding: 5px 11px !important; border-radius: 999px !important; }',
              '.segmented { border-radius: 10px !important; padding: 3px !important; }',
              '.segmented button { padding: 6px 12px !important; font-size: 12.5px !important; min-height: 31px !important; border-radius: 8px !important; }',

              /* 3. 原生 iOS App 卡片质感：大圆角、柔和层级、宽敞图表区 */
              '.ov-hero { border-radius: 18px !important; padding: 18px 16px 16px !important; }',
              '.ov-hero-title { font-size: 20px !important; letter-spacing: -.3px !important; }',
              '.ov-hero-desc { font-size: 12.5px !important; line-height: 1.62 !important; }',
              '.hero-gauge { border-radius: 13px !important; padding: 12px !important; }',
              '.hg-val { font-size: 21px !important; }',
              '.ov-signals { grid-template-columns: repeat(2, minmax(0, 1fr)) !important; gap: 10px !important; }',
              '.ov-signal { border-radius: 15px !important; padding: 13px 13px 13px 15px !important; }',
              '.ov-s-state { font-size: 16.5px !important; }',
              '.kpis, .kpis-compact { grid-template-columns: repeat(2, minmax(0, 1fr)) !important; gap: 10px !important; margin-bottom: 14px !important; }',
              '.kpi, .kpi.compact { border-radius: 15px !important; padding: 13px 14px 12px !important; }',
              '.kpi-value, .kpi.compact .kpi-value { font-size: 21px !important; }',
              '.panel { border-radius: 17px !important; padding: 15px 14px 13px !important; }',
              '.panel + .panel, .grid2 + .panel, .panel + .grid2 { margin-top: 13px !important; }',
              '.panel-head h2 { font-size: 15.5px !important; font-weight: 750 !important; }',
              '.chart { height: 275px !important; }',
              '.ov-chart { height: 280px !important; }',
              '.chart-flow { height: 295px !important; }',
              '.chart-etf, .chart-gj, .chart-bond { height: 248px !important; }',
              '.gli-chart { height: 220px !important; }',
              '.takeaway { border-radius: 13px !important; padding: 12px 14px !important; font-size: 12.5px !important; }',
              '.lr-stale-badge { bottom: 14px !important; left: 14px !important; max-width: calc(100vw - 28px) !important; }',
              '.cmd-dialog, .health-dialog { max-height: 82vh !important; }'
            ].join('\\n');

            function injectAppCSS() {
              if (!document.getElementById('lr-ios-inner')) {
                var st = document.createElement('style');
                st.id = 'lr-ios-inner';
                st.textContent = appCSS;
                (document.head || document.documentElement).appendChild(st);
              }
            }
            injectAppCSS();
            new MutationObserver(injectAppCSS).observe(document.documentElement, { childList: true, subtree: true });

            function notifyNative(payload) {
              var msg = Object.assign({ __lrFromInner: 1 }, payload);
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.lrNative) {
                  window.webkit.messageHandlers.lrNative.postMessage(msg);
                }
              } catch (e) {}
              try {
                if (window.parent && window.parent !== window) window.parent.postMessage(msg, '*');
              } catch (e) {}
            }

            // 监听原生指令：切板块 / 切主题 / 打开搜索 / 打开健康 / 同步刷新
            window.addEventListener('message', function(ev) {
              var d = ev && ev.data;
              if (!d || d.__lrNativeCmd !== 1) return;
              if (d.cmd === 'nav' && d.key) {
                var item = document.querySelector('#nav .nav-item[data-key="' + d.key + '"]');
                if (item) item.click();
                window.scrollTo({ top: 0, behavior: 'instant' });
              } else if (d.cmd === 'theme' && d.theme) {
                var tb = document.querySelector('#themeSwitcher button[data-theme-pick="' + d.theme + '"]');
                if (tb) tb.click();
              } else if (d.cmd === 'search') {
                var sb = document.getElementById('cmdTrigger');
                if (sb) sb.click();
              } else if (d.cmd === 'health') {
                var hb = document.getElementById('healthTrigger');
                if (hb) hb.click();
              } else if (d.cmd === 'sync') {
                if (window.LIVE_SYNC && window.LIVE_SYNC.boot) window.LIVE_SYNC.boot();
              } else if (d.cmd === 'scrollTop') {
                window.scrollTo({ top: 0, behavior: 'smooth' });
              }
            });

            // 反向同步：当用户点击总览卡片跳到某板块，或切换了主题时，通知原生 UIKit 同步高亮
            var lastKey = '';
            var lastTheme = '';
            function reportState() {
              var cur = document.querySelector('.sec.is-current');
              var k = cur ? (cur.getAttribute('data-key') || '') : '';
              var th = document.documentElement.getAttribute('data-theme') || '';
              if (k && k !== lastKey) {
                lastKey = k;
                notifyNative({ type: 'section', key: k });
              }
              if (th && th !== lastTheme) {
                lastTheme = th;
                notifyNative({ type: 'theme', theme: th });
              }
            }
            window.addEventListener('hashchange', reportState);
            setInterval(reportState, 400);

            // 初始化对齐原生已选主题 + 强制聚焦模式（原生 Tab 切换单板块体验最流畅）
            var initTheme = '\(initialTheme)';
            function applyInit() {
              var focusBtn = document.querySelector('#layoutSwitch button[data-layout="focus"]');
              if (focusBtn && !focusBtn.classList.contains('is-on')) focusBtn.click();
              var tb = document.querySelector('#themeSwitcher button[data-theme-pick="' + initTheme + '"]');
              if (tb && !tb.classList.contains('is-on')) tb.click();
              reportState();
              notifyNative({ type: 'ready' });
            }
            if (document.readyState === 'complete') setTimeout(applyInit, 300);
            else window.addEventListener('load', function() { setTimeout(applyInit, 300); });
          }
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    // MARK: - Native UIKit Chrome Setup

    private func setupTopChrome() {
        topChrome.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topChrome)

        topBarRow.translatesAutoresizingMaskIntoConstraints = false
        topChrome.addSubview(topBarRow)

        liveDot.translatesAutoresizingMaskIntoConstraints = false
        liveDot.backgroundColor = UIColor(red: 40/255, green: 207/255, blue: 146/255, alpha: 1)
        liveDot.layer.cornerRadius = 4
        topBarRow.addSubview(liveDot)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        titleLabel.text = "市场总览"
        titleLabel.isUserInteractionEnabled = true
        let tapTitle = UITapGestureRecognizer(target: self, action: #selector(handleScrollToTop))
        titleLabel.addGestureRecognizer(tapTitle)
        topBarRow.addSubview(titleLabel)

        let btnStack = UIStackView()
        btnStack.translatesAutoresizingMaskIntoConstraints = false
        btnStack.axis = .horizontal
        btnStack.spacing = 6
        btnStack.alignment = .center
        topBarRow.addSubview(btnStack)

        func configureBtn(_ btn: UIButton, symbol: String, action: Selector? = nil) {
            let cfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            btn.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
            btn.layer.cornerRadius = 9
            btn.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 34),
                btn.heightAnchor.constraint(equalToConstant: 34),
            ])
            if let action = action {
                btn.addTarget(self, action: action, for: .touchUpInside)
            }
        }

        configureBtn(searchBtn, symbol: "magnifyingglass", action: #selector(handleSearchTap))
        configureBtn(themeBtn, symbol: "circle.lefthalf.filled")
        configureBtn(healthBtn, symbol: "waveform.path.ecg", action: #selector(handleHealthTap))
        configureBtn(syncBtn, symbol: "arrow.clockwise", action: #selector(handleSyncTap))
        rebuildThemeMenu()

        [searchBtn, themeBtn, healthBtn, syncBtn].forEach { btnStack.addArrangedSubview($0) }

        subBarContainer.translatesAutoresizingMaskIntoConstraints = false
        subBarContainer.clipsToBounds = true
        topChrome.addSubview(subBarContainer)

        subSegment.translatesAutoresizingMaskIntoConstraints = false
        subSegment.addTarget(self, action: #selector(handleSubSegmentChanged), for: .valueChanged)
        subBarContainer.addSubview(subSegment)

        topHairline.translatesAutoresizingMaskIntoConstraints = false
        topChrome.addSubview(topHairline)

        subBarHeightConstraint = subBarContainer.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            topChrome.topAnchor.constraint(equalTo: view.topAnchor),
            topChrome.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topChrome.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            topBarRow.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topBarRow.leadingAnchor.constraint(equalTo: topChrome.leadingAnchor, constant: 16),
            topBarRow.trailingAnchor.constraint(equalTo: topChrome.trailingAnchor, constant: -14),
            topBarRow.heightAnchor.constraint(equalToConstant: 46),

            liveDot.leadingAnchor.constraint(equalTo: topBarRow.leadingAnchor),
            liveDot.centerYAnchor.constraint(equalTo: topBarRow.centerYAnchor),
            liveDot.widthAnchor.constraint(equalToConstant: 8),
            liveDot.heightAnchor.constraint(equalToConstant: 8),

            titleLabel.leadingAnchor.constraint(equalTo: liveDot.trailingAnchor, constant: 8),
            titleLabel.centerYAnchor.constraint(equalTo: topBarRow.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: btnStack.leadingAnchor, constant: -8),

            btnStack.trailingAnchor.constraint(equalTo: topBarRow.trailingAnchor),
            btnStack.centerYAnchor.constraint(equalTo: topBarRow.centerYAnchor),

            subBarContainer.topAnchor.constraint(equalTo: topBarRow.bottomAnchor),
            subBarContainer.leadingAnchor.constraint(equalTo: topChrome.leadingAnchor, constant: 14),
            subBarContainer.trailingAnchor.constraint(equalTo: topChrome.trailingAnchor, constant: -14),
            subBarHeightConstraint,

            subSegment.topAnchor.constraint(equalTo: subBarContainer.topAnchor, constant: 2),
            subSegment.leadingAnchor.constraint(equalTo: subBarContainer.leadingAnchor),
            subSegment.trailingAnchor.constraint(equalTo: subBarContainer.trailingAnchor),
            subSegment.heightAnchor.constraint(equalToConstant: 32),

            topHairline.topAnchor.constraint(equalTo: subBarContainer.bottomAnchor),
            topHairline.leadingAnchor.constraint(equalTo: topChrome.leadingAnchor),
            topHairline.trailingAnchor.constraint(equalTo: topChrome.trailingAnchor),
            topHairline.heightAnchor.constraint(equalToConstant: 0.5),
            topHairline.bottomAnchor.constraint(equalTo: topChrome.bottomAnchor),
        ])
    }

    private func rebuildThemeMenu() {
        let actions = AppTheme.allCases.map { t in
            UIAction(
                title: t.title,
                state: t == currentTheme ? .on : .off
            ) { [weak self] _ in
                self?.hapticSoft.selectionChanged()
                self?.applyNativeTheme(t, pushToWeb: true)
            }
        }
        themeBtn.menu = UIMenu(title: "切换终端主题", children: actions)
        themeBtn.showsMenuAsPrimaryAction = true
    }

    private func setupBottomTabBar() {
        bottomBackdrop.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBackdrop)

        bottomHairline.translatesAutoresizingMaskIntoConstraints = false
        bottomBackdrop.addSubview(bottomHairline)

        bottomTabBar.translatesAutoresizingMaskIntoConstraints = false
        bottomTabBar.delegate = self
        bottomTabBar.isTranslucent = false
        bottomTabBar.items = tabs.enumerated().map { idx, spec in
            let cfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            let img = UIImage(systemName: spec.symbol, withConfiguration: cfg)
            return UITabBarItem(title: spec.title, image: img, tag: idx)
        }
        bottomTabBar.selectedItem = bottomTabBar.items?.first
        bottomBackdrop.addSubview(bottomTabBar)

        NSLayoutConstraint.activate([
            bottomBackdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBackdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBackdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            bottomHairline.topAnchor.constraint(equalTo: bottomBackdrop.topAnchor),
            bottomHairline.leadingAnchor.constraint(equalTo: bottomBackdrop.leadingAnchor),
            bottomHairline.trailingAnchor.constraint(equalTo: bottomBackdrop.trailingAnchor),
            bottomHairline.heightAnchor.constraint(equalToConstant: 0.5),

            bottomTabBar.topAnchor.constraint(equalTo: bottomHairline.bottomAnchor),
            bottomTabBar.leadingAnchor.constraint(equalTo: bottomBackdrop.leadingAnchor),
            bottomTabBar.trailingAnchor.constraint(equalTo: bottomBackdrop.trailingAnchor),
            bottomTabBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private func setupWebView() {
        let controller = WKUserContentController()
        controller.addUserScript(makeNativeBridgeScript(initialTheme: currentTheme.rawValue))
        controller.add(WeakScriptMessageHandler(self), name: "lrNative")

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1 LiquidityRadarApp/2.0"

        refreshControl.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        view.insertSubview(webView, belowSubview: topChrome)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: topChrome.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomBackdrop.topAnchor),
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self = self else { return }
            let progress = Float(wv.estimatedProgress)
            self.progressView.isHidden = progress >= 1.0
            self.progressView.setProgress(progress >= 1.0 ? 0.0 : progress, animated: progress > self.progressView.progress)
        }
    }

    private func setupProgressBar() {
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.trackTintColor = .clear
        progressView.isHidden = true
        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: topChrome.bottomAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2.0),
        ])
    }

    private func setupSplashOverlay() {
        splashOverlay.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12

        splashTitle.text = "流动性雷达"
        splashTitle.font = .systemFont(ofSize: 25, weight: .bold)
        splashSpinner.startAnimating()
        splashSubtitle.text = "正在连接全球资金面实时终端…"
        splashSubtitle.font = .systemFont(ofSize: 13)

        stack.addArrangedSubview(splashTitle)
        stack.addArrangedSubview(splashSpinner)
        stack.addArrangedSubview(splashSubtitle)
        splashOverlay.addSubview(stack)
        view.addSubview(splashOverlay)

        NSLayoutConstraint.activate([
            splashOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            splashOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splashOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splashOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: splashOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: splashOverlay.centerYAnchor),
        ])
    }

    private func setupErrorOverlay() {
        errorOverlay.translatesAutoresizingMaskIntoConstraints = false
        errorOverlay.isHidden = true

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14

        let title = UILabel()
        title.text = "网络连接中断"
        title.font = .systemFont(ofSize: 19, weight: .semibold)
        title.textColor = .white

        errorMessageLabel.text = "请检查网络后重试（云端容器休眠唤醒约需 10~20 秒）"
        errorMessageLabel.font = .systemFont(ofSize: 13)
        errorMessageLabel.textColor = UIColor(white: 0.68, alpha: 1)
        errorMessageLabel.numberOfLines = 0
        errorMessageLabel.textAlignment = .center

        let retry = UIButton(type: .system)
        retry.setTitle("重新连接", for: .normal)
        retry.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        retry.setTitleColor(UIColor(red: 6/255, green: 8/255, blue: 13/255, alpha: 1), for: .normal)
        retry.backgroundColor = AppTheme.obsidian.accent
        retry.layer.cornerRadius = 11
        retry.contentEdgeInsets = UIEdgeInsets(top: 10, left: 26, bottom: 10, right: 26)
        retry.addTarget(self, action: #selector(handleRetry), for: .touchUpInside)

        [title, errorMessageLabel, retry].forEach { stack.addArrangedSubview($0) }
        errorOverlay.addSubview(stack)
        view.addSubview(errorOverlay)

        NSLayoutConstraint.activate([
            errorOverlay.topAnchor.constraint(equalTo: topChrome.bottomAnchor),
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorOverlay.bottomAnchor.constraint(equalTo: bottomBackdrop.topAnchor),
            stack.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorOverlay.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorOverlay.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorOverlay.trailingAnchor, constant: -28),
        ])
    }

    // MARK: - Theme & Navigation Synchronization

    private func applyNativeTheme(_ theme: AppTheme, pushToWeb: Bool) {
        currentTheme = theme
        UserDefaults.standard.set(theme.rawValue, forKey: themeStorageKey)
        overrideUserInterfaceStyle = theme.isDark ? .dark : .light
        setNeedsStatusBarAppearanceUpdate()

        view.backgroundColor = theme.bg
        webView?.backgroundColor = theme.bg
        webView?.scrollView.backgroundColor = theme.bg
        topChrome.backgroundColor = theme.barBg
        topHairline.backgroundColor = theme.hairline
        titleLabel.textColor = theme.ink
        progressView.progressTintColor = theme.accent
        refreshControl.tintColor = theme.accent

        [searchBtn, themeBtn, healthBtn, syncBtn].forEach { btn in
            btn.tintColor = theme.ink
            btn.backgroundColor = theme.segBg
        }
        rebuildThemeMenu()

        subSegment.backgroundColor = theme.segBg
        subSegment.selectedSegmentTintColor = theme.segSelected
        subSegment.setTitleTextAttributes([.foregroundColor: theme.muted, .font: UIFont.systemFont(ofSize: 12.5, weight: .medium)], for: .normal)
        subSegment.setTitleTextAttributes([.foregroundColor: theme.ink, .font: UIFont.systemFont(ofSize: 12.5, weight: .semibold)], for: .selected)

        bottomBackdrop.backgroundColor = theme.barBg
        bottomHairline.backgroundColor = theme.hairline
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = theme.barBg
        tabAppearance.shadowColor = .clear
        tabAppearance.stackedLayoutAppearance.normal.iconColor = theme.muted
        tabAppearance.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: theme.muted, .font: UIFont.systemFont(ofSize: 10.5, weight: .medium)]
        tabAppearance.stackedLayoutAppearance.selected.iconColor = theme.accent
        tabAppearance.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: theme.accent, .font: UIFont.systemFont(ofSize: 10.5, weight: .semibold)]
        bottomTabBar.standardAppearance = tabAppearance
        bottomTabBar.scrollEdgeAppearance = tabAppearance

        splashOverlay.backgroundColor = theme.bg
        splashTitle.textColor = theme.ink
        splashSubtitle.textColor = theme.muted
        splashSpinner.color = theme.accent
        errorOverlay.backgroundColor = theme.bg

        if pushToWeb {
            sendNativeCommand(["cmd": "theme", "theme": theme.rawValue])
        }
    }

    private func selectTab(_ index: Int, preferredKey: String? = nil, sendToWeb: Bool) {
        guard index >= 0 && index < tabs.count else { return }
        currentTabIndex = index
        let spec = tabs[index]
        titleLabel.text = spec.navTitle
        if let items = bottomTabBar.items, index < items.count {
            bottomTabBar.selectedItem = items[index]
        }

        let wantKey = preferredKey ?? lastKeyByTab[index] ?? spec.subItems[0].key
        let subIdx = spec.subItems.firstIndex(where: { $0.key == wantKey }) ?? 0
        let chosen = spec.subItems[subIdx]
        lastKeyByTab[index] = chosen.key
        activeSectionKey = chosen.key

        subSegment.removeAllSegments()
        if spec.subItems.count > 1 {
            for (i, item) in spec.subItems.enumerated() {
                subSegment.insertSegment(withTitle: item.label, at: i, animated: false)
            }
            subSegment.selectedSegmentIndex = subIdx
            subBarHeightConstraint.constant = 40
        } else {
            subBarHeightConstraint.constant = 0
        }
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }

        if sendToWeb {
            sendNativeCommand(["cmd": "nav", "key": chosen.key])
        }
    }

    private func sendNativeCommand(_ dict: [String: Any]) {
        var payload = dict
        payload["__lrNativeCmd"] = 1
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        let js = "if (window.__lrSendToInner) { window.__lrSendToInner(\(json)); } else { window.postMessage(\(json), '*'); }"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Actions

    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        hapticLight.impactOccurred()
        if item.tag == currentTabIndex {
            sendNativeCommand(["cmd": "scrollTop"])
            return
        }
        selectTab(item.tag, sendToWeb: true)
    }

    @objc private func handleSubSegmentChanged() {
        hapticSoft.selectionChanged()
        let spec = tabs[currentTabIndex]
        let idx = subSegment.selectedSegmentIndex
        guard idx >= 0 && idx < spec.subItems.count else { return }
        let chosen = spec.subItems[idx]
        lastKeyByTab[currentTabIndex] = chosen.key
        activeSectionKey = chosen.key
        sendNativeCommand(["cmd": "nav", "key": chosen.key])
    }

    @objc private func handleSearchTap() {
        hapticLight.impactOccurred()
        sendNativeCommand(["cmd": "search"])
    }

    @objc private func handleHealthTap() {
        hapticLight.impactOccurred()
        sendNativeCommand(["cmd": "health"])
    }

    @objc private func handleSyncTap() {
        hapticLight.impactOccurred()
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = Double.pi * 2
        spin.duration = 0.65
        syncBtn.imageView?.layer.add(spin, forKey: "spin")
        sendNativeCommand(["cmd": "sync"])
    }

    @objc private func handleScrollToTop() {
        hapticSoft.selectionChanged()
        sendNativeCommand(["cmd": "scrollTop"])
    }

    @objc private func handlePullToRefresh() {
        webView.reload()
    }

    @objc private func handleRetry() {
        loadTarget()
    }

    private func loadTarget() {
        errorOverlay.isHidden = true
        var req = URLRequest(url: targetURL)
        req.timeoutInterval = 35
        webView.load(req)
    }

    private func dismissSplash() {
        guard !splashDismissed else { return }
        splashDismissed = true
        UIView.animate(withDuration: 0.28, animations: {
            self.splashOverlay.alpha = 0
        }, completion: { _ in
            self.splashOverlay.isHidden = true
        })
    }

    // MARK: - WKScriptMessageHandler (Web → Native Sync)

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        if type == "ready" {
            dismissSplash()
        } else if type == "section", let key = body["key"] as? String, key != activeSectionKey {
            for (ti, spec) in tabs.enumerated() {
                if spec.subItems.contains(where: { $0.key == key }) {
                    selectTab(ti, preferredKey: key, sendToWeb: false)
                    break
                }
            }
        } else if type == "theme", let raw = body["theme"] as? String,
                  let t = AppTheme(rawValue: raw), t != currentTheme {
            applyNativeTheme(t, pushToWeb: false)
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        errorOverlay.isHidden = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.dismissSplash()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: Error) {
        refreshControl.endRefreshing()
        if (error as NSError).code == NSURLErrorCancelled { return }
        dismissSplash()
        errorMessageLabel.text = "\(error.localizedDescription)\n（首次唤醒容器约需 10~20 秒，请点击重试）"
        errorOverlay.isHidden = false
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}
