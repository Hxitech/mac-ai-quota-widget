"""Read plan quota through vendor clients. Only normalized quota leaves this process."""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import errno
import json
import math
import os
from pathlib import Path
import re
import selectors
import signal
import subprocess
import tempfile
import time


OUTPUT_LIMIT = 1024 * 1024
SYSTEM_PATH = "/usr/bin:/bin:/usr/sbin:/sbin"
AUTH_REQUIRED = re.compile(
    r"authentication required|not (?:authenticated|logged in|signed in)|"
    r"please (?:log|sign) in|(?:log|sign) in (?:is |is still )?required|"
    r"requires? (?:a |your )?(?:chatgpt (?:account|login|auth)|login|authentication)|"
    r"login required|no (?:stored |valid )?(?:oauth )?credentials|"
    r"missing (?:access |refresh )?token|http(?: status)?[ :]+401\b|\bunauthorized\b",
    re.IGNORECASE,
)


class CollectionError(Exception):
    def __init__(self, status, detail):
        super().__init__(detail)
        self.status = status
        self.detail = detail


def utc_date(value):
    if type(value) in (int, float) and value > 0:
        try:
            return datetime.fromtimestamp(value, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        except (OSError, OverflowError, ValueError):
            return None
    if isinstance(value, str) and re.fullmatch(
        r"20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,9})?(?:Z|[+-]\d\d:\d\d)", value
    ):
        timestamp = re.sub(r"\.\d+", "", value).replace("Z", "+00:00")
        try:
            return utc_date(datetime.fromisoformat(timestamp).timestamp())
        except (OverflowError, ValueError):
            return None
    return None


def percentage(value, upper=100):
    if type(value) in (int, float) and 0 <= value <= upper and math.isfinite(value):
        return value
    return None


def quota(label, remaining, reset_time=None, reset_text=None):
    window = {"label": label, "remaining": round(remaining, 2)}
    if reset := utc_date(reset_time):
        window["resetAt"] = reset
    if reset_text:
        window["resetText"] = reset_text
    return window


def object_or_empty(value):
    return value if isinstance(value, dict) else {}


def array_or_empty(value):
    return value if isinstance(value, list) else []


def parse_json(data):
    try:
        return object_or_empty(json.loads(data))
    except (ValueError, UnicodeError, RecursionError):
        return {}


def client_environment(home):
    return {
        "HOME": str(home),
        "PATH": f"/opt/homebrew/bin:/usr/local/bin:{SYSTEM_PATH}",
        "LANG": "en_US.UTF-8",
        "TERM": "xterm-256color",
    }


def vendor_executable(paths, team, name):
    requirement = f"=anchor apple generic and certificate leaf[subject.OU] = \"{team}\""
    for path in paths:
        if not path.is_file() or not os.access(path, os.X_OK):
            continue
        try:
            checked = subprocess.run(
                ["/usr/bin/codesign", "--verify", "--strict", "-R", requirement, str(path)],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                timeout=2, check=False,
            )
        except subprocess.TimeoutExpired:
            continue
        if checked.returncode == 0:
            return str(path)
    raise CollectionError("unavailable", f"未找到已签名的官方 {name} 客户端。")


@contextmanager
def child(args, folder, environment, stdin, stdout, stderr):
    with subprocess.Popen(
        args, cwd=folder, env=environment, stdin=stdin, stdout=stdout, stderr=stderr,
        start_new_session=True,
    ) as process:
        try:
            yield process
        finally:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass


def receive(readers, deadline):
    """Bound private CLI output, including stderr. None means the poll was idle."""
    total = 0
    with selectors.DefaultSelector() as ready:
        for stream in readers:
            ready.register(stream, selectors.EVENT_READ)
        while ready.get_map():
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError
            events = ready.select(min(remaining, 0.25))
            if not events:
                yield None, b""
            for key, _ in events:
                try:
                    chunk = os.read(key.fd, 65536)
                except OSError as error:
                    if error.errno != errno.EIO or not os.isatty(key.fd):
                        raise
                    chunk = b""
                if not chunk:
                    ready.unregister(key.fileobj)
                    continue
                total += len(chunk)
                if total > OUTPUT_LIMIT:
                    raise CollectionError("error", "官方客户端返回的数据超出大小限制。")
                yield key.fileobj, chunk


def run_client(args, folder, environment, timeout):
    with child(args, folder, environment, subprocess.DEVNULL, subprocess.PIPE, subprocess.PIPE) as process:
        out, err = bytearray(), bytearray()
        for stream, chunk in receive([process.stdout, process.stderr], time.monotonic() + timeout):
            if stream is not None:
                (out if stream is process.stdout else err).extend(chunk)
        return process.wait(timeout=1), bytes(out), bytes(err)


def fail_client(text, name, fallback):
    if AUTH_REQUIRED.search(text):
        raise CollectionError("loginRequired", f"请在官方 {name} 客户端中登录后刷新。")
    raise CollectionError("error", fallback)


def codex_windows(report):
    limits = object_or_empty(report.get("rateLimits"))
    named = object_or_empty(report.get("rateLimitsByLimitId"))
    if limits.get("limitId") not in (None, "codex") or not limits:
        limits = object_or_empty(named.get("codex"))
    windows = []
    for field, default_label in (("primary", "短周期"), ("secondary", "每周")):
        window = object_or_empty(limits.get(field))
        used = percentage(window.get("usedPercent"))
        if used is None:
            continue
        minutes = window.get("windowDurationMins")
        label = {300: "5 小时", 1440: "每日", 10080: "每周", 43200: "每月"}.get(
            minutes if type(minutes) is int else None, default_label
        )
        if type(minutes) is int and 0 < minutes < 100000 and label == default_label and minutes != 10080:
            label = f"{minutes // 60} 小时" if minutes % 60 == 0 else f"{minutes} 分钟"
        windows.append(quota(label, 100 - used, window.get("resetsAt")))
    return windows


def send_rpc(process, method, request_id=None, params=None):
    message = {"method": method}
    if request_id is not None:
        message["id"] = request_id
    if params is not None:
        message["params"] = params
    process.stdin.write(json.dumps(message).encode("utf-8") + b"\n")
    process.stdin.flush()


def read_codex(process):
    send_rpc(process, "initialize", 1, {"clientInfo": {"name": "local_quota_panel", "version": "1.0"}})
    pending, diagnostics = bytearray(), bytearray()
    initialized = False
    for stream, chunk in receive([process.stdout, process.stderr], time.monotonic() + 13):
        if stream is process.stderr:
            diagnostics.extend(chunk)
        elif stream is process.stdout:
            pending.extend(chunk)
            while b"\n" in pending:
                line, _, pending = pending.partition(b"\n")
                reply = parse_json(line)
                if reply.get("id") not in (1, 2):
                    continue
                if isinstance(reply.get("error"), dict):
                    detail = reply["error"].get("message")
                    fail_client(str(detail), "ChatGPT 或 Codex", "Codex 未能读取额度。")
                if not initialized and reply.get("id") == 1 and isinstance(reply.get("result"), dict):
                    send_rpc(process, "initialized")
                    send_rpc(process, "account/rateLimits/read", 2)
                    initialized = True
                if initialized and reply.get("id") == 2:
                    return object_or_empty(reply.get("result"))
    fail_client(diagnostics.decode("utf-8", errors="replace"), "ChatGPT 或 Codex", "Codex 客户端未返回额度。")


def collect_codex(home, folder, environment):
    paths = []
    for application_dir in (Path("/Applications"), home / "Applications"):
        for bundle_name in ("ChatGPT.app", "Codex.app"):
            resources = application_dir / bundle_name / "Contents/Resources"
            paths.extend((resources / "codex-cli/CodexCLI.app/Contents/MacOS/codex", resources / "codex"))
    client = vendor_executable(paths + [
        home / ".local/bin/codex", Path("/opt/homebrew/bin/codex"), Path("/usr/local/bin/codex"),
    ], "2DC432GLL2", "Codex")
    args = [client, "app-server", "-c", 'model_provider="openai"', "-c", 'chatgpt_base_url="https://chatgpt.com/backend-api/"']
    with child(args, folder, environment, subprocess.PIPE, subprocess.PIPE, subprocess.PIPE) as process:
        report = read_codex(process)
    return codex_windows(report)


ANTIGRAVITY_LABELS = {
    "gemini-5h": "Gemini · 5 小时", "gemini-weekly": "Gemini · 每周",
    "3p-5h": "Claude 与 GPT · 5 小时", "3p-weekly": "Claude 与 GPT · 每周",
}


def antigravity_windows(report, standalone=False):
    command = object_or_empty(report.get("command"))
    if command:
        if report.get("status") != "SUCCESS" or command.get("name") != "usage" or report.get("num_turns") != 0:
            return []
        data = object_or_empty(command.get("data"))
    elif standalone and report.get("status") in (None, "SUCCESS"):
        data = object_or_empty(report.get("data")) or report
    else:
        return []
    windows = {}
    for group in array_or_empty(data.get("groups")):
        for raw in array_or_empty(object_or_empty(group).get("buckets")):
            bucket = object_or_empty(raw)
            key = bucket.get("id") or bucket.get("bucketId")
            if not isinstance(key, str) or key not in ANTIGRAVITY_LABELS or bucket.get("enabled") is False:
                continue
            remaining = percentage(bucket.get("remaining_fraction"), 1)
            if remaining is not None:
                windows[key] = quota(ANTIGRAVITY_LABELS[key], remaining * 100, bucket.get("reset_time"))
    return [windows[key] for key in ANTIGRAVITY_LABELS if key in windows]


def collect_antigravity(home, folder, environment):
    paths = []
    for application_dir in (Path("/Applications"), home / "Applications"):
        paths.extend(application_dir / name for name in (
            "Antigravity.app/Contents/Resources/bin/agy", "Gemini.app/Contents/Helpers/agy",
        ))
    client = vendor_executable([
        home / ".local/bin/agy", Path("/opt/homebrew/bin/agy"), Path("/usr/local/bin/agy"), *paths,
    ], "EQHXZ8M8AV", "Antigravity CLI")
    code, out, _ = run_client([client, "--version"], folder, environment, 3)
    match = re.fullmatch(rb"(?:Antigravity CLI )?v?(\d+)\.(\d+)\.(\d+)(?:[-+][a-zA-Z0-9.]+)?", out.strip())
    if code or not match:
        raise CollectionError("unavailable", "无法确认 Antigravity CLI 支持只读额度命令。")
    version = tuple(map(int, match.groups()))
    if version < (1, 1, 11):
        raise CollectionError("unavailable", "当前 Antigravity CLI 版本没有非交互额度查询。")
    standalone = version >= (1, 5, 22)
    arguments = ["usage", "--json"] if standalone else ["-p", "/usage", "--output-format", "json"]
    code, out, err = run_client([client, *arguments], folder, environment, 15)
    if code:
        fail_client((out + err).decode("utf-8", errors="replace"), "Antigravity CLI", "Antigravity CLI 未能读取额度。")
    report = parse_json(out)
    if not report:
        raise CollectionError("error", "Antigravity CLI 返回了无法识别的数据。")
    if report.get("status") not in (None, "SUCCESS"):
        fail_client(out.decode("utf-8", errors="replace"), "Antigravity CLI", "Antigravity CLI 未能读取额度。")
    return antigravity_windows(report, standalone)


COLLECTORS = {"codex": collect_codex, "antigravity": collect_antigravity}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--provider", required=True, choices=COLLECTORS)
    provider = parser.parse_args().provider
    home = Path.home()
    windows, detail = [], None
    try:
        with tempfile.TemporaryDirectory(prefix="local-quota-") as folder:
            windows = COLLECTORS[provider](home, folder, client_environment(home))
        status = "ok" if windows else "unavailable"
        if not windows:
            detail = "官方客户端当前没有报告可显示的额度。"
    except CollectionError as error:
        status, detail = error.status, error.detail
    except (TimeoutError, subprocess.TimeoutExpired):
        status, detail = "error", "等待官方客户端返回额度超时。"
    except (OSError, ValueError):
        status, detail = "error", "无法从官方客户端读取额度。"
    print(json.dumps({
        "provider": provider, "observedAt": utc_date(time.time()), "status": status, "windows": windows,
        **({"detail": detail} if detail else {}),
    }, ensure_ascii=True, allow_nan=False))


if __name__ == "__main__":
    main()
