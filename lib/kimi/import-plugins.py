import json
import re
import select
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import quote
from urllib.request import ProxyHandler, Request, build_opener


def read_json(path):
    return json.loads(path.read_text())


def build_plugins(claude, staging):
    registry = claude / "plugins" / "installed_plugins.json"
    if not registry.is_file():
        return []
    settings = read_json(claude / "settings.json").get("enabledPlugins", {})
    roots = []
    for plugin, entries in read_json(registry)["plugins"].items():
        if settings.get(plugin) is not True:
            continue
        name, _, marketplace = plugin.partition("@")
        if not re.fullmatch(r"[\w-]+@[\w-]+", plugin, re.ASCII):
            continue
        if name == "worktrunk" and shutil.which("wt") is None:
            continue
        entry = next((item for item in entries if item["scope"] == "user"), None)
        if entry is None:
            continue
        source = Path(entry["installPath"])
        metadata_path = source / ".claude-plugin" / "plugin.json"
        if not metadata_path.is_file():
            continue
        metadata = read_json(metadata_path)
        plugin_id = f"{name}@{marketplace}"
        root = staging / plugin_id
        manifest = {"name": plugin_id, "description": metadata.get("description", name)}
        if metadata.get("version"):
            manifest["version"] = metadata["version"]

        skill_paths = metadata.get("skills") or [
            str(path.relative_to(source)) for path in sorted((source / "skills").glob("*/SKILL.md"))
        ]
        if isinstance(skill_paths, str):
            skill_paths = [skill_paths]
        for skill_path in skill_paths:
            skill = source / skill_path
            if skill.name == "SKILL.md":
                skill = skill.parent
            if skill.resolve().is_relative_to(source.resolve()) and (skill / "SKILL.md").is_file():
                shutil.copytree(skill, root / "skills" / skill.name, symlinks=True)
                manifest["skills"] = "./skills"

        if plugin == "commit-commands@claude-plugins-official":
            for command in sorted((source / "commands").glob("*.md")):
                content = command.read_text()
                content = re.sub(r"(?m)^allowed-tools:.*\n", "", content)
                content = re.sub(r"!`(git [^`\n]+)`", r"Run `\1` to gather this context.", content)
                target = root / "commands" / command.name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(content)
                manifest["commands"] = "./commands"

        if "skills" in manifest or "commands" in manifest:
            (root / "kimi.plugin.json").write_text(json.dumps(manifest, indent=2) + "\n")
            roots.append(root)
    return roots


def install_plugins(roots):
    # JSON mode uses a temporary token and does not register a persistent server.
    with subprocess.Popen(
        ["kimi", "web", "--json", "--port", "0"],
        stdout=subprocess.PIPE,
    ) as server:
        try:
            if not select.select([server.stdout], [], [], 15)[0]:
                raise RuntimeError("Kimi's local plugin API did not start within 15 seconds")
            line = server.stdout.readline()
            if not line:
                raise RuntimeError("Kimi's local plugin API exited before it was ready")
            ready = json.loads(line)
            opener = build_opener(ProxyHandler({}))

            def request(path, data=None):
                body = None if data is None else json.dumps(data).encode()
                req = Request(
                    ready["origin"] + "/api/v1/plugins" + path,
                    data=body,
                    headers={
                        "Authorization": f"Bearer {ready['token']}",
                        "Content-Type": "application/json",
                    },
                )
                with opener.open(req, timeout=15) as response:
                    return json.load(response)["data"]

            installed = {plugin["id"] for plugin in request("")["plugins"]}
            failures = []
            for root in roots:
                if root.name in installed:
                    print(f"Kimi plugin {root.name} is already installed")
                    continue
                try:
                    request("", {"source": str(root)})
                    plugin = request(f"/{quote(root.name, safe='')}")
                    errors = [
                        item for item in plugin.get("diagnostics", [])
                        if item.get("severity") == "error"
                    ]
                    if plugin["state"] != "ok" or plugin.get("hasErrors") or errors:
                        raise RuntimeError(f"Kimi reported plugin diagnostics: {errors}")
                    print(f"Installed Kimi plugin {plugin['id']}")
                except (OSError, RuntimeError) as error:
                    failures.append(root.name)
                    print(f"Could not install Kimi plugin {root.name}: {error}", file=sys.stderr)
            return not failures
        finally:
            if server.poll() is None:
                server.terminate()
                try:
                    server.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()


def main():
    with tempfile.TemporaryDirectory(prefix="kimi-plugins-") as staging:
        roots = build_plugins(Path.home() / ".claude", Path(staging).resolve())
        if not roots:
            print("No compatible enabled Claude Code plugins found for Kimi Code")
            return True
        return install_plugins(roots)


if __name__ == "__main__":
    try:
        sys.exit(0 if main() else 1)
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        print(f"Could not import Claude Code plugins into Kimi Code: {error}", file=sys.stderr)
        sys.exit(1)
