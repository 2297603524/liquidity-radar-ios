import UIKit
import WebKit

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let targetURL = URL(string: "https://modelscope.cn/studios/wwwwwewe/liquidity-radar?mode=full")!
    private let bgColor = UIColor(red: 6.0 / 255.0, green: 8.0 / 255.0, blue: 13.0 / 255.0, alpha: 1.0)
    private let accentColor = UIColor(red: 229.0 / 255.0, green: 169.0 / 255.0, blue: 60.0 / 255.0, alpha: 1.0)

    private var webView: WKWebView!
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let refreshControl = UIRefreshControl()
    private let splashOverlay = UIView()
    private let splashStatusLabel = UILabel()
    private let errorOverlay = UIView()
    private let errorMessageLabel = UILabel()
    private var progressObservation: NSKeyValueObservation?
    private var splashDismissed = false

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bgColor
        setupWebView()
        setupProgressBar()
        setupSplashOverlay()
        setupErrorOverlay()
        loadTarget()
    }

    deinit {
        progressObservation?.invalidate()
    }

    /// 注入到外层 modelscope.cn 主框架的净化脚本：
    /// 隐藏魔搭右侧悬浮按钮与外层多余壳元素，保留内部看板 iframe 全屏铺满。
    private func makeShellCleanerScript() -> WKUserScript {
        let js = """
        (function() {
          if (location.hostname.indexOf('modelscope.cn') < 0) return;
          var css = [
            'html, body { background: #06080d !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; height: 100% !important; }',
            'header, nav, footer, [class*="float" i], [class*="Float"], [class*="suspend" i], [class*="watermark" i], [class*="StudioFloat"], [class*="drawer-btn" i], [class*="sideBtn" i], [class*="right-bar" i], [class*="feedback" i] { display: none !important; visibility: hidden !important; pointer-events: none !important; }',
            'iframe#iFrameResizer0, iframe[src*="ms.show"] { position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100dvh !important; border: 0 !important; z-index: 99999 !important; background: #06080d !important; }'
          ].join('\\n');
          function inject() {
            if (!document.getElementById('lr-native-clean')) {
              var st = document.createElement('style');
              st.id = 'lr-native-clean';
              st.textContent = css;
              (document.head || document.documentElement).appendChild(st);
            }
            // 兜底移除固定在右侧边缘的悬浮按钮（不误伤看板 iframe 及其祖先）
            var frame = document.querySelector('iframe#iFrameResizer0, iframe[src*="ms.show"]');
            document.querySelectorAll('div, button, a, aside').forEach(function(el) {
              if (frame && (el === frame || el.contains(frame))) return;
              var cs = window.getComputedStyle(el);
              if (cs && cs.position === 'fixed') {
                var r = el.getBoundingClientRect();
                if (r.width > 0 && r.width < 180 && r.height > 0 && r.height < 180) {
                  el.style.setProperty('display', 'none', 'important');
                }
              }
            });
          }
          inject();
          var mo = new MutationObserver(inject);
          mo.observe(document.documentElement, { childList: true, subtree: true });
          setTimeout(inject, 600);
          setTimeout(inject, 2000);
          setTimeout(inject, 4500);
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
    }

    private func setupWebView() {
        let controller = WKUserContentController()
        controller.addUserScript(makeShellCleanerScript())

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
        webView.backgroundColor = bgColor
        webView.scrollView.backgroundColor = bgColor
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1 LiquidityRadarApp/1.0"

        refreshControl.tintColor = accentColor
        refreshControl.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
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
        progressView.progressTintColor = accentColor
        progressView.isHidden = true

        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2.0),
        ])
    }

    private func setupSplashOverlay() {
        splashOverlay.translatesAutoresizingMaskIntoConstraints = false
        splashOverlay.backgroundColor = bgColor

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12

        let title = UILabel()
        title.text = "流动性雷达"
        title.font = .systemFont(ofSize: 24, weight: .bold)
        title.textColor = UIColor(red: 242.0 / 255.0, green: 245.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0)

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = accentColor
        spinner.startAnimating()

        splashStatusLabel.text = "正在连接全球资金面实时终端…"
        splashStatusLabel.font = .systemFont(ofSize: 13, weight: .regular)
        splashStatusLabel.textColor = UIColor(red: 134.0 / 255.0, green: 148.0 / 255.0, blue: 176.0 / 255.0, alpha: 1.0)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(spinner)
        stack.addArrangedSubview(splashStatusLabel)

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
        errorOverlay.backgroundColor = bgColor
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

        errorMessageLabel.text = "请检查手机网络后重试（首次唤醒云端容器可能需要 10~20 秒）"
        errorMessageLabel.font = .systemFont(ofSize: 13)
        errorMessageLabel.textColor = UIColor(white: 0.65, alpha: 1.0)
        errorMessageLabel.numberOfLines = 0
        errorMessageLabel.textAlignment = .center

        let retry = UIButton(type: .system)
        retry.setTitle("重新连接", for: .normal)
        retry.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        retry.setTitleColor(bgColor, for: .normal)
        retry.backgroundColor = accentColor
        retry.layer.cornerRadius = 10
        retry.contentEdgeInsets = UIEdgeInsets(top: 10, left: 26, bottom: 10, right: 26)
        retry.addTarget(self, action: #selector(handleRetry), for: .touchUpInside)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(errorMessageLabel)
        stack.addArrangedSubview(retry)

        errorOverlay.addSubview(stack)
        view.addSubview(errorOverlay)

        NSLayoutConstraint.activate([
            errorOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorOverlay.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorOverlay.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorOverlay.trailingAnchor, constant: -32),
        ])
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

    @objc private func handlePullToRefresh() {
        webView.reload()
    }

    @objc private func handleRetry() {
        loadTarget()
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        errorOverlay.isHidden = true
        // 留出 0.6s 让内嵌 iframe 与壳净化脚本就位再淡出启动页
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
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
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        dismissSplash()
        errorMessageLabel.text = "\(error.localizedDescription)\n（首次唤醒容器可能需要 10~20 秒，请点击重试）"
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
