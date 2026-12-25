# 流动性雷达 · iOS 纯原生版 (v3.0.0)

100% 纯原生 SwiftUI + Apple `Swift Charts` 打造的全球宏观与资金面金融终端（**零 WKWebView**、**零外部托管唤醒延迟**）。

## 核心特性
- **0.1 秒秒开**：应用包内嵌入最新离线数据基线（`baseline.json`），冷启动无需等待网络白屏。
- **并发直连实时更新**：原生 `URLSession` 并发直连东方财富（两融/全球股指/COMEX 金铜）、蛋卷基金（62 指数实时估值）、CBOE（VIX）、美国财政部（10Y TIPS）、Bitstamp/Gate.io（BTC）。
- **Apple Stocks 级原生交互**：
  - 5 大原生 Tab（总览 / 资金面 / 行情 / 宏观 / 估值）+ 大标题折叠导航栏
  - `Swift Charts` 曲线支持手指滑动逐日精准追踪 + `UISelectionFeedbackGenerator` 触感反馈
  - 原生下拉刷新、原生 `.searchable` 实时检索 62 只指数、原生底部抽屉数据源健康诊断
  - 内置三大主题：`墨曜终端` / `金融时报` / `极昼冰川`

## 构建说明
推送到 `main` 分支后，GitHub Actions（`macos-15-intel` + 预编译 XcodeGen）自动构建未签名 ARM64 Release `.ipa` 并发布到 GitHub Releases。
