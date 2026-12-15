from __future__ import annotations

import os
import shutil
import tarfile
import time
import secrets
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path
from datetime import datetime, timezone

import uvicorn
from mcp.server.fastmcp import FastMCP

ROOT = Path(__file__).resolve().parent.parent
BACKUPS = ROOT / "backups"
BUILD = ROOT / "build" / "FusionIncremental.rbxlx"

mcp = FastMCP("Fusion Incremental Project Tools")

def safe_path(relative: str) -> Path:
    path = (ROOT / relative).resolve()
    if path != ROOT and ROOT not in path.parents:
        raise ValueError("Path escapes project directory.")
    if path == ROOT:
        raise ValueError("Project root itself is not a file.")
    if ".git" in path.parts or "backups" in path.parts:
        raise ValueError("Access to protected directories is blocked.")
    return path

def run_command(args: list[str], timeout: int = 120) -> dict:
    result = subprocess.run(
        args, cwd=ROOT, capture_output=True, text=True,
        timeout=timeout, shell=False
    )
    return {
        "returncode": result.returncode,
        "stdout": result.stdout[-12000:],
        "stderr": result.stderr[-12000:],
    }

@mcp.tool()
def project_inspect() -> dict:
    """Show project structure, key files, and tool availability."""
    files = []
    for p in ROOT.rglob("*"):
        if not p.is_file():
            continue
        rel = p.relative_to(ROOT)
        if any(x in {".git", "backups", "__pycache__"} for x in rel.parts):
            continue
        if len(files) < 500:
            files.append(str(rel))
    return {
        "project": ROOT.name,
        "root": str(ROOT),
        "files": sorted(files),
        "rojo": shutil.which("rojo"),
        "git": shutil.which("git"),
        "build_exists": BUILD.exists(),
    }

@mcp.tool()
def file_read(path: str, max_bytes: int = 50000) -> str:
    """Read a project text file. Binary and oversized files are rejected."""
    p = safe_path(path)
    if not p.is_file():
        raise FileNotFoundError(path)
    if p.stat().st_size > min(max_bytes, 200000):
        raise ValueError("File too large; use a smaller file or range.")
    return p.read_text(encoding="utf-8")

@mcp.tool()
def file_search(query: str, folder: str = "src") -> list[dict]:
    """Search text files under a project folder."""
    base = safe_path(folder)
    if not base.is_dir():
        raise NotADirectoryError(folder)
    results = []
    for p in base.rglob("*"):
        if not p.is_file() or p.stat().st_size > 500000:
            continue
        try:
            lines = p.read_text(encoding="utf-8").splitlines()
        except (UnicodeDecodeError, OSError):
            continue
        for number, line in enumerate(lines, 1):
            if query.casefold() in line.casefold():
                results.append({
                    "file": str(p.relative_to(ROOT)),
                    "line": number,
                    "text": line[:500],
                })
                if len(results) >= 100:
                    return results
    return results

@mcp.tool()
def file_write(path: str, content: str) -> dict:
    """Write a project text file. Existing files are backed up first."""
    p = safe_path(path)
    if len(content.encode("utf-8")) > 500000:
        raise ValueError("Write exceeds 500 KB limit.")
    p.parent.mkdir(parents=True, exist_ok=True)
    if p.exists():
        if not p.is_file():
            raise ValueError("Target is not a regular file.")
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        backup = BACKUPS / "file_edits" / stamp / Path(path)
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p, backup)
    temp = p.with_name(p.name + ".tmp")
    temp.write_text(content, encoding="utf-8")
    temp.replace(p)
    return {"written": str(p.relative_to(ROOT)), "bytes": p.stat().st_size}

@mcp.tool()
def file_delete(path: str) -> dict:
    """Move a project file into a timestamped backup instead of permanently deleting it."""
    p = safe_path(path)
    if not p.is_file():
        raise FileNotFoundError(path)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    destination = BACKUPS / "deleted_files" / stamp / Path(path)
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(p), str(destination))
    return {"moved_to_backup": str(destination.relative_to(ROOT))}

