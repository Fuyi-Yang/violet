#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/starters Resources/Themes
swiftc -O Scripts/Starter.swift -o .build/starters/render
.build/starters/render "$@"
