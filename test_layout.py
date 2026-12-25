"""Check the compact completion card in a running Hyprland session."""

import json
from pathlib import Path
import subprocess
import time
from uuid import uuid4


root = Path(__file__).resolve().parent
event = {
    "id": f"layout-test-{uuid4()}",
    "project": "Layout test",
    "body": "This test reply should appear only on hover.",
}
response = subprocess.check_output(
    ["qs", "ipc", "-p", str(root), "call", "astra", "notify", json.dumps(event)],
    text=True,
    timeout=5,
)
assert response.strip() == "handled", f"Astra did not accept the test completion: {response!r}"

# Let the card finish animating before measuring the visible layer.
time.sleep(0.6)
monitors = json.loads(subprocess.check_output(["hyprctl", "-j", "layers"], timeout=5))
heights = [
    layer["h"]
    for monitor in monitors.values()
    for level in monitor["levels"].values()
    for layer in level
    if layer["namespace"] == "astra-island"
]
assert heights == [42], f"Expected one 42-pixel Astra layer with the pointer away, got {heights}"
print("Compact completion card check passed")
