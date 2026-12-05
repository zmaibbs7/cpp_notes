#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# 一键以 VSCode Dev Container 模式打开当前项目（无需先开本地窗口再点弹窗）
#   - 若本地尚无目标开发镜像（如首次克隆仓库），自动调用 build_image.sh 构建；
#   - 用法：./open_devcontainer.sh [--dry-run]
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRY_RUN=false

if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=true
fi

if [[ "${DRY_RUN}" == "false" ]] && ! command -v code >/dev/null 2>&1; then
  echo "[ERROR] 未检测到 'code' 命令，请先在 VSCode 中执行："
  echo "  Shell Command: Install 'code' command in PATH"
  exit 1
fi

# 从 devcontainer.json 读取容器内工作目录与目标镜像名
WORKSPACE_FOLDER="/workspace"
DEV_IMAGE="robotics-develop:humble"
DEVCONTAINER_JSON="${SCRIPT_DIR}/.devcontainer/devcontainer.json"
if [[ -f "${DEVCONTAINER_JSON}" ]] && command -v python3 >/dev/null 2>&1; then
  read -r WORKSPACE_FOLDER DEV_IMAGE < <(python3 -c '
import json, sys
with open(sys.argv[1]) as f:
    cfg = json.load(f)
ws = cfg.get("workspaceFolder", "/workspace")
img = cfg.get("image", "")
print(f"{ws} {img}")
' "${DEVCONTAINER_JSON}")
fi

# 防呆兜底：若配置了镜像名且本机尚不存在该镜像，自动触发首次构建
if [[ -n "${DEV_IMAGE}" ]] && command -v docker >/dev/null 2>&1; then
  if ! docker image inspect "${DEV_IMAGE}" >/dev/null 2>&1; then
    echo ">>> [提示] 本地尚未检测到开发镜像 '${DEV_IMAGE}'，自动调用 build_image.sh 构建..."
    "${SCRIPT_DIR}/.devcontainer/build_image.sh" --all
  fi
fi

# 将项目绝对路径编码为 16 进制（VSCode dev-container URI 规范）
if command -v xxd >/dev/null 2>&1; then
  HEX_PATH="$(printf "%s" "${SCRIPT_DIR}" | xxd -p -c 256 | tr -d '\n')"
elif command -v python3 >/dev/null 2>&1; then
  HEX_PATH="$(python3 -c 'import sys; print(sys.argv[1].encode("utf-8").hex())' "${SCRIPT_DIR}")"
else
  echo "[ERROR] 需要 xxd 或 python3 来编码项目路径" >&2
  exit 1
fi

URI="vscode-remote://dev-container+${HEX_PATH}${WORKSPACE_FOLDER}"
echo ">>> 正在以 Dev Container 模式打开: ${SCRIPT_DIR} -> ${WORKSPACE_FOLDER} (image: ${DEV_IMAGE:-build})"
if [[ "${DRY_RUN}" == "true" ]]; then
  echo ">>> [DRY-RUN] code --folder-uri \"${URI}\""
  exit 0
fi

code --folder-uri "${URI}"
