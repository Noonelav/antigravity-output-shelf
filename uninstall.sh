#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="${HOME}/.gemini/config/plugins/output-shelf"
DATA_DIR="${HOME}/.gemini/antigravity/plugin_data/output-shelf"

pkill -x OutputShelfTray 2>/dev/null || true

if [[ -d "${TARGET_DIR}" ]]; then
  rm -rf "${TARGET_DIR}"
  echo "Removed plugin directory: ${TARGET_DIR}"
else
  echo "Plugin directory not found: ${TARGET_DIR}"
fi

if [[ "${1:-}" == "--purge-data" ]]; then
  rm -rf "${DATA_DIR}"
  echo "Removed archived deliverables data: ${DATA_DIR}"
else
  echo "Archived deliverables were kept at: ${DATA_DIR}"
  echo "Run './uninstall.sh --purge-data' if you also want to delete archived files."
fi