@mcp.tool()
def git_status() -> dict:
    """Show Git working-tree status without changing anything."""
    return run_command(["git", "status", "--short", "--branch"])

@mcp.tool()
def git_diff(path: str = "") -> dict:
    """Show unstaged and staged changes, optionally limited to one safe path."""
    args = ["git", "diff", "--no-ext-diff", "HEAD"]
    if path:
        p = safe_path(path)
        args += ["--", str(p.relative_to(ROOT))]
    return run_command(args)

@mcp.tool()
def rojo_build() -> dict:
    """Build the Roblox project using the existing Rojo project mapping."""
    if not shutil.which("rojo"):
        return {"error": "Rojo executable not found."}
    (ROOT / "build").mkdir(exist_ok=True)
    result = run_command([
        "rojo", "build", "default.project.json", "-o", str(BUILD)
    ], timeout=180)
    result["artifact"] = str(BUILD.relative_to(ROOT))
    result["artifact_exists"] = BUILD.exists()
    return result

@mcp.tool()
def validate_build() -> dict:
    """Validate the generated RBXLX XML and count script objects."""
    if not BUILD.is_file():
        return {"valid": False, "error": "Build artifact does not exist."}
    try:
        tree = ET.parse(BUILD)
        root = tree.getroot()
        scripts = []
        for item in root.iter("Item"):
            cls = item.attrib.get("class", "")
            if cls in {"Script", "LocalScript", "ModuleScript"}:
                props = item.find("Properties")
                source = ""
                if props is not None:
                    for child in props:
                        if child.attrib.get("name") == "Source":
                            source = child.text or ""
                            break
                scripts.append({"class": cls, "has_source": bool(source.strip())})
        return {
            "valid": bool(scripts) and all(s["has_source"] for s in scripts),
            "script_count": len(scripts),
            "nonempty_sources": sum(s["has_source"] for s in scripts),
            "artifact_bytes": BUILD.stat().st_size,
        }
    except Exception as exc:
        return {"valid": False, "error": str(exc)}

@mcp.tool()
def create_backup() -> dict:
    """Create a timestamped archive of project files, excluding Git and backup history."""
    BACKUPS.mkdir(exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    destination = BACKUPS / f"project-{stamp}.tar.gz"
    excluded = {".git", "backups", "__pycache__", ".venv"}
    with tarfile.open(destination, "w:gz") as archive:
        for p in ROOT.rglob("*"):
            rel = p.relative_to(ROOT)
            if any(part in excluded for part in rel.parts):
                continue
            if p.is_file():
                archive.add(p, arcname=str(rel), recursive=False)
    return {"backup": str(destination.relative_to(ROOT)),
            "bytes": destination.stat().st_size}

class BearerAuth:
    """Require a constant-time bearer-token match on every HTTP request."""
    def __init__(self, app, token):
        self.app = app
        self.expected = ("Bearer " + token).encode()

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        headers = dict(scope.get("headers", []))
        supplied = headers.get(b"authorization", b"")
        if not secrets.compare_digest(supplied, self.expected):
            body = b'{"error":"Unauthorized"}'
            await send({"type": "http.response.start",
                        "status": 401,
                        "headers": [(b"content-type", b"application/json"),
                                    (b"content-length", str(len(body)).encode())]})
            await send({"type": "http.response.body", "body": body})
            return
        await self.app(scope, receive, send)

def main():
    token = os.environ.get("MCP_ACCESS_TOKEN", "")
    if len(token) < 32:
        raise SystemExit("Set MCP_ACCESS_TOKEN to a random secret of at least 32 characters.")
    app = BearerAuth(mcp.streamable_http_app(), token)
    uvicorn.run(app, host="0.0.0.0", port=8000, log_level="info")

if __name__ == "__main__":
    main()
