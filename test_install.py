"""Run the installer with temporary homes and no real desktop commands."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import tomllib

installer = Path(__file__).resolve().with_name("install.sh")


def exercise(home, omarchy):
    config = home / ".config"
    codex = home / (".codex" if omarchy else "custom codex")
    hypr = config / "hypr"
    unit = config / "systemd/user/astra-island.service"
    main = hypr / "hyprland.lua"
    layer = hypr / "looknfeel.lua" if omarchy else main
    agents = codex / "AGENTS.md"
    settings = codex / "config.toml"
    claude = home / (".claude" if omarchy else "custom claude")
    claude_settings = claude / "settings.json"
    env = dict(HOME=str(home), PATH=f"{home}:/usr/bin", WAYLAND_DISPLAY="test",
               HYPRLAND_INSTANCE_SIGNATURE="test")
    if not omarchy:
        env["CODEX_HOME"] = str(codex)
        env["CLAUDE_CONFIG_DIR"] = str(claude)
    for name in ("systemctl", "hyprctl"):
        command = home / name
        command.write_text("#!/bin/sh\nexit 0\n")
        command.chmod(0o700)

    def run(*args, success=True):
        result = subprocess.run([installer, *args], env=env, cwd=home, capture_output=True, text=True)
        assert (result.returncode == 0) == success, result.stderr

    hypr.mkdir(parents=True)
    if omarchy:
        main.write_text('require("hypr.looknfeel")\n')
    layer.write_text("-- My desktop\n")
    if not omarchy:
        hyprctl = home / "hyprctl"
        stub = hyprctl.read_text()
        hyprctl.write_text('#!/bin/sh\nif grep -q hl.layer_rule "$HOME/.config/hypr/hyprland.lua"; then echo error; fi\n')
        run(success=False)
        assert layer.read_text() == "-- My desktop\n" and not codex.exists() and not unit.exists()
        hyprctl.write_text(stub)
    codex.mkdir()
    settings.write_text("invalid TOML")
    run(success=False)
    assert layer.read_text() == "-- My desktop\n" and not unit.exists()
    settings.write_text(('notify = ["my-command"]\n' if omarchy else '') + '[features]\n')
    agents.write_text("My preferences")
    claude.mkdir()
    claude_settings.write_text("{broken")
    run(success=False)
    assert layer.read_text() == "-- My desktop\n" and not unit.exists()
    mine = {"model": "opus", "hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "mine"}]}]}}
    if not omarchy:
        mine["hooks"]["Stop"] = [{"hooks": [{"type": "command", "command": "ding"}]}]
    claude_settings.write_text(json.dumps(mine, indent=2) + "\n")
    instructions = claude / "CLAUDE.md"
    if omarchy:
        instructions.symlink_to(agents)
    else:
        instructions.write_text("My Claude preferences")
    original = {p: p.read_text() for p in (layer, agents, settings, main, claude_settings, instructions)}
    backups = set(home.rglob("*.before-astra"))
    run("--check")
    assert not unit.exists() and backups == set(home.rglob("*.before-astra"))
    assert all(p.read_text() == text for p, text in original.items())
    run()
    installed = {p: p.read_text() for p in (*original, unit)}
    assert installed[layer].count("-- Astra Island") == installed[agents].count("<!-- Astra Island -->") == 1
    assert layer.with_name(layer.name + ".before-astra").read_text() == original[layer]
    notify = tomllib.loads(installed[settings])["notify"]
    assert notify == (["my-command"] if omarchy else ["/usr/bin/python3", str(installer.with_name("codex-notify"))])
    hooks = json.loads(installed[claude_settings])["hooks"]
    assert hooks["SessionStart"] == mine["hooks"]["SessionStart"]
    assert hooks["Stop"][:-1] == mine["hooks"].get("Stop", [])
    assert str(installer.with_name("claude-notify")) in hooks["Stop"][-1]["hooks"][0]["command"]
    assert installed[instructions].count("<!-- Astra Island -->") == 1
    if not omarchy:
        assert f'Environment="CLAUDE_CONFIG_DIR={claude}"' in installed[unit]
        assert f'Environment="CODEX_HOME={codex}"' in installed[unit]
    run()
    assert all(p.read_text() == text for p, text in installed.items())
    run("--uninstall")
    assert all(p.read_text() == text for p, text in original.items()) and not unit.exists()


for layout in (True, False):
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory), layout)
print("Installer checks passed")
