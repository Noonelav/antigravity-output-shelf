#!/usr/bin/env bash
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${HOME}/.gemini/config/plugins/output-shelf"

echo "Installing Output Shelf plugin to ${TARGET_DIR} ..."
mkdir -p "${TARGET_DIR}"

# Copy plugin assets (skip .git directory)
for item in plugin.json mcp_config.json README.md LICENSE assets bin rules sidecars skills; do
  if [[ -e "${SRC_DIR}/${item}" ]]; then
    rm -rf "${TARGET_DIR:?}/${item}"
    cp -R "${SRC_DIR}/${item}" "${TARGET_DIR}/${item}"
  fi
done

chmod +x "${TARGET_DIR}/bin/run-server.sh" "${TARGET_DIR}/bin/output_shelf_mcp.py"

# Compile optional native macOS floating drag-and-drop tray if swiftc is available
if [[ "$(uname -s)" == "Darwin" ]]; then
  if command -v swiftc >/dev/null 2>&1; then
    echo "Compiling native macOS floating drag tray (OutputShelfTray)..."
    pkill -x OutputShelfTray 2>/dev/null || true
    swiftc -O -framework Cocoa \
      "${TARGET_DIR}/bin/OutputShelfTray.swift" \
      -o "${TARGET_DIR}/bin/OutputShelfTray"
    echo "Compiled ${TARGET_DIR}/bin/OutputShelfTray"
  else
    echo "Note: swiftc not found. Sidecar panel & Cmd+V file copy will still work; install Xcode Command Line Tools if you want the on-demand floating drag tray."
  fi
fi

echo ""
echo "Done! Antigravity discovers ~/.gemini/config/plugins/output-shelf automatically."
echo "Open: 概览 (Overview) → 插件 (Plugins) → 交付物 (Deliverables)"
