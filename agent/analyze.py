"""Vuln City: clone a public repo, map it, find vulnerabilities.

Heuristics cover every file. Claude (Opus 5.5) then reviews the riskiest files in full,
replaces the heuristic findings for those files, and traces source→sink taint flows.
"""
from __future__ import annotations

import re
import subprocess
import tempfile
from pathlib import Path
from typing import Literal, Optional

from pydantic import BaseModel

from classify import parse

CODE_EXT = {".py": "Python", ".js": "JavaScript", ".ts": "TypeScript", ".jsx": "JavaScript", ".tsx": "TypeScript",
            ".php": "PHP", ".rb": "Ruby", ".go": "Go", ".java": "Java", ".kt": "Kotlin", ".swift": "Swift",
            ".c": "C", ".h": "C", ".cpp": "C++", ".cs": "C#", ".rs": "Rust", ".sh": "Shell", ".sql": "SQL",
            ".html": "HTML", ".vue": "Vue", ".yml": "YAML", ".yaml": "YAML"}
SKIP_DIRS = {".git", "node_modules", "vendor", "dist", "build", ".venv", "venv", "__pycache__", "third_party", "external"}
CLAUDE_FILES = 24
CLAUDE_LINES = 600

# (regex, severity, title, cwe, detail, fix)
RULES = [
    (r"\$_(GET|POST|REQUEST|COOKIE)\[[^\]]+\][^;]*\b(mysqli?_query|->query|mysql_query)|(mysqli?_query|->query)\([^;]*\$_(GET|POST|REQUEST)",
     "critical", "SQL injection", "CWE-89", "User input reaches a SQL query without parameterisation.", "Use prepared statements with bound parameters."),
    (r"\b(query|execute)\(\s*f?[\"'][^\"']*(SELECT|INSERT|UPDATE|DELETE)[^\"']*[\"']\s*(%|\+|\.format)|execute\(\s*f[\"']",
     "high", "SQL built from strings", "CWE-89", "A query is assembled with string formatting; any user value in it becomes SQL.", "Pass values as query parameters, never via string formatting."),
    (r"\b(shell_exec|system|passthru|exec|popen|proc_open)\s*\([^)]*\$_(GET|POST|REQUEST)|shell\s*=\s*True|os\.system\(|child_process\.exec\(",
     "critical", "Command injection", "CWE-78", "A shell command is built from data that can be influenced by a user.", "Call the program directly with an argument list; never through a shell."),
    (r"\beval\s*\(|new Function\(", "high", "Dynamic code evaluation", "CWE-95", "eval runs arbitrary code if any part of its input is attacker-controlled.", "Replace eval with a parser or a lookup table."),
    (r"pickle\.loads?\(|yaml\.load\((?![^)]*SafeLoader)|unserialize\(\s*\$_", "high", "Unsafe deserialisation", "CWE-502", "Deserialising untrusted data can execute code.", "Use JSON or yaml.safe_load; never unpickle untrusted bytes."),
    (r"\.innerHTML\s*=|dangerouslySetInnerHTML|echo\s+\$_(GET|POST|REQUEST)|document\.write\(", "high", "Cross-site scripting", "CWE-79", "Untrusted text is written into the page as HTML.", "Escape output or use textContent / templating with auto-escaping."),
    (r"(include|require)(_once)?\s*\(?\s*\$_(GET|POST|REQUEST)", "critical", "File inclusion", "CWE-98", "A file path from the request is included and executed.", "Map allowed page names to fixed paths."),
    (r"(password|secret|api_key|apikey|token)\s*[:=]\s*[\"'][^\"']{6,}[\"']", "medium", "Hard-coded secret", "CWE-798", "A credential is committed to source control.", "Move it to an environment variable or secret store and rotate it."),
    (r"\bmd5\s*\(|\bsha1\s*\(|hashlib\.(md5|sha1)\(", "medium", "Weak hash", "CWE-327", "MD5/SHA-1 are broken for passwords and signatures.", "Use bcrypt/argon2 for passwords, SHA-256+ elsewhere."),
    (r"verify\s*=\s*False|rejectUnauthorized\s*:\s*false|CURLOPT_SSL_VERIFYPEER,\s*(0|false)", "high", "TLS verification disabled", "CWE-295", "Certificate checks are off, so anyone on the network can intercept traffic.", "Remove the override; fix the certificate instead."),
    (r"move_uploaded_file\(|\.save\(\s*os\.path\.join\([^)]*filename", "medium", "Unrestricted upload", "CWE-434", "Uploaded files are stored without type or name validation.", "Whitelist extensions, rename files, store outside the web root."),
    (r"\brand\(\)|Math\.random\(\)|random\.random\(\)", "low", "Predictable randomness", "CWE-338", "Non-cryptographic randomness; fine for games, unsafe for tokens.", "Use secrets / random_bytes / crypto.getRandomValues for anything secret."),
]
SOURCES = re.compile(r"\$_(GET|POST|REQUEST|COOKIE|FILES)|request\.(args|form|json|values|files)|req\.(body|query|params)|params\[")
SINKS = re.compile(r"query\(|execute\(|exec\(|system\(|shell_exec|eval\(|innerHTML|include|require|popen|unserialize|pickle")


