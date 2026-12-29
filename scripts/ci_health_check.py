"""
观潮 (GuanChao) 线上 App 链路与云端数据每日健康巡检脚本。

纯 Python 3 标准库实现，既可在 GitHub Actions 中定时执行，也可在本地随时运行。
检查 6 项线上健康指标：
  1. GitHub Actions 定时任务状态（daily-data-refresh.yml / weekly-db-refresh.yml）
  2. baseline.json 新鲜度（<= 72 小时）与核心 GLI/CLI 字段
  3. central_banks_live.json 结构与央行数量（>= 10）
  4. db_manifest.json 新鲜度（<= 10 天）与 db-latest 资产 GZIP 可达性
  5. appstore.json（GitHub Raw vs jsDelivr CDN）Bundle ID、版本号与下载链接一致性
  6. EdgeOne 国内 IPA 镜像 HTTP 200/206 与 ZIP 文件头（PK\\x03\\x04）

用法：
    python -B -X utf8 ios/scripts/ci_health_check.py
    python -B -X utf8 ios/scripts/ci_health_check.py --report health_report.md
"""

import argparse
import datetime
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

REPO = "2297603524/liquidity-radar-ios"
BRANCH = "main"
BUNDLE_ID = "com.liquidityradar.app"
BJ_TZ = datetime.timezone(datetime.timedelta(hours=8))
UA = "GuanChao-HealthMonitor/1.0"


def bj_now() -> datetime.datetime:
    return datetime.datetime.now(BJ_TZ)


def gh_headers() -> dict[str, str]:
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": UA,
    }
    token = (os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or "").strip()
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def http_get_bytes(url: str, headers: dict[str, str] | None = None, timeout: int = 30, read_bytes: int | None = None) -> tuple[int, dict, bytes]:
    hdrs = {"User-Agent": UA}
    if headers:
        hdrs.update(headers)
    req = urllib.request.Request(url, headers=hdrs)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read(read_bytes) if read_bytes is not None else resp.read()
        return resp.status, dict(resp.headers.items()), data


def http_get_json(url: str, headers: dict[str, str] | None = None, timeout: int = 30):
    _status, _hdrs, raw = http_get_bytes(url, headers=headers, timeout=timeout)
    return json.loads(raw.decode("utf-8"))


def parse_bj_datetime(text: str) -> datetime.datetime:
    cleaned = (text or "").strip()
    for fmt in ("%Y-%m-%d %H:%M", "%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%SZ", "%Y-%m-%d"):
        try:
            dt = datetime.datetime.strptime(cleaned, fmt)
            if fmt.endswith("Z"):
                return dt.replace(tzinfo=datetime.timezone.utc).astimezone(BJ_TZ)
            return dt.replace(tzinfo=BJ_TZ)
        except ValueError:
            continue
    raise ValueError(f"无法解析时间格式：{cleaned!r}")


def check_workflows() -> tuple[str, bool, str]:
    name = "GitHub Actions 定时刷新状态"
    workflows = ("daily-data-refresh.yml", "weekly-db-refresh.yml")
    details = []
    ok = True
    for wf in workflows:
        try:
            data = http_get_json(
                f"https://api.github.com/repos/{REPO}/actions/workflows/{wf}/runs?per_page=5",
                headers=gh_headers(),
            )
            runs = data.get("workflow_runs") or []
            completed = [r for r in runs if r.get("status") == "completed"]
            if not completed:
                details.append(f"{wf}: 暂无已完成记录")
                continue
            latest = completed[0]
            conc = latest.get("conclusion")
            updated = latest.get("updated_at", "")
            run_num = latest.get("run_number", "?")
            details.append(f"{wf} #{run_num}={conc} ({updated})")
            if conc == "failure":
                ok = False
        except Exception as ex:
            ok = False
            details.append(f"{wf}: 查询失败 ({type(ex).__name__}: {ex})")
    return name, ok, " | ".join(details)


def check_baseline() -> tuple[str, bool, str]:
    name = "baseline.json 新鲜度与结构"
    url = f"https://raw.githubusercontent.com/{REPO}/{BRANCH}/LiquidityRadar/Resources/baseline.json"
    try:
        data = http_get_json(url)
        gen_str = data.get("generatedAt", "")
        gen_dt = parse_bj_datetime(gen_str)
        age_hours = (bj_now() - gen_dt).total_seconds() / 3600.0
        lv2 = data.get("liquidityV2") or {}
        gli = (lv2.get("gli") or {}).get("score")
        cli = (lv2.get("cli") or {}).get("score")
        scores_ok = isinstance(gli, (int, float)) and isinstance(cli, (int, float))
        fresh_ok = age_hours <= 72.0
        ok = scores_ok and fresh_ok
        detail = f"generatedAt={gen_str} (距今 {age_hours:.1f}h, 阈值<=72h) | GLI={gli} CLI={cli}"
        return name, ok, detail
    except Exception as ex:
        return name, False, f"检查失败：{type(ex).__name__}: {ex}"


