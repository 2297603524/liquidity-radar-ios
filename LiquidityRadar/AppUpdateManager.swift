import SwiftUI
import UIKit
import CryptoKit

// MARK: - App 内更新检测 + 全能签专属软件源 + 离线数据库免重签热更新引擎

struct RemoteAppRelease: Identifiable {
    var id: String { version }
    let version: String
    let dateText: String
    let notes: String
    let downloadURL: String
    let sizeBytes: Int64
}

@MainActor
final class AppUpdateManager: ObservableObject {
    static let cdnSourceURL = "https://cdn.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/appstore.json"
    static let rawSourceURL = "https://raw.githubusercontent.com/2297603524/liquidity-radar-ios/main/appstore.json"
    nonisolated static let releasesPageURL = "https://github.com/2297603524/liquidity-radar-ios/releases/latest"
    static let dbManifestCdnURL = "https://cdn.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/db_manifest.json"
    static let dbManifestRawURL = "https://raw.githubusercontent.com/2297603524/liquidity-radar-ios/main/db_manifest.json"
    static let hotDBRollingURL = "https://github.com/2297603524/liquidity-radar-ios/releases/download/db-latest/titan_universe.db.gz"
    static let hotDBReleaseURL = "https://github.com/2297603524/liquidity-radar-ios/releases/latest/download/titan_universe.db.gz"

    @Published var latestRelease: RemoteAppRelease? = nil
    @Published var isChecking: Bool = false
    @Published var lastCheckMessage: String = "尚未检查更新"
    @Published var bannerDismissedVersion: String = ""
    /// 检测到 App 新版本且未被忽略时触发自动弹出更新弹窗
    @Published var pendingAutoPromptVersion: String = ""

    // 离线数据库免重签静默热更新状态（后台静默完成，绝不弹弹窗打扰用户）
    @Published private(set) var databaseRevision = 0
    @Published var isHotUpdatingDB: Bool = false
    @Published var hotDBProgressText: String = ""
    @Published var hotDBSuccessMessage: String? = nil
    @Published var hotDBErrorMessage: String? = nil
    @Published var remoteDBVersion: String? = nil
    @Published var remoteDBDownloadURL: String? = nil
    @Published var hasNewerOfflineDB: Bool = false

    private let ignoredVersionKey = "lr_ignored_app_version"
    private let hotDBVersionKey = "lr_hot_db_version"
    private var promptedSessionVersion: String = ""
    private var lastForegroundCheckAt: Date? = nil
    private var attemptedSilentDBVersions: Set<String> = []