class FindingOut(BaseModel):
    file: str
    line: Optional[int]
    severity: Literal["critical", "high", "medium", "low"]
    title: str
    detail: str
    fix: str
    cwe: Optional[str]


class FlowOut(BaseModel):
    source_file: str
    sink_file: str
    label: str


class Review(BaseModel):
    summary: str
    findings: list[FindingOut]
    flows: list[FlowOut]


def clone(repo: str) -> Path:
    d = Path(tempfile.mkdtemp(prefix="nullspace-"))
    subprocess.run(["git", "clone", "--depth", "1", "--quiet", f"https://github.com/{repo}.git", str(d)],
                   check=True, timeout=180, capture_output=True)
    return d


def walk(root: Path) -> list[tuple[str, Path, int, str]]:
    out = []
    for p in root.rglob("*"):
        if not p.is_file() or any(part in SKIP_DIRS for part in p.relative_to(root).parts):
            continue
        lang = CODE_EXT.get(p.suffix.lower())
        if not lang or p.stat().st_size > 600_000 or ".min." in p.name:
            continue
        try:
            n = p.read_text(errors="ignore").count("\n") + 1
        except OSError:
            continue
        out.append((str(p.relative_to(root)), p, n, lang))
    return out


# File-level taint rules: input enters somewhere in the file and reaches a sink somewhere else in it.
COMPOUND = [
    (r"(mysqli?_query|->query|mysql_query|\.execute|sqlite_query)\s*\(", r"(SELECT|INSERT|UPDATE|DELETE)[^;\n]*(['\"]\s*\.\s*\$|\{?\$\w+\}?'|\+\s*\w+|%s|\$\{)",
     "critical", "SQL injection", "CWE-89", "Request data flows into a SQL string that is executed without parameters; an attacker can read or modify the whole database.", "Use prepared statements with bound parameters."),
    (r"\b(shell_exec|passthru|proc_open|popen|system|exec)\s*\(", None,
     "critical", "Command injection", "CWE-78", "Request data reaches a shell command; appending `; id` runs arbitrary commands on the server.", "Avoid the shell; validate against an allow-list and pass arguments as an array."),
    (r"\b(include|require)(_once)?\s*\(?\s*\$", None,
     "critical", "File inclusion", "CWE-98", "A path built from request data is included and executed, enabling local or remote file inclusion.", "Map allowed page names to fixed file paths."),
    (r"(echo|print)\s*[^;]*\$(?!_SERVER)\w+|\{\$\w+\}|<pre>\s*\{?\$", None,
     "high", "Cross-site scripting", "CWE-79", "Request data is echoed into HTML without escaping, so a crafted link runs script in the victim's session.", "Escape with htmlspecialchars / a templating engine before output."),
]


def heuristics(rel: str, text: str) -> list[dict]:
    found = []
    lines = text.splitlines()
    if SOURCES.search(text):
        for sink, shape, sev, title, cwe, detail, fix in COMPOUND:
            rs = re.compile(sink, re.I)
            hit = next((n for n, l in enumerate(lines, 1) if rs.search(l)), None)
            if hit and (shape is None or re.search(shape, text, re.I)):
                found.append({"id": f"{rel}:{hit}:{cwe}:c", "file": rel, "line": hit, "severity": sev, "title": title,
                              "detail": detail, "fix": fix, "cwe": cwe})
    for rx, sev, title, cwe, detail, fix in RULES:
        r = re.compile(rx, re.I)
        for n, line in enumerate(lines, 1):
            if r.search(line) and not any(f["cwe"] == cwe for f in found):
                found.append({"id": f"{rel}:{n}:{cwe}", "file": rel, "line": n, "severity": sev, "title": title,
                              "detail": detail, "fix": fix, "cwe": cwe})
                break  # one per rule per file keeps the city readable
    return found