def check_central_banks() -> tuple[str, bool, str]:
    name = "central_banks_live.json 结构"
    url = f"https://raw.githubusercontent.com/{REPO}/{BRANCH}/LiquidityRadar/Resources/central_banks_live.json"
    try:
        data = http_get_json(url)
        ok = isinstance(data, list) and len(data) >= 10
        count = len(data) if isinstance(data, list) else -1
        return name, ok, f"央行数量={count} (阈值>=10)"
    except Exception as ex:
        return name, False, f"检查失败：{type(ex).__name__}: {ex}"


def check_db_manifest() -> tuple[str, bool, str]:
    name = "db_manifest.json 与 db-latest 资产"
    url = f"https://raw.githubusercontent.com/{REPO}/{BRANCH}/db_manifest.json"
    try:
        data = http_get_json(url)
        upd_str = data.get("updatedAt", "")
        upd_dt = parse_bj_datetime(upd_str)
        age_days = (bj_now() - upd_dt).total_seconds() / 86400.0
        bars = int(data.get("barsCount") or 0)
        stocks = int(data.get("stocksCount") or 0)
        dl_url = (data.get("downloadURL") or "").strip()
        if not dl_url:
            return name, False, "downloadURL 为空"

        try:
            status, _hdrs, head = http_get_bytes(dl_url, headers={"Range": "bytes=0-3"}, read_bytes=4)
        except urllib.error.HTTPError as he:
            return (
                name,
                False,
                f"ver={data.get('version')} updatedAt={upd_str} | downloadURL 返回 HTTP {he.code} ({dl_url})",
            )
        except Exception as dl_ex:
            return (
                name,
                False,
                f"ver={data.get('version')} updatedAt={upd_str} | downloadURL 请求失败 {type(dl_ex).__name__}: {dl_ex}",
            )
        is_gzip = head[:2] == b"\x1f\x8b"
        ok = (age_days <= 10.0) and (bars > 0) and (stocks > 0) and (status in (200, 206)) and is_gzip
        detail = (
            f"ver={data.get('version')} updatedAt={upd_str} (距今 {age_days:.1f}d, 阈值<=10d) | "
            f"bars={bars} stocks={stocks} | HTTP {status} gzip={is_gzip}"
        )
        return name, ok, detail
    except Exception as ex:
        return name, False, f"检查失败：{type(ex).__name__}: {ex}"


def extract_app_info(doc: dict) -> tuple[str, str, str]:
    app = (doc.get("apps") or [{}])[0]
    bid = str(app.get("bundleIdentifier") or "")
    ver = str(app.get("version") or (app.get("versions") or [{}])[0].get("version") or "")
    dl = str(app.get("downloadURL") or (app.get("versions") or [{}])[0].get("downloadURL") or "")
    return bid, ver, dl


def check_appstore() -> tuple[tuple[str, bool, str], str]:
    name = "appstore.json 直连与 jsDelivr 一致性"
    raw_url = f"https://raw.githubusercontent.com/{REPO}/{BRANCH}/appstore.json"
    cdn_url = f"https://cdn.jsdelivr.net/gh/{REPO}@{BRANCH}/appstore.json"
    try:
        raw_bid, raw_ver, raw_dl = extract_app_info(http_get_json(raw_url))
        cdn_bid, cdn_ver, cdn_dl = extract_app_info(http_get_json(cdn_url))
        ok = (
            raw_bid == BUNDLE_ID
            and cdn_bid == BUNDLE_ID
            and bool(raw_ver)
            and raw_ver == cdn_ver
            and bool(raw_dl)
            and bool(cdn_dl)
        )
        detail = f"bundle={raw_bid} | RAW={raw_ver} vs CDN={cdn_ver} | dl={'OK' if raw_dl else 'EMPTY'}"
        return (name, ok, detail), raw_dl
    except Exception as ex:
        return (name, False, f"检查失败：{type(ex).__name__}: {ex}"), ""