    var ignoredAppVersion: String {
        UserDefaults.standard.string(forKey: ignoredVersionKey) ?? ""
    }

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "13.0.0"
    }

    var currentBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    var hasNewerAppVersion: Bool {
        guard let rel = latestRelease else { return false }
        return Self.isVersion(rel.version, newerThan: currentVersion)
    }

    var shouldShowOverviewBanner: Bool {
        guard hasNewerAppVersion, let rel = latestRelease else { return false }
        return bannerDismissedVersion != rel.version && ignoredAppVersion != rel.version
    }

    func markAutoPromptShown(version: String) {
        promptedSessionVersion = version
        if pendingAutoPromptVersion == version {
            pendingAutoPromptVersion = ""
        }
    }

    func ignoreAppVersion(_ version: String) {
        UserDefaults.standard.set(version, forKey: ignoredVersionKey)
        bannerDismissedVersion = version
        promptedSessionVersion = version
        pendingAutoPromptVersion = ""
    }

    /// 复制无延迟直连源链接，并尝试直接唤起全能签 / 签名器 App
    func openSignerOrCopySource(store: MarketStore) {
        UIPasteboard.general.string = Self.rawSourceURL
        RadarHaptics.light()
        let schemes = ["esign://", "gbox://", "scarlet://", "altstore://"]
        for s in schemes {
            if let u = URL(string: s), UIApplication.shared.canOpenURL(u) {
                store.showToast("已复制软件源链接，正在跳转签名工具…")
                UIApplication.shared.open(u)
                return
            }
        }
        store.showToast("已复制软件源链接，请打开全能签刷新更新")
    }

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 300
        return URLSession(configuration: cfg)
    }()

    /// 语义化版本号对比（如 8.0.19 > 8.0.0）
    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = remote.replacingOccurrences(of: "v", with: "", options: .caseInsensitive)
            .split(separator: ".").compactMap { Int($0) }
        let lParts = local.replacingOccurrences(of: "v", with: "", options: .caseInsensitive)
            .split(separator: ".").compactMap { Int($0) }
        let n = max(rParts.count, lParts.count)
        for i in 0..<n {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private nonisolated static func fetchAppRelease(from urlStr: String, session: URLSession) async -> RemoteAppRelease? {
        guard let url = URL(string: "\(urlStr)?t=\(Int(Date().timeIntervalSince1970))") else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let apps = root["apps"] as? [[String: Any]],
                  let first = apps.first,
                  let ver = first["version"] as? String, !ver.isEmpty else { return nil }
            let dl = (first["downloadURL"] as? String) ?? Self.releasesPageURL
            let desc = (first["versionDescription"] as? String) ?? "性能优化与功能升级"
            let dt = (first["versionDate"] as? String) ?? ""
            let sz = (first["size"] as? NSNumber)?.int64Value ?? 0
            return RemoteAppRelease(version: ver, dateText: String(dt.prefix(10)), notes: desc, downloadURL: dl, sizeBytes: sz)
        } catch {
            return nil
        }
    }

    private struct DBRelease: Decodable, Sendable {
        let version: String
        let updatedAt: String
        let downloadURL: String
        let sizeBytes: Int64
        let sha256: String?
    }
    private var latestDatabase: DBRelease?

    private nonisolated static func verifyFile(_ url: URL, expected: DBRelease) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              Int64(size) == expected.sizeBytes else { return false }
        guard let checksum = expected.sha256 else { return true }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hash = SHA256()
            while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
                if Task.isCancelled { return false }
                hash.update(data: data)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined() == checksum.lowercased()
        } catch { return false }
    }

    private nonisolated static func fetchDBManifest(from urlStr: String, session: URLSession) async -> DBRelease? {
        guard let url = URL(string: "\(urlStr)?t=\(Int(Date().timeIntervalSince1970))") else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let release = try? JSONDecoder().decode(DBRelease.self, from: data),
                  !release.version.isEmpty, release.updatedAt.count == 16,
                  release.sizeBytes > 1_000_000, release.sizeBytes < 1_073_741_824,
                  release.downloadURL.hasPrefix("https://github.com/2297603524/liquidity-radar-ios/releases/download/"),
                  release.downloadURL.hasSuffix("/titan_universe.db.gz") else { return nil }
            return release
        } catch {
            return nil
        }
    }

    /// 切回前台时带 5 分钟防抖检测（冷启动立即检测）
    func checkForUpdatesOnForeground() async {
        if let last = lastForegroundCheckAt, Date().timeIntervalSince(last) < 300 {
            return
        }
        await checkForUpdates(silent: true, allowAutoPrompt: true)
    }

    private func applyDetectedRelease(_ rel: RemoteAppRelease, allowAutoPrompt: Bool) {
        latestRelease = rel
        let isNewer = Self.isVersion(rel.version, newerThan: currentVersion)
        lastCheckMessage = isNewer
            ? "发现新版本 v\(rel.version)（当前 v\(currentVersion)）"
            : "已是最新版本 v\(currentVersion)"
        if isNewer && allowAutoPrompt && ignoredAppVersion != rel.version && promptedSessionVersion != rel.version {
            pendingAutoPromptVersion = rel.version
        }
    }

    func checkForUpdates(silent: Bool = true, allowAutoPrompt: Bool = true) async {
        if isChecking { return }
        isChecking = true
        lastForegroundCheckAt = Date()
        defer { isChecking = false }

        // 后台同步检测离线 SQLite 数据库：若有新版则全程静默热更新，绝不弹弹窗
        Task { await checkOfflineDBManifestAndSilentUpdate() }

        // 1. 并行拉取 GitHub Raw + jsDelivr CDN，取语义版本号更高的那份（0 秒延迟，无惧 CDN 缓存滞后）
        let s = session
        let fetched: [RemoteAppRelease] = await withTaskGroup(of: RemoteAppRelease?.self) { group in
            for u in [Self.rawSourceURL, Self.cdnSourceURL] {
                group.addTask { await Self.fetchAppRelease(from: u, session: s) }
            }
            var list: [RemoteAppRelease] = []
            for await item in group {
                if let r = item { list.append(r) }
            }
            return list
        }
        if let best = fetched.max(by: { Self.isVersion($1.version, newerThan: $0.version) }) {
            applyDetectedRelease(best, allowAutoPrompt: allowAutoPrompt)
            return
        }

        // 2. 终极兜底：GitHub Releases Latest API
        if let url = URL(string: "https://api.github.com/repos/2297603524/liquidity-radar-ios/releases/latest") {
            do {
                var req = URLRequest(url: url)
                req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                let (data, _) = try await session.data(for: req)
                if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let tag = root["tag_name"] as? String {
                    let ver = tag.replacingOccurrences(of: "v", with: "", options: .caseInsensitive)
                    let notes = (root["body"] as? String) ?? "最新旗舰版本发布"
                    let dt = String(((root["published_at"] as? String) ?? "").prefix(10))
                    var dl = (root["html_url"] as? String) ?? Self.releasesPageURL
                    var sz: Int64 = 0
                    if let assets = root["assets"] as? [[String: Any]],
                       let ipa = assets.first(where: { (($0["name"] as? String) ?? "").hasSuffix(".ipa") }) {
                        dl = (ipa["browser_download_url"] as? String) ?? dl
                        sz = (ipa["size"] as? NSNumber)?.int64Value ?? 0
                    }
                    let rel = RemoteAppRelease(version: ver, dateText: dt, notes: notes, downloadURL: dl, sizeBytes: sz)
                    applyDetectedRelease(rel, allowAutoPrompt: allowAutoPrompt)
                    return
                }
            } catch {}
        }

        if !silent {
            lastCheckMessage = "检查更新网络超时，请稍后重试"
        }
    }

    private func refreshDBManifest() async -> Bool {
        let s = session
        let candidates = await withTaskGroup(of: DBRelease?.self, returning: [DBRelease].self) { group in
            for url in [Self.dbManifestRawURL, Self.dbManifestCdnURL] {
                group.addTask { await Self.fetchDBManifest(from: url, session: s) }
            }
            var found = [DBRelease]()
            for await item in group {
                if let item { found.append(item) }
            }
            return found
        }
        guard let best = candidates.max(by: { $0.updatedAt < $1.updatedAt }) else { return false }
        let installed = await Task.detached(priority: .utility) { UniverseDB.shared.fetchStats().generatedAt }.value
        latestDatabase = best
        remoteDBVersion = best.version
        remoteDBDownloadURL = best.downloadURL
        hasNewerOfflineDB = best.updatedAt > installed
        return true
    }

    func checkOfflineDBManifestAndSilentUpdate() async {
        guard await refreshDBManifest(), let best = latestDatabase else { return }
        // 数据库有新版本时：后台全自动静默下载 + 流式解压 + 原子热替换，绝不跳弹窗打扰用户
        if hasNewerOfflineDB && !isHotUpdatingDB && !attemptedSilentDBVersions.contains(best.version) {
            attemptedSilentDBVersions.insert(best.version)
            _ = await hotUpdateOfflineDatabase(silent: true)
        }
    }

    /// 免重签、免重装 IPA：App 内直接热更新全市场离线 SQLite 数据库（支持后台静默模式）
    func hotUpdateOfflineDatabase(silent: Bool = false) async -> Bool {
        if isHotUpdatingDB { return false }
        isHotUpdatingDB = true
        if !silent {
            hotDBSuccessMessage = nil
            hotDBErrorMessage = nil
            hotDBProgressText = "正在连接全市场离线数据库镜像…"
        }
        defer {
            isHotUpdatingDB = false
            if silent { hotDBProgressText = "" }
        }

        if !silent {
            guard await refreshDBManifest() else {
                hotDBProgressText = ""
                hotDBErrorMessage = "未能获取数据库版本，请稍后重试。"
                return false
            }
        }
        guard hasNewerOfflineDB, let expected = latestDatabase else {
            if !silent {
                hotDBProgressText = ""
                hotDBSuccessMessage = "当前数据库已是最新版本"
            }
            return false
        }
        let mirrorURL = "https://edgeone.gh-proxy.com/" + expected.downloadURL
        let candidates = [mirrorURL, expected.downloadURL]
        for cand in candidates {
            guard let url = URL(string: cand) else { continue }
            do {
                let (file, response) = try await session.download(from: url)
                defer { try? FileManager.default.removeItem(at: file) }
                if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    if !silent { hotDBProgressText = "正在校验下载文件和数据库完整性…" }
                    let ok = await Task.detached(priority: .utility) {
                        guard Self.verifyFile(file, expected: expected),
                              UniverseDB.shared.installHotDatabase(fromGzippedFile: file) else { return false }
                        PinyinSearchEngine.shared.invalidate()
                        return true
                    }.value
                    if ok {
                        UserDefaults.standard.set(expected.version, forKey: hotDBVersionKey)
                        hasNewerOfflineDB = false
                        databaseRevision &+= 1
                        if !silent {
                            hotDBProgressText = ""
                            hotDBSuccessMessage = "离线库已更新至 \(expected.updatedAt)"
                        }
                        return true
                    }
                }
            } catch { /* 尝试下一镜像通道 */ }
        }
        attemptedSilentDBVersions.remove(expected.version)
        if !silent {
            hotDBProgressText = ""
            hotDBErrorMessage = "更新未完成，已保留原库。请检查网络、存储空间或稍后重试。"
        }
        return false
    }
}