def guess_flows(texts: dict[str, str]) -> list[dict]:
    srcs = [f for f, t in texts.items() if SOURCES.search(t)]
    sinks = [f for f, t in texts.items() if SINKS.search(t)]
    flows = []
    for s in srcs:
        stem = Path(s).stem
        for k in sinks:
            if k != s and (Path(k).stem in texts[s] or (len(stem) > 3 and stem in texts[k])):
                flows.append({"from": s, "to": k, "label": "request data → sink"})
    return flows[:14]


def analyze_repo(repo: str) -> dict:
    root = clone(repo)
    files = walk(root)
    texts = {rel: p.read_text(errors="ignore") for rel, p, _, _ in files}
    findings = [f for rel in texts for f in heuristics(rel, texts[rel])]
    flows = guess_flows(texts)
    summary = None
    engine = "heuristics"

    try:
        import anthropic
        client = anthropic.Anthropic()
        weight = {"critical": 8, "high": 4, "medium": 2, "low": 1}
        score = {rel: 0 for rel in texts}
        for f in findings:
            score[f["file"]] += weight[f["severity"]]
        for rel, t in texts.items():
            if SOURCES.search(t):
                score[rel] += 3
        picked = [r for r, s in sorted(score.items(), key=lambda kv: -kv[1]) if s > 0][:CLAUDE_FILES]
        if picked:
            review = claude_review(client, repo, picked, texts, [r for r, *_ in files])
            if review:
                reviewed = set(picked)
                findings = [f for f in findings if f["file"] not in reviewed]
                for n, f in enumerate(review.findings):
                    if f.file in texts:
                        findings.append({"id": f"c{n}", **f.model_dump()})
                cf = [{"from": x.source_file, "to": x.sink_file, "label": x.label}
                      for x in review.flows if x.source_file in texts and x.sink_file in texts]
                flows = cf or flows
                summary = review.summary
                engine = f"claude-opus-5-5 · reviewed {len(picked)} files"
    except Exception as e:  # noqa: BLE001
        print("claude review unavailable, heuristics only:", e)

    if not summary:
        crit = sum(f["severity"] == "critical" for f in findings)
        summary = f"{len(findings)} pattern matches across {len(files)} files, {crit} critical. Heuristic scan: verify before trusting."

    subprocess.run(["rm", "-rf", str(root)])
    return {"repo": repo, "engine": engine, "summary": summary,
            "files": [{"path": r, "lines": n, "lang": lang} for r, _, n, lang in files],
            "findings": findings, "flows": flows}


def claude_review(client, repo: str, picked: list[str], texts: dict[str, str], all_files: list[str]) -> Review | None:
    blocks = []
    for rel in picked:
        lines = texts[rel].splitlines()
        body = "\n".join(f"{i:4d} {l}" for i, l in enumerate(lines[:CLAUDE_LINES], 1))
        more = f"\n… ({len(lines) - CLAUDE_LINES} more lines not shown)" if len(lines) > CLAUDE_LINES else ""
        blocks.append(f"=== {rel} ===\n{body}{more}")
    prompt = (
        f"You are reviewing the public repository {repo} for security vulnerabilities. It will be drawn as a 3-D city "
        "where each file is a building and vulnerable files light up, so precision matters more than volume.\n\n"
        "Report real, exploitable issues only, each with the exact file path as given, the line number, severity, a short "
        "title, a two-sentence explanation of how it is exploited, a one-sentence fix, and the CWE id. "
        "Then list taint flows: where untrusted input enters in one file (source_file) and reaches a dangerous call in a "
        "different file (sink_file), using exact paths from the file list. Finally write a two-sentence summary of the "
        "repository's security posture.\n\n"
        f"All files in the repo:\n{chr(10).join(all_files[:800])}\n\nFiles to review (with line numbers):\n\n"
        + "\n\n".join(blocks))
    resp = parse(client, prompt, Review, effort="medium", max_tokens=16000)
    if resp.stop_reason == "refusal":
        return None
    return resp.parsed_output