def check_edgeone_ipa(dl_url: str) -> tuple[str, bool, str]:
    name = "EdgeOne 国内 IPA 镜像可用性"
    if not dl_url:
        return name, False, "未获取到 IPA 下载链接"
    zip_magic = b"PK\x03\x04"
    last_err = ""
    for hdrs in (
        {"Range": "bytes=0-15", "User-Agent": "Mozilla/5.0"},
        {"User-Agent": "curl/8.7.1"},
    ):
        try:
            status, _rh, head = http_get_bytes(dl_url, headers=hdrs, timeout=30, read_bytes=16)
            is_zip = head[:4] == zip_magic
            if status in (200, 206) and is_zip:
                return name, True, f"HTTP {status} | ZIP头校验通过 | url={dl_url}"
            last_err = f"HTTP {status} is_zip={is_zip}"
        except Exception as ex:
            last_err = f"{type(ex).__name__}: {ex}"
    return name, False, f"镜像校验失败：{last_err} | url={dl_url}"


def send_webhook_alert(webhook_url: str, title: str, body: str) -> None:
    payload = {
        "msg_type": "text",
        "content": {"text": f"{title}\n\n{body}"},
        "text": {"content": f"{title}\n\n{body}"},
    }
    req = urllib.request.Request(
        webhook_url,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json; charset=utf-8", "User-Agent": UA},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            print(f"Webhook 告警已发送：HTTP {resp.status}", flush=True)
    except Exception as ex:
        print(f"WARN: Webhook 告警发送失败（不影响主流程）：{type(ex).__name__}: {ex}", flush=True)


def build_markdown_report(results: list[tuple[str, bool, str]], now_str: str) -> str:
    failed = [r for r in results if not r[1]]
    status_emoji = "✅ 全部正常" if not failed else f"❌ 发现 {len(failed)} 项异常"
    lines = [
        f"## 观潮线上链路健康巡检报告（{status_emoji}）",
        "",
        f"- **巡检时间（北京时间）**：`{now_str}`",
        f"- **巡检仓库**：`{REPO}`（分支 `{BRANCH}`）",
        "",
        "| 检查项 | 状态 | 详情 |",
        "|---|---|---|",
    ]
    for name, ok, detail in results:
        badge = "✅ PASS" if ok else "❌ FAIL"
        safe_detail = detail.replace("|", "\\|")
        lines.append(f"| {name} | {badge} | {safe_detail} |")
    if failed:
        lines += [
            "",
            "### 排查建议",
            "- 若 `daily-data-refresh` 或 `weekly-db-refresh` 失败：打开对应 GitHub Actions 日志检查上游财经接口是否限流或改版。",
            "- 若 `appstore.json` RAW 与 CDN 版本不一致：可刷新 `https://purge.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/appstore.json`。",
            "- 若 EdgeOne IPA 镜像异常：核对 Release 附件完整性及 EdgeOne 代理可用性。",
        ]
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="观潮线上 App 链路与云端数据健康巡检")
    parser.add_argument("--report", default="", help="输出 Markdown 巡检报告路径")
    parser.add_argument("--json-out", default="", help="输出 JSON 巡检结果路径")
    args = parser.parse_args()

    now_str = bj_now().strftime("%Y-%m-%d %H:%M:%S")
    results: list[tuple[str, bool, str]] = []
    results.append(check_workflows())
    results.append(check_baseline())
    results.append(check_central_banks())
    results.append(check_db_manifest())
    appstore_res, dl_url = check_appstore()
    results.append(appstore_res)
    results.append(check_edgeone_ipa(dl_url))

    failed = [r for r in results if not r[1]]
    print(f"=== 观潮线上健康巡检 ({now_str} BJT) ===")
    for name, ok, detail in results:
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}: {detail}")
    print(f"结果：{len(results) - len(failed)}/{len(results)} 项通过。")

    md = build_markdown_report(results, now_str)
    if args.report:
        pathlib.Path(args.report).write_text(md, encoding="utf-8")
    if args.json_out:
        payload = {
            "checkedAtBJT": now_str,
            "repo": REPO,
            "ok": len(failed) == 0,
            "checks": [{"name": n, "ok": o, "detail": d} for n, o, d in results],
        }
        pathlib.Path(args.json_out).write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")

    webhook = (os.environ.get("ALERT_WEBHOOK_URL") or "").strip()
    if failed and webhook:
        summary_lines = [f"- {n}: {d}" for n, o, d in failed]
        send_webhook_alert(webhook, f"[观潮健康告警] {now_str} 发现 {len(failed)} 项异常", "\n".join(summary_lines))

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
