# 流动性雷达 · iOS 原生 IPA 构建工程

基于 Swift + `WKWebView` 的轻量级原生 iOS 应用，内嵌加载全球资金面看板（`https://modelscope.cn/studios/wwwwwewe/liquidity-radar?mode=full`）。

## 核心特性
- **原生全屏沉浸终端**：自动适配刘海屏 / 灵动岛 / 底部安全区，深曜石 `#06080d` 启动基底零白屏闪烁。
- **自动隐藏魔搭外层悬浮标**：内置 `WKUserScript` 主框架净化脚本，隐藏 `modelscope.cn` 右侧紫色悬浮球与外层壳元素，打开即纯净全屏看板。
- **原生交互体验**：支持下拉刷新、顶部琥珀金进度条、侧滑返回/前进、离线断网重试提示以及持久化 Cookie / 本地缓存。
- **零 Mac 依赖**：自带 GitHub Actions 免费 `macos-latest` + Xcode 自动编译打包未签名 ARM64 `.ipa` 流水线。

## 3 分钟免费获取 `.ipa` 安装包
1. 在 [GitHub](https://github.com/new) 新建一个仓库（公开或私有均可，例如 `liquidity-radar-ios`）。
2. 将本目录（含 `.github/workflows/build-ipa.yml`、`project.yml`、`LiquidityRadar/`）推送或上传到该仓库的 `main` 分支。
3. 打开仓库顶部的 **Actions** → 等待 **Build iOS IPA** 运行完成（约 2–3 分钟）。
4. 在本次运行页面底部的 **Artifacts** 中下载 **`LiquidityRadar-IPA`**，解压即得 **`LiquidityRadar-unsigned.ipa`**。
   - 也可在 Actions 页面手动点 **Run workflow**，会自动同时发布到仓库 **Releases** 页面供手机直接下载。

## 手机安装方式
产出的 `LiquidityRadar-unsigned.ipa` 为标准 ARM64 未签名包，兼容全部主流 iOS 签名/安装工具：
- **巨魔商店（TrollStore）**：直接导入即可永久安装，无需签名、永不过期。
- **轻松签 / 全能签 / 个人或企业证书**：导入 `.ipa` 签名安装。
- **Sideloadly / AltStore / 爱思助手**：使用 Apple ID 签名安装到 iPhone。
