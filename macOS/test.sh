#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
bash mark.sh .build
for test in Reader FeedTest PanelTest; do
    swiftc -enable-bare-slash-regex Sources/*.swift "Tests/$test.swift" -o ".build/$test"
    ".build/$test"
done
if [[ " $* " == *" --server "* ]]; then bash Tests/connection.sh; fi
if [[ " $* " == *" --screen "* ]]; then
    swiftc -enable-bare-slash-regex Sources/*.swift Tests/Smoke.swift -o .build/smoke
    .build/smoke "$@"
fi
