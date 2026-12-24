#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -enable-bare-slash-regex Sources/{Socket,Feed,Menu,Session}.swift Tests/Transport.swift -o .build/transport
CODEX_HOME=$(mktemp -d /tmp/astra-test.XXXXXXXX)
export CODEX_HOME
socket="$CODEX_HOME/server.sock"
cat > "$CODEX_HOME/config.toml" <<CONFIG
model_provider = "fixture"
[model_providers.fixture]
name = "Local test"
base_url = "http://127.0.0.1:1/v1"
wire_api = "responses"
CONFIG
"${ASTRA_TEST_CODEX:-codex}" app-server --listen "unix://$socket" >"$CODEX_HOME/log" 2>&1 &
server=$!
trap 'kill -TERM "$server" 2>/dev/null || true; sleep 0.3; kill -KILL "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; rm -rf "$CODEX_HOME"' EXIT
for i in {1..100}; do test -S "$socket" && break; sleep 0.05; done
.build/transport "$socket" || { tail "$CODEX_HOME/log"; exit 1; }
