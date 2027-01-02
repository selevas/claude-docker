FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

# Base system tools
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    wget \
    gnupg \
    git \
    unzip \
    zip \
    jq \
    less \
    vim \
    nano \
    tmux \
    procps \
    lsof \
    file \
    tree \
    xz-utils \
    build-essential \
    libssl-dev \
    poppler-utils \
    # Python
    python3 \
    python3-pip \
    python3-venv \
    python3-dev \
    # Perl
    perl \
    cpanminus \
    # Shell
    bash \
    zsh \
    && rm -rf /var/lib/apt/lists/*

# Node.js (via NodeSource), with npm bumped to latest afterward since the
# NodeSource package pins whatever npm shipped with that Node release.
#
# Pinned to an exact release so that bumping NODE_VERSION invalidates the
# build cache. Tracking only the major version left this layer cached on
# whatever patch release was current at the first build, missing security
# fixes. NodeSource publishes several builds of each release under different
# suffixes, hence the wildcard; the version check fails the build if the
# pin didn't take.
ARG NODE_VERSION=24.22.3
RUN curl -fsSL "https://deb.nodesource.com/setup_${NODE_VERSION%%.*}.x" | bash - \
    && apt-get install -y --no-install-recommends "nodejs=${NODE_VERSION}-*" \
    && rm -rf /var/lib/apt/lists/* \
    && test "$(node --version)" = "v${NODE_VERSION}" \
    && npm install -g npm@latest

# nvm, for installing/switching to specific Node or npm versions on demand.
# The NodeSource install above remains the default `node`/`npm` on PATH;
# nvm only takes over once a shell sources it (via .bashrc/.zshrc below) and
# `nvm use` is run.
ARG NVM_VERSION=0.40.7
ENV NVM_DIR=/root/.nvm
RUN curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/v${NVM_VERSION}/install.sh" | bash \
    && for rc in /root/.bashrc /root/.zshrc; do \
        touch "$rc"; \
        grep -q 'NVM_DIR' "$rc" || printf '%s\n' \
            'export NVM_DIR="$HOME/.nvm"' \
            '[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"' \
            '[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"' \
            >> "$rc"; \
    done

# ripgrep and fd (fast search tools Claude Code uses heavily)
RUN curl -LO https://github.com/BurntSushi/ripgrep/releases/download/14.1.1/ripgrep_14.1.1-1_amd64.deb \
    && dpkg -i ripgrep_14.1.1-1_amd64.deb \
    && rm ripgrep_14.1.1-1_amd64.deb

RUN curl -LO https://github.com/sharkdp/fd/releases/download/v10.2.0/fd-musl_10.2.0_amd64.deb \
    && dpkg -i fd-musl_10.2.0_amd64.deb \
    && rm fd-musl_10.2.0_amd64.deb

# gh CLI
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update \
    && apt-get install -y gh \
    && rm -rf /var/lib/apt/lists/*

# gcloud CLI
RUN curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg \
        | gpg --dearmor -o /usr/share/keyrings/cloud.google.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" \
        > /etc/apt/sources.list.d/google-cloud-sdk.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends google-cloud-cli \
    && rm -rf /var/lib/apt/lists/* \
    && gcloud --version

# Headless Chromium for Playwright: system libraries and fonts only.
#
# The browser itself is downloaded per repo, since Playwright only runs the
# build matching its own package version. Playwright's installer knows the
# package list for the distro. The libraries rarely change between releases,
# so this pin needn't track the version a repo uses.
ARG PLAYWRIGHT_VERSION=1.66.0
RUN npx -y playwright@${PLAYWRIGHT_VERSION} install-deps chromium \
    && rm -rf /var/lib/apt/lists/*

# Browsers go in a host cache that run.sh bind-mounts here
# (PLAYWRIGHT_BROWSERS_DIR, default ~/.cache/claude-sandbox/playwright-browsers),
# so each version downloads once per machine and is shared by every sandbox,
# instead of landing in /root/.cache, which is lost with the --rm container.
# Playwright keeps each browser version in its own subdirectory and locks the
# directory while installing, so concurrent sandboxes are safe.
ENV PLAYWRIGHT_BROWSERS_PATH=/workspace/.playwright-browsers

# Zoho Catalyst CLI, pinned
#
# npm skips the package's install scripts here. That's harmless: its
# postinstall only checks the Node.js version, and the skipped native builds
# (ssh2, cpu-features) are optional speedups with pure-JS fallbacks.
ARG CATALYST_CLI_VERSION=1.29.3
RUN npm install -g zcatalyst-cli@${CATALYST_CLI_VERSION} \
    && catalyst --version

# Godot editor (standard build, no C#), which doubles as the CLI for running,
# importing and exporting projects with --headless.
#
# Upstream omits a zero patch number, so 4.8.0 is released as "4.8". The
# checksum comes from the release's SHA512-SUMS.txt; update both together.
# Export templates aren't included, as they add over a gigabyte.
ARG GODOT_VERSION=4.8
ARG GODOT_SHA512=3b56f9fe8f0ea24c9af9ed820d6f7897664aef4aa0fba5fa8cfc2ed6022782bba1a7a1ca69b940e680b0e942b3e154c651db1609c9eb9c96f31f2fad8352193b
RUN godot="Godot_v${GODOT_VERSION}-stable_linux.x86_64" \
    && curl -fsSL -o /tmp/godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/${godot}.zip" \
    && echo "${GODOT_SHA512}  /tmp/godot.zip" | sha512sum -c - \
    && unzip -q /tmp/godot.zip -d /tmp \
    && install -m 755 "/tmp/${godot}" /usr/local/bin/godot \
    && rm /tmp/godot.zip "/tmp/${godot}" \
    && godot --headless --version

# Claude Code CLI
#
# The version is pinned via CLAUDE_CODE_VERSION, so the in-app auto-updater is
# disabled. Its background `npm install -g` skips install.cjs, which leaves
# bin/claude.exe as a stub and breaks every launch after the first.
COPY managed-settings.json /etc/claude-code/managed-settings.json
ARG CLAUDE_CODE_VERSION=2.1.358
ENV DISABLE_AUTOUPDATER=1
RUN npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION} \
    && node "$(npm root -g)/@anthropic-ai/claude-code/install.cjs" \
    && mkdir -p /root/.local/bin \
    && ln -s "$(which claude)" /root/.local/bin/claude \
    && claude --version

# In rootless Podman, UID 0 inside the container maps to the host user, so
# bind-mounted files owned by the host user are accessible as root here.
# HOME is set to match the .claude bind mount target in run.sh.
ENV HOME=/root

# TERM arrives as plain "xterm" with no COLORTERM, so Claude Code assumes 16
# colors and maps theme RGB values to the nearest basic color. The host
# terminal supports 24-bit color. TERM itself is left generic because the
# host's terminfo entry (e.g. xterm-kitty) isn't installed in the image.
ENV COLORTERM=truecolor

ENV PNPM_HOME=/root/.local/share/pnpm
ENV PATH="/root/.local/bin:${PNPM_HOME}:${PATH}"

# pnpm, pinned and baked into the image.
#
# Installed via npm rather than corepack so the binary is present at build
# time with no runtime network round trip and no version resolution.
#
# npm itself is NOT removed: it ships inside the NodeSource nodejs package
# and installs the Claude Code CLI above. pnpm is added alongside it, and is
# the package manager for the workspace.
#
# npm skips pnpm's install script here, which would leave the `pnpm` bin as a
# placeholder that runs pnpm through Node.js on every call. Running it by hand
# swaps in the native binary.
ARG PNPM_VERSION=12.3.4
RUN npm install -g pnpm@${PNPM_VERSION} \
    && node "$(npm root -g)/pnpm/install.js" \
    && pnpm --version

# pnpm configuration, as environment variables.
#
# pnpm 11+ reads only auth settings from .npmrc and ignored these there, and
# its global config.yaml refuses manage-package-manager-versions. Environment
# variables work for both, and keep them out of npm's config, which warned
# about them on every call.
#
# pnpm_config_manage_package_manager_versions=false
#   pnpm otherwise honours the "packageManager" field in package.json and
#   self-downloads a matching version on every fresh container. Disabling it
#   means the image's pinned PNPM_VERSION above always wins.
#
# pnpm_config_store_dir=/workspace/.pnpm-store
#   run.sh bind-mounts a host directory here (PNPM_STORE_DIR, default
#   ~/.cache/claude-sandbox/pnpm-store), so the store survives the --rm
#   container and is shared by every sandbox running side by side. pnpm's
#   store is content-addressable and safe for concurrent use.
#
#   Trade-off: link(2) refuses to hardlink across mount points even when both
#   sit on the same host filesystem, so pnpm falls back to copying packages
#   into node_modules instead of hardlinking. Installs still skip the
#   network; they just use more disk per project.
ENV pnpm_config_manage_package_manager_versions=false \
    pnpm_config_store_dir=/workspace/.pnpm-store

WORKDIR /workspace

CMD ["bash"]
