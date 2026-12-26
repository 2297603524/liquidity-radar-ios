import SwiftUI
import UIKit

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
    static let releasesPageURL = "https://github.com/2297603524/liquidity-radar-ios/releases/latest"
    static let dbManifestCdnURL = "https://cdn.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/db_manifest.json"
    static let dbManifestRawURL = "https://raw.githubusercontent.com/2297603524/liquidity-radar-ios/main/db_manifest.json"
    static let hotDBRollingURL = "https://github.com/2297603524/liquidity-radar-ios/releases/download/db-latest/titan_universe.db.gz"
    static let hotDBReleaseURL = "https://github.com/2297603524/liquidity-radar-ios/releases/latest/download/titan_universe.db.gz"

    @Published var latestRelease: RemoteAppRelease? = nil
    @Published var isChecking: Bool = false
    @Published var lastCheckMessage: String = "尚未检查更新"
    @Published var bannerDismissedVersion: String = ""

    // 离线数据库免重签热更新状态（自动检测每周云端增量新库）
    @Published var isHotUpdatingDB: Bool = false
    @Published var hotDBProgressText: String = ""
    @Published var hotDBSuccessMessage: String? = nil
    @Published var hotDBErrorMessage: String? = nil
    @Published var remoteDBVersion: String? = nil
    @Published var remoteDBDownloadURL: String? = nil
    @Published var hasNewerOfflineDB: Bool = false

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "8.0.0"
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
        return bannerDismissedVersion != rel.version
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

    func checkForUpdates(silent: Bool = true) async {
        if isChecking { return }
        isChecking = true
        defer { isChecking = false }

        // 同步检测云端每周自动增量更新的离线 SQLite 清单（db_manifest.json）
        Task { await checkOfflineDBManifest() }

        // 1. 优先拉取国内高速 CDN 托管的全能签软件源 JSON -> 失败自动回退 GitHub Raw
        let urls = [Self.cdnSourceURL, Self.rawSourceURL]
        for urlStr in urls {
            guard let url = URL(string: "\(urlStr)?t=\(Int(Date().timeIntervalSince1970))") else { continue }
            do {
                let (data, resp) = try await session.data(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { continue }
                if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let apps = root["apps"] as? [[String: Any]],
                   let first = apps.first,
                   let ver = first["version"] as? String, !ver.isEmpty {
                    let dl = (first["downloadURL"] as? String) ?? Self.releasesPageURL
                    let desc = (first["versionDescription"] as? String) ?? "性能优化与功能升级"
                    let dt = (first["versionDate"] as? String) ?? ""
                    let sz = (first["size"] as? NSNumber)?.int64Value ?? 0
                    let rel = RemoteAppRelease(version: ver, dateText: String(dt.prefix(10)), notes: desc, downloadURL: dl, sizeBytes: sz)
                    latestRelease = rel
                    lastCheckMessage = Self.isVersion(ver, newerThan: currentVersion)
                        ? "发现新版本 v\(ver)（当前 v\(currentVersion)）"
                        : "已是最新版本 v\(currentVersion)"
                    return
                }
            } catch {
                continue
            }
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
                    latestRelease = RemoteAppRelease(version: ver, dateText: dt, notes: notes, downloadURL: dl, sizeBytes: sz)
                    lastCheckMessage = Self.isVersion(ver, newerThan: currentVersion)
                        ? "发现新版本 v\(ver)（当前 v\(currentVersion)）"
                        : "已是最新版本 v\(currentVersion)"
                    return
                }
            } catch {}
        }

        if !silent {
            lastCheckMessage = "检查更新网络超时，请稍后重试"
        }
    }

    func checkOfflineDBManifest() async {
        let localInstalledVer = UserDefaults.standard.string(forKey: "lr_hot_db_version") ?? "2026.12.26"
        for uStr in [Self.dbManifestCdnURL, Self.dbManifestRawURL] {
            guard let url = URL(string: "\(uStr)?t=\(Int(Date().timeIntervalSince1970))") else { continue }
            do {
                let (data, resp) = try await session.data(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let ver = root["version"] as? String else { continue }
                remoteDBVersion = ver
                remoteDBDownloadURL = root["downloadURL"] as? String
                hasNewerOfflineDB = (ver > localInstalledVer)
                return
            } catch { continue }
        }
    }

    /// 免重签、免重装 IPA：App 内直接热更新全市场 279MB+ 离线 SQLite 数据库（股票池 / 433万K线 / 8季财报 / 危机 / 研报）
    func hotUpdateOfflineDatabase() async -> Bool {
        if isHotUpdatingDB { return false }
        isHotUpdatingDB = true
        hotDBSuccessMessage = nil
        hotDBErrorMessage = nil
        hotDBProgressText = "正在连接全市场离线数据库镜像…"
        defer { isHotUpdatingDB = false }

        var urls: [String] = []
        if let custom = remoteDBDownloadURL, !custom.isEmpty { urls.append(custom) }
        urls.append(Self.hotDBRollingURL)
        urls.append(Self.hotDBReleaseURL)
        for (idx, uStr) in urls.enumerated() {
            guard let url = URL(string: "\(uStr)?t=\(Int(Date().timeIntervalSince1970))") else { continue }
            hotDBProgressText = idx == 0 ? "正在从官方 Release 下载最新 279MB+ 全市场离线库…" : "正在切换备用源下载全市场库…"
            do {
                let (localTmp, resp) = try await session.download(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { continue }
                hotDBProgressText = "下载完成，正在流式解压并校验 SQLite 数据完整性…"
                let ok = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.installHotDatabase(fromGzippedFile: localTmp)
                }.value
                try? FileManager.default.removeItem(at: localTmp)
                if ok {
                    if let rv = remoteDBVersion {
                        UserDefaults.standard.set(rv, forKey: "lr_hot_db_version")
                        hasNewerOfflineDB = false
                    }
                    let st = UniverseDB.shared.fetchStats()
                    hotDBProgressText = ""
                    hotDBSuccessMessage = "热更新成功！已生效 \(st.stocksCount) A股 · \(st.universeCount) 旗舰 · \(st.klineBarsCount / 10000) 万根 K 线（无需重签）"
                    return true
                }
            } catch {
                continue
            }
        }
        hotDBProgressText = ""
        hotDBErrorMessage = "离线数据库热更新失败，请检查网络连接后重试"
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
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                Task { await updater.checkForUpdates(silent: false) }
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
                        let st = UniverseDB.shared.fetchStats()
                        HStack {
                            Image(systemName: "bolt.horizontal.circle.fill").foregroundStyle(theme.blue)
                            Text("App 内热更新全市场离线库（免重签）")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        }

                        Text("行情、快讯与宏观数据已自动实时更新；如果扩充了全市场 5,504 股、527 全球旗舰历史 K 线、危机案例或 60 章书库，可在此直接热更新离线数据库，无需在全能签重新签名！")
                            .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

                        HStack(spacing: 8) {
                            infoChip("当前来源", UniverseDB.shared.isUsingHotUpdatedDB ? "App内热更新库" : "随包内置库")
                            infoChip("A股/旗舰", "\(st.stocksCount) / \(st.universeCount)")
                            infoChip("历史K线", "\(st.klineBarsCount / 10000)万根")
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
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                Task {
                                    let ok = await updater.hotUpdateOfflineDatabase()
                                    if ok { store.showToast("离线全市场数据库热更新完成") }
                                }
                            } label: {
                                Label(updater.isHotUpdatingDB ? "正在热更新…" : "一键热更新离线库", systemImage: "arrow.down.doc.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.blue))
                            }
                            .buttonStyle(ScalePressStyle())
                            .disabled(updater.isHotUpdatingDB)

                            if UniverseDB.shared.isUsingHotUpdatedDB {
                                Button("恢复内置") {
                                    UniverseDB.shared.resetToBundledDatabase()
                                    store.showToast("已恢复内置离线库")
                                }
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
                if updater.latestRelease == nil {
                    await updater.checkForUpdates(silent: true)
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
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
