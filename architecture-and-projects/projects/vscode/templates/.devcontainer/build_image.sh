#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# 统一镜像构建与旧容器/旧镜像清理入口脚本
#   - 默认行为（无参数）：构建 robotics-develop:<ROS_DISTRO>
#   - 构建成功后自动移除关联的旧开发容器（如 midplatform-dev），并清理被替换的
#     悬空镜像层（<none>）及历史残留的 VSCode 私有镜像（vsc-templates-*），确保下次
#     执行 ./open_devcontainer.sh 100% 基于最新镜像拉起全新容器。
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKERFILE_BASE="${SCRIPT_DIR}/Dockerfile.base"
DOCKERFILE_DEVELOP="${SCRIPT_DIR}/Dockerfile.develop"
DEVCONTAINER_JSON="${SCRIPT_DIR}/devcontainer.json"

# 从 Dockerfile.base 自动解析版本变量
parse_arg() {
  local key="$1"
  local file="$2"
  grep -E "^ARG[[:space:]]+${key}=" "${file}" | head -n 1 | cut -d'=' -f2- | tr -d '[:space:]"'\'''
}

# 从 devcontainer.json 自动解析容器名（默认 midplatform-dev）
parse_container_name() {
  if [[ -f "${DEVCONTAINER_JSON}" ]] && command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
try:
    data = json.load(open(sys.argv[1]))
    for arg in data.get("runArgs", []):
        if arg.startswith("--name="):
            print(arg.split("=", 1)[1])
            sys.exit(0)
except Exception:
    pass
print("midplatform-dev")
' "${DEVCONTAINER_JSON}"
  else
    echo "midplatform-dev"
  fi
}

ROS_DISTRO="$(parse_arg "ROS_DISTRO" "${DOCKERFILE_BASE}")"
UBUNTU_VERSION="$(parse_arg "UBUNTU_VERSION" "${DOCKERFILE_BASE}")"
IMAGE_TAG="${ROS_DISTRO:-humble}"
CONTAINER_NAME="$(parse_container_name)"

BASE_IMAGE_NAME="robotics-base"
DEVELOP_IMAGE_NAME="robotics-develop"

BUILD_BASE=false
BUILD_DEVELOP=false
INTERACTIVE=false
CLEAN_OLD=true

usage() {
  cat <<EOF
用法: $(basename "$0") [选项]

默认行为（无参数）: 构建 ${DEVELOP_IMAGE_NAME}:${IMAGE_TAG}，成功后自动移除旧容器与被替换的旧镜像

选项:
  -b, --base          构建 base 镜像 (${BASE_IMAGE_NAME}:${IMAGE_TAG})
  -d, --develop       构建 develop 镜像 (${DEVELOP_IMAGE_NAME}:${IMAGE_TAG})
  -a, --all           依次构建 base 和 develop 镜像
  -i, --interactive   交互式选择要构建的镜像（直接回车默认仅构建 develop）
  -t, --tag <tag>     手动覆盖镜像 Tag（默认自动读取 Dockerfile.base 的 ROS_DISTRO=${IMAGE_TAG}）
      --no-clean      构建后保留已存在的旧容器与历史冗余镜像（不自动清理）
  -h, --help          显示帮助信息

示例:
  $(basename "$0")                 # 默认构建 develop 并自动淘汰旧容器/旧镜像
  $(basename "$0") --base          # 仅构建 base
  $(basename "$0") --all           # 构建 base + develop 并淘汰旧容器/旧镜像
  $(basename "$0") -i              # 交互式勾选
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -b|--base)
      BUILD_BASE=true
      shift
      ;;
    -d|--develop)
      BUILD_DEVELOP=true
      shift
      ;;
    -a|--all)
      BUILD_BASE=true
      BUILD_DEVELOP=true
      shift
      ;;
    -i|--interactive)
      INTERACTIVE=true
      shift
      ;;
    -t|--tag)
      if [[ $# -lt 2 ]]; then
        echo "[ERROR] --tag 需要指定参数值" >&2
        exit 1
      fi
      IMAGE_TAG="$2"
      shift 2
      ;;
    --no-clean)
      CLEAN_OLD=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[ERROR] 未知参数: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ "${INTERACTIVE}" == "true" ]]; then
  echo "检测到 Dockerfile.base 配置: Ubuntu=${UBUNTU_VERSION:-unknown}, ROS_DISTRO=${ROS_DISTRO:-unknown}"
  echo "请选择要构建的镜像:"
  echo "  1) 仅构建 develop (默认)"
  echo "  2) 仅构建 base"
  echo "  3) 构建 base + develop"
  read -r -p "请输入选项 [1/2/3，直接回车默认 1]: " choice
  case "${choice:-1}" in
    1)
      BUILD_BASE=false
      BUILD_DEVELOP=true
      ;;
    2)
      BUILD_BASE=true
      BUILD_DEVELOP=false
      ;;
    3)
      BUILD_BASE=true
      BUILD_DEVELOP=true
      ;;
    *)
      echo "[ERROR] 无效选项: ${choice}" >&2
      exit 1
      ;;
  esac
fi

# 未做任何选择时，默认只构建 develop
if [[ "${BUILD_BASE}" == "false" && "${BUILD_DEVELOP}" == "false" ]]; then
  BUILD_DEVELOP=true
fi

echo ">>> 镜像 Tag: ${IMAGE_TAG} (读取自 Dockerfile.base: ROS_DISTRO=${ROS_DISTRO})"

# 当仅构建 develop 且本地尚无 base 镜像时，自动先补齐 base 镜像
if [[ "${BUILD_DEVELOP}" == "true" && "${BUILD_BASE}" == "false" ]]; then
  if ! docker image inspect "${BASE_IMAGE_NAME}:${IMAGE_TAG}" >/dev/null 2>&1; then
    echo ">>> [提示] 本地尚未检测到 ${BASE_IMAGE_NAME}:${IMAGE_TAG}，自动一并构建 base 镜像..."
    BUILD_BASE=true
  fi
fi

if [[ "${BUILD_BASE}" == "true" ]]; then
  echo ">>> [1/2] 开始构建 ${BASE_IMAGE_NAME}:${IMAGE_TAG} ..."
  docker build \
    -t "${BASE_IMAGE_NAME}:${IMAGE_TAG}" \
    -f "${DOCKERFILE_BASE}" \
    "${SCRIPT_DIR}"
fi

if [[ "${BUILD_DEVELOP}" == "true" ]]; then
  echo ">>> [2/2] 开始构建 ${DEVELOP_IMAGE_NAME}:${IMAGE_TAG} (基于 ${BASE_IMAGE_NAME}:${IMAGE_TAG}) ..."
  docker build \
    --build-arg "BASE_IMAGE=${BASE_IMAGE_NAME}:${IMAGE_TAG}" \
    -t "${DEVELOP_IMAGE_NAME}:${IMAGE_TAG}" \
    -f "${DOCKERFILE_DEVELOP}" \
    "${PROJECT_ROOT}"
fi

if [[ "${CLEAN_OLD}" == "true" ]]; then
  echo ">>> [清理] 检查并移除关联的旧开发容器与旧镜像残留..."

  # 1. 移除固定命名的旧容器（如 midplatform-dev）及关联当前目录的 devcontainer 容器
  #    统一解析为 12 位短容器 ID 再去重，避免容器名与短 ID 指向同一容器时触发重复删除报错
  containers_to_remove=()
  named_cid="$(docker container inspect --format '{{slice .Id 0 12}}' "${CONTAINER_NAME}" 2>/dev/null || true)"
  [[ -n "${named_cid}" ]] && containers_to_remove+=("${named_cid}")
  while IFS= read -r cid; do
    [[ -n "${cid}" ]] && containers_to_remove+=("${cid}")
  done < <(docker ps -aq --no-trunc --filter "label=devcontainer.local_folder=${PROJECT_ROOT}" | cut -c1-12)

  if [[ ${#containers_to_remove[@]} -gt 0 ]]; then
    # 去重后统一移除（兼容 macOS 默认 Bash 3.2，不使用 mapfile）
    unique_cids=()
    while IFS= read -r ucid; do
      [[ -n "${ucid}" ]] && unique_cids+=("${ucid}")
    done < <(printf "%s\n" "${containers_to_remove[@]}" | awk '!seen[$0]++')
    echo "  -> 移除旧容器: ${unique_cids[*]}"
    docker rm -f "${unique_cids[@]}" >/dev/null
  else
    echo "  -> 当前无运行中或残留的旧开发容器。"
  fi

  # 2. 清理历史遗留的 VSCode 私有构建镜像（vsc-templates-*）
  legacy_vsc_imgs=()
  while IFS= read -r vimg; do
    [[ -n "${vimg}" ]] && legacy_vsc_imgs+=("${vimg}")
  done < <(docker images --format "{{.Repository}}:{{.Tag}}" | grep -E "^vsc-templates-" || true)
  if [[ ${#legacy_vsc_imgs[@]} -gt 0 ]]; then
    echo "  -> 移除历史冗余的 VSCode 私有镜像: ${legacy_vsc_imgs[*]}"
    docker rmi -f "${legacy_vsc_imgs[@]}" >/dev/null || true
  fi

  # 3. 清理被新构建顶替下来的 <none> 悬空镜像层
  docker image prune -f >/dev/null || true
fi

echo ">>> 构建完成！当前相关镜像状态："
docker images | grep -E "REPOSITORY|${BASE_IMAGE_NAME}|${DEVELOP_IMAGE_NAME}" || true
echo ">>> 提示：现在可执行 ./open_devcontainer.sh 直接以最新镜像启动全新容器。"