// MARK: - 应用更新与全能签软件源管理中心（Sheet / 全屏入口）

struct AppUpdateCenterSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var copiedHint: String? = nil
    @State private var dbStats: UniverseDBStats? = nil
    @State private var isUsingHotDB: Bool = false
    @State private var isResettingDB: Bool = false

    private func reloadDBStatus() async {
        let info = await Task.detached(priority: .utility) {
            (UniverseDB.shared.fetchStats(), UniverseDB.shared.isUsingHotUpdatedDB)
        }.value
        guard !Task.isCancelled else { return }
        dbStats = info.0
        isUsingHotDB = info.1
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 1. 当前版本与检测状态卡
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("观潮 · 应用更新中心")
                                    .font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                                Text("当前版本 v\(updater.currentVersion) (Build \(updater.currentBuild))")
                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Button {
                                RadarHaptics.light()
                                Task { await updater.checkForUpdates(silent: false, allowAutoPrompt: false) }
                            } label: {
                                if updater.isChecking {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(theme.onAccent)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Capsule().fill(theme.accent))
                                }
                            }
                            .disabled(updater.isChecking)
                        }

                        HStack(spacing: 7) {
                            Image(systemName: updater.hasNewerAppVersion ? "sparkles" : "checkmark.seal.fill")
                                .foregroundStyle(updater.hasNewerAppVersion ? theme.accent : theme.rawGreen)
                            Text(updater.lastCheckMessage)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(updater.hasNewerAppVersion ? theme.accent : theme.inkSecondary)
                        }

                        if let rel = updater.latestRelease {
                            Divider().overlay(theme.hairline)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("线上最新版：v\(rel.version)")
                                        .font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                    Spacer()
                                    if rel.sizeBytes > 0 {
                                        Text(String(format: "%.1f MB", Double(rel.sizeBytes) / 1048576.0))
                                            .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    if !rel.dateText.isEmpty {
                                        Text(rel.dateText).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                }
                                Text(rel.notes)
                                    .font(.system(size: 12)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

                                HStack(spacing: 8) {
                                    Button {
                                        if let u = URL(string: rel.downloadURL) { openURL(u) }
                                    } label: {
                                        Label("下载最新版 IPA（导入全能签）", systemImage: "arrow.down.circle.fill")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(theme.onAccent)
                                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.accent))
                                    }
                                    .buttonStyle(ScalePressStyle())
                                }
                            }
                        }
                    }
                    .radarCard(highlight: updater.hasNewerAppVersion)

                    // 2. 全能签专属软件源（一次添加，以后每次发版在全能签内直接点更新！）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "signature").foregroundStyle(theme.accent)
                            Text("全能签专属自动软件源（强烈推荐）")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        }

                        Text("只需在「全能签 → 软件源 → 添加源」粘贴一次下方链接。以后每次发布新版本，软件源会自动同步最新版本号与安装包，在全能签里直接点「下载并签名安装」原地覆盖升级，持仓、预警、自选数据 100% 自动保留！")
                            .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

                        sourceRow(title: "高速 CDN 源（国内推荐）", url: AppUpdateManager.cdnSourceURL)
                        sourceRow(title: "GitHub 原始源（备用）", url: AppUpdateManager.rawSourceURL)

                        if let hint = copiedHint {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.rawGreen)
                                Text(hint).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawGreen)
                            }
                        }
                    }
                    .radarCard()

                    // 3. 离线数据库免重签热更新（扩股 / 补K线 / 新研报无需重新签名！）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "bolt.horizontal.circle.fill").foregroundStyle(theme.blue)
                            Text("App 内热更新全市场离线库（免重签）")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        }

                        Text("本机数据库生成于 \(dbStats?.generatedAt ?? "读取中…")。行情、研究样本和财报各有更新日期。仅在检测到更新时下载并校验。")
                            .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

                        HStack(spacing: 8) {
                            infoChip("当前来源", isUsingHotDB ? "App内热更新库" : "随包内置库")
                            infoChip("A股/旗舰", dbStats.map { "\($0.stocksCount) / \($0.universeCount)" } ?? "—")
                            infoChip("历史K线", dbStats.map { "\($0.klineBarsCount / 10000)万根" } ?? "—")
                        }

                        if updater.isHotUpdatingDB {
                            HStack(spacing: 9) {
                                ProgressView()
                                Text(updater.hotDBProgressText).font(.system(size: 12)).foregroundStyle(theme.accent)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(theme.cardSecondary))
                        }

                        if let okMsg = updater.hotDBSuccessMessage {
                            Text("✓ \(okMsg)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawGreen)
                        }
                        if let errMsg = updater.hotDBErrorMessage {
                            Text("⚠︎ \(errMsg)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawRed)
                        }

                        HStack(spacing: 9) {
                            Button {
                                RadarHaptics.medium()
                                Task {
                                    let ok = await updater.hotUpdateOfflineDatabase()
                                    if ok {
                                        await reloadDBStatus()
                                        store.showToast("离线全市场数据库热更新完成")
                                    }
                                }
                            } label: {
                                Label(updater.isHotUpdatingDB ? "正在热更新…" : "一键热更新离线库", systemImage: "arrow.down.doc.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.blue))
                            }
                            .buttonStyle(ScalePressStyle())
                            .disabled(updater.isHotUpdatingDB || isResettingDB)

                            if isUsingHotDB {
                                Button(isResettingDB ? "恢复中…" : "恢复内置") {
                                    guard !isResettingDB else { return }
                                    isResettingDB = true
                                    Task {
                                        await Task.detached(priority: .userInitiated) {
                                            UniverseDB.shared.resetToBundledDatabase()
                                            PinyinSearchEngine.shared.invalidate()
                                        }.value
                                        await reloadDBStatus()
                                        isResettingDB = false
                                        store.showToast("已恢复内置离线库")
                                    }
                                }
                                .disabled(isResettingDB || updater.isHotUpdatingDB)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(theme.inkSecondary)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary))
                            }
                        }
                    }
                    .radarCard()
                }
                .padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("更新与全能签软件源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task {
                await reloadDBStatus()
                if updater.latestRelease == nil {
                    await updater.checkForUpdates(silent: true, allowAutoPrompt: false)
                }
            }
        }
    }

    private func sourceRow(title: String, url: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Button {
                    UIPasteboard.general.string = url
                    RadarHaptics.light()
                    copiedHint = "已复制「\(title)」，打开全能签 → 软件源 → 添加源粘贴即可"
                    store.showToast("已复制全能签软件源链接")
                } label: {
                    Label("复制源链接", systemImage: "doc.on.doc.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(theme.accent))
                }
            }
            Text(url)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.inkMuted)
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.75)))
    }

    private func infoChip(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.cardSecondary.opacity(0.7)))
    }
}

