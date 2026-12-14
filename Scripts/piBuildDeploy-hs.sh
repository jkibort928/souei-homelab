#!/usr/bin/env bash
set -euo pipefail

# --- Configuration ---
DEBIAN_TAG="bookworm"
IMAGE_NAME="localhost/pi-haskell:${DEBIAN_TAG}"
CABAL_VOL="pi-cabal-cache-${DEBIAN_TAG}"
REPO_DIR="${HOME}/dev/personal/hs-ttp"
REPO_URL="git@github.com:jkibort928/hs-ttp.git"
EXE_NAME="hs-ttp"
SSH_HOST="pissh"
REMOTE_DEST="~/.local/bin/hs-ttp"

# 1. Ensure aarch64 binfmt_misc is registered (only prompts sudo once per boot)
if [[ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ]]; then
  echo "Registering qemu-aarch64 in binfmt_misc..."
  sudo podman run --privileged --rm docker.io/tonistiigi/binfmt --install arm64
fi

# 2. Build the local arm64 builder image if it doesn't exist
if ! podman image exists "$IMAGE_NAME"; then
  echo "Building $IMAGE_NAME (one-time setup)..."
podman build --platform linux/arm64 --security-opt label=disable -t "$IMAGE_NAME" -f - . <<EOF
FROM docker.io/library/debian:${DEBIAN_TAG}-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential ca-certificates curl git xz-utils \
    libffi-dev libgmp-dev libncurses-dev pkg-config zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
    
ENV BOOTSTRAP_HASKELL_NONINTERACTIVE=1 \
    BOOTSTRAP_HASKELL_INSTALL_HLS=0 \
    BOOTSTRAP_HASKELL_INSTALL_STACK=0 \
    PATH="/root/.ghcup/bin:/root/.cabal/bin:\${PATH}"

RUN curl --proto '=https' --tlsv1.2 -sSf https://get-ghcup.haskell.org | sh

WORKDIR /workspace
EOF
fi

# 3. Clone or pull latest changes via dev distrobox
if [[ ! -d "${REPO_DIR}/.git" ]]; then
  echo "Cloning ${REPO_URL} into ${REPO_DIR}..."
  mkdir -p "$(dirname "$REPO_DIR")"
  distrobox enter dev -- git clone "$REPO_URL" "$REPO_DIR"
else
  echo "Updating ${REPO_DIR}..."
  distrobox enter dev -- git -C "$REPO_DIR" pull --ff-only
fi

# 4. Run ephemeral build container
echo "Compiling in $REPO_DIR for aarch64..."
podman run --rm \
  --platform linux/arm64 \
  --security-opt label=disable \
  -e GHCRTS="-V0" \
  -v "${REPO_DIR}:/workspace" \
  -v "${CABAL_VOL}:/root/.cabal" \
  "$IMAGE_NAME" \
  bash -c "cabal update && cabal build -j1 --builddir=dist-newstyle-arm64 && cp \"\$(cabal list-bin ${EXE_NAME} --builddir=dist-newstyle-arm64)\" /workspace/dist-newstyle-arm64/${EXE_NAME}"

# 5. Deploy to Pi atomically over SSH/SCP
LOCAL_BIN="${REPO_DIR}/dist-newstyle-arm64/${EXE_NAME}"
echo "Deploying ${LOCAL_BIN} to ${SSH_HOST}:${REMOTE_DEST}..."
ssh "$SSH_HOST" "mkdir -p ~/.local/bin"
scp "$LOCAL_BIN" "${SSH_HOST}:${REMOTE_DEST}.tmp"
ssh "$SSH_HOST" "mv ${REMOTE_DEST}.tmp ${REMOTE_DEST} && chmod +x ${REMOTE_DEST}"

echo "Verifying binary on ${SSH_HOST}..."
ssh "$SSH_HOST" "${REMOTE_DEST} --version"

echo "Done."
