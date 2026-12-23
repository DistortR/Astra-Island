#!/usr/bin/python3
"""Install or remove only Astra's own unit and marked config blocks."""
import json
import os
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

home = Path.home()
root = Path(__file__).resolve().parent
config = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")
codex = Path(os.environ.get("CODEX_HOME") or home / ".codex").resolve()
unit = config / "systemd/user/astra-island.service"
main = config / "hypr/hyprland.lua"
look = main.with_name("looknfeel.lua")
layer = look if main.is_file() and 'require("hypr.looknfeel")' in main.read_text() else main
if look.is_file() and "-- Astra Island" in look.read_text():
    layer = look
if any(ch in str(root) + str(codex) for ch in '\r\n"\\'):
    sys.exit("Choose a directory without double quotes, backslashes or newlines.")
environment = "" if codex == home / ".codex" else f'Environment="CODEX_HOME={str(codex).replace("%","%%")}"\n'
exec_root = str(root).replace("%", "%%").replace("$", "$$")
service = f"""[Unit]
Description=Astra Island for Codex
PartOf=graphical-session.target

[Service]
{environment}ExecStart=/usr/bin/qs -n -p "{exec_root}"
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical-session.target
"""
blocks = {
    layer: """
-- Astra Island
hl.layer_rule({
  match = { namespace = "^astra-island$" },
  no_anim = true, animation = "none",
  blur = true,
  ignore_alpha = 0.2,
})
-- End Astra Island
""",
    codex / "AGENTS.md": """
<!-- Astra Island -->
For multi-step tasks, prefix visible progress updates with “2/5 · Testing — …” using the actual completed step count, total planned steps and current activity. Start at 0/N when the plan is known, update at milestones, and use N/N only after verification. Omit the fraction if the total is unknown. Keep updates safe for a desktop overlay.
<!-- End Astra Island -->
"""
}


def run(*args):
    subprocess.run(args, check=True)


if sys.argv[1:] not in ([], ["remove"], ["check"]):
    sys.exit("Usage: ./setup.py [check|remove]")
remove = sys.argv[1:] == ["remove"]
if unit.exists() and unit.read_text() != service:
    sys.exit(f"Unrecognized unit, leaving {unit} untouched")
system = ["systemctl", "--user"]
notify_config = codex / "config.toml"
notify_block = '# Astra Island\nnotify = ' + json.dumps(["/usr/bin/python3", str(root / "codex-notify")], ensure_ascii=False) + '\n# End Astra Island\n'
old_config = notify_config.read_text() if notify_config.exists() else ""
hook = home / ".local/bin/codex-notify"
backup = hook.with_name("codex-notify.before-astra")
target = root / "codex-notify"
if not remove:
    for name in ("shell.qml", "Island.qml", "Composer.qml", "Spark.qml", "watch.py", "plan_menu.py", "control.py", "codex-notify"):
        if not (root / name).is_file():
            sys.exit(f"Missing {name}. Install from the complete Astra Island folder.")
    if not main.is_file():
        sys.exit(f"Expected a Hyprland Lua config at {main}. No changes made.")
    if subprocess.check_output(["hyprctl", "configerrors"]).strip():
        sys.exit("Fix existing Hyprland errors first. Run hyprctl configerrors.")
    try:
        settings = tomllib.loads(old_config)
    except tomllib.TOMLDecodeError as error:
        sys.exit(f"Cannot read {notify_config}: {error}")
    print(f"Layer rule: {layer}\nProgress instructions: {codex / 'AGENTS.md'}\nUser service: {unit}")
    if "notify" not in settings:
        blocks[notify_config] = notify_block
        print(f"Adding the Astra notification hook to {notify_config}")
    else:
        print("Keeping the current Codex notify setting.")
    if sys.argv[1:] == ["check"]:
        print("Preflight passed. No changes made.")
        sys.exit(0)
elif notify_block in old_config:
    blocks[notify_config] = notify_block
if remove and unit.exists():
    run(*system, "disable", "--now", unit.name)
    unit.unlink()
for path, block in blocks.items():
    old = path.read_text() if path.exists() else ""
    # Upgrade the original Astra layer rule without appending a second rule.
    legacy = block.replace('  no_anim = true, animation = "none",\n', "")
    new = old.replace(legacy, block)
    if remove:
        new = new.replace(block, "")
    elif block not in new:
        new = block + new if path == notify_config else new + block
    if old != new:
        path.parent.mkdir(parents=True, exist_ok=True)
        file_backup = path.with_name(path.name + ".before-astra")
        if not remove and path.exists() and not file_backup.exists():
            shutil.copy2(path, file_backup)
        path.write_text(new)
        if path == layer and not remove:
            try:
                run("hyprctl", "reload")
                if subprocess.check_output(["hyprctl", "configerrors"]).strip():
                    sys.exit("Hyprland rejected the rule. Restoring the previous file.")
            except BaseException:
                path.write_text(old)
                run("hyprctl", "reload")
                raise
# Only replace the known custom hook. Leave independently edited versions alone.
if remove and hook.is_symlink() and hook.readlink() == target and backup.is_file():
    restore = hook.with_suffix(".restore-astra")
    restore.touch(exist_ok=False)
    shutil.copy2(backup, restore)
    restore.replace(hook)
elif not remove and not hook.is_symlink() and backup.is_file() and hook.is_file() and hook.read_bytes() == backup.read_bytes():
    link = hook.with_suffix(".link-astra")
    link.symlink_to(target)
    link.replace(hook)
if remove and shutil.which("hyprctl") and os.getenv("HYPRLAND_INSTANCE_SIGNATURE"):
    run("hyprctl", "reload")
if not remove:
    unit.parent.mkdir(parents=True, exist_ok=True)
    unit.write_text(service)
run(*system, "daemon-reload")
if not remove:
    run(*system, "enable", unit.name)
    run(*system, "restart", unit.name)
    print("Astra Island started. Preview with: qs ipc -p . call astra demo")
else:
    print("Astra Island removed. Project files and backups were kept.")