// MARK: - 启动/切前台自动发现新版升级弹窗（仅 App 发新版时弹出，数据库热更保持后台静默）

struct AppAutoUpdatePromptSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if let rel = updater.latestRelease {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(theme.accent.opacity(0.18))
                                    .frame(width: 48, height: 48)
                                Image(systemName: "arrow.down.app.fill")
                                    .font(.system(size: 23, weight: .bold))
                                    .foregroundStyle(theme.accent)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("发现观潮新版本 v\(rel.version)")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                let szTxt = rel.sizeBytes > 0 ? String(format: " · %.1f MB", Double(rel.sizeBytes) / 1048576.0) : ""
                                Text("当前 v\(updater.currentVersion) → 最新 v\(rel.version)\(szTxt)")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text("本次更新内容")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(theme.accent)
                                Spacer()
                                if !rel.dateText.isEmpty {
                                    Text(rel.dateText)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                }
                            }
                            Text(rel.notes)
                                .font(.system(size: 13))
                                .lineSpacing(4)
                                .foregroundStyle(theme.inkSecondary)
                        }
                        .radarCard(padding: 13)

                        VStack(spacing: 10) {
                            Button {
                                RadarHaptics.medium()
                                if let u = URL(string: rel.downloadURL) {
                                    openURL(u)
                                }
                                dismiss()
                            } label: {
                                Label("立即下载新版 IPA（国内高速镜像）", systemImage: "arrow.down.circle.fill")
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(theme.onAccent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12.5)
                                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(theme.accent))
                            }
                            .buttonStyle(ScalePressStyle())

                            Button {
                                updater.openSignerOrCopySource(store: store)
                                dismiss()
                            } label: {
                                Label("复制软件源并打开全能签覆盖升级", systemImage: "signature")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary))
                            }
                            .buttonStyle(ScalePressStyle())
                        }

                        Text("全能签覆盖签名安装后，自选、持仓账本与预警规则 100% 自动保留。离线数据库支持后台静默更新，无需重签。")
                            .font(.system(size: 11.5))
                            .lineSpacing(3)
                            .foregroundStyle(theme.inkMuted)

                        HStack(spacing: 12) {
                            Button {
                                RadarHaptics.light()
                                dismiss()
                            } label: {
                                Text("稍后提醒")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.inkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)

                            Divider().frame(height: 16).overlay(theme.hairline)

                            Button {
                                RadarHaptics.light()
                                updater.ignoreAppVersion(rel.version)
                                dismiss()
                            } label: {
                                Text("忽略 v\(rel.version)")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.inkMuted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Text("正在读取最新版本信息…")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                .padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("发现新版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}
