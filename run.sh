#!/usr/bin/env bash
set -euo pipefail

IMAGE="claude-sandbox"
PROJECT_NAME=$(basename "$(pwd)")

# Dev server port mapping, published on the host's loopback only.
EXTERNAL_PORT="${DEV_EXTERNAL_PORT:-5173}"
INTERNAL_PORT="${DEV_INTERNAL_PORT:-5173}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [-p external-port] [--gcloud] [--catalyst] [extra-path ...]

Start the ${IMAGE} container with the current directory mounted at
/workspace/${PROJECT_NAME}.

Options:
  -p PORT      Host port for the dev server (overrides DEV_EXTERNAL_PORT)
  --gcloud     Mount the host's gcloud config and credentials
  --catalyst   Mount the host's Zoho Catalyst CLI login
  -h, --help   Show this help and exit

Each extra-path is mounted read-write at /workspace/<dirname>.

Environment:
  DEV_EXTERNAL_PORT  Host port for the dev server (default: 5173)
  DEV_INTERNAL_PORT  Container port for the dev server (default: 5173)
  PNPM_STORE_DIR     Host pnpm store (default: ~/.cache/claude-sandbox/pnpm-store)
  PLAYWRIGHT_BROWSERS_DIR  Host Playwright browser cache
                     (default: ~/.cache/claude-sandbox/playwright-browsers)
  CLOUDSDK_CONFIG    Host gcloud config dir used by --gcloud (default: ~/.config/gcloud)
  CATALYST_CONFIG_DIR  Host Catalyst config dir used by --catalyst
                     (default: ~/.config/zcatalyst-cli-nodejs)
EOF
}

# -p overrides DEV_EXTERNAL_PORT, e.g. to run several sandboxes side by side.
# --gcloud mounts the host's gcloud config and credentials (see below).
# --catalyst mounts the host's Zoho Catalyst CLI login (see below).
# getopts has no long options, so "-:" routes --name through as opt "-".
GCLOUD=0
CATALYST=0
while getopts ":hp:-:" opt; do
  case "${opt}" in
    h) usage; exit 0 ;;
    p) EXTERNAL_PORT="${OPTARG}" ;;
    -)
      case "${OPTARG}" in
        help) usage; exit 0 ;;
        gcloud) GCLOUD=1 ;;
        catalyst) CATALYST=1 ;;
        *) echo "Unknown option: --${OPTARG}" >&2; exit 1 ;;
      esac
      ;;
    :) echo "Option -${OPTARG} requires a port" >&2; exit 1 ;;
    *) echo "Unknown option: -${OPTARG}" >&2; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

# Claude Code stores onboarding state here (outside ~/.claude/)
touch "${HOME}/.claude.json"

# pnpm store, shared by every sandbox and kept across container runs.
# Mounted at /workspace/.pnpm-store, which the image's pnpm_config_store_dir
# points at.
PNPM_STORE="${PNPM_STORE_DIR:-${HOME}/.cache/claude-sandbox/pnpm-store}"
mkdir -p "${PNPM_STORE}"

# Playwright browsers, shared by every sandbox and kept across container runs.
# Mounted at /workspace/.playwright-browsers, which the image's
# PLAYWRIGHT_BROWSERS_PATH points at.
PLAYWRIGHT_BROWSERS="${PLAYWRIGHT_BROWSERS_DIR:-${HOME}/.cache/claude-sandbox/playwright-browsers}"
mkdir -p "${PLAYWRIGHT_BROWSERS}"

# Build extra mount flags from any additional arguments.
# Usage: claude-docker [-p external-port] [--gcloud] [--catalyst] [extra-path ...]
# Each path is mounted read-write at /workspace/<dirname>.
EXTRA_MOUNTS=()

# The host's gcloud config and credentials, so the sandbox runs as whatever
# account the host is signed into. Opt-in only, since it exposes every
# account and project configured on the host. Read-write, since gcloud
# refreshes tokens and writes its credential database here.
if [[ "${GCLOUD}" -eq 1 ]]; then
  GCLOUD_CONFIG="${CLOUDSDK_CONFIG:-${HOME}/.config/gcloud}"
  mkdir -p "${GCLOUD_CONFIG}"
  EXTRA_MOUNTS+=(-v "${GCLOUD_CONFIG}":/root/.config/gcloud)
fi

# The host's Zoho Catalyst CLI login, so `catalyst deploy` works without
# logging in again inside each --rm container. Opt-in for the same reason as
# --gcloud. Read-write, since the CLI refreshes tokens here. The directory
# also holds the key that encrypts those tokens, so both move together.
if [[ "${CATALYST}" -eq 1 ]]; then
  CATALYST_CONFIG="${CATALYST_CONFIG_DIR:-${XDG_CONFIG_HOME:-${HOME}/.config}/zcatalyst-cli-nodejs}"
  mkdir -p -m 700 "${CATALYST_CONFIG}"
  EXTRA_MOUNTS+=(-v "${CATALYST_CONFIG}":/root/.config/zcatalyst-cli-nodejs)
fi

for dir in "$@"; do
  abs=$(realpath "${dir}")
  name=$(basename "${abs}")
  EXTRA_MOUNTS+=(-v "${abs}":/workspace/"${name}")
done

# To isolate network access, uncomment: --network none
# Note: this will break the Anthropic API connection.
podman run -it --rm \
  -v "${HOME}/.claude":/root/.claude \
  -v "${HOME}/.claude.json":/root/.claude.json \
  -v "$(pwd)":/workspace/"${PROJECT_NAME}" \
  -v "${PNPM_STORE}":/workspace/.pnpm-store \
  -v "${PLAYWRIGHT_BROWSERS}":/workspace/.playwright-browsers \
  -v "${HOME}/.gitconfig":/root/.gitconfig:ro \
  -p "127.0.0.1:${EXTERNAL_PORT}:${INTERNAL_PORT}" \
  "${EXTRA_MOUNTS[@]+"${EXTRA_MOUNTS[@]}"}" \
  --workdir /workspace/"${PROJECT_NAME}" \
  "${IMAGE}" \
  bash
