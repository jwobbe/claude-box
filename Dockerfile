# syntax=docker/dockerfile:1
#
# claude-box: Claude Code CLI dev container
#   .NET SDKs 8 → 11, Python via uv (3.11–3.14), QuantConnect LEAN CLI,
#   Docker CLI + engine (host-socket or docker-in-docker), Terraform, Node LTS, gh, and the
#   usual search/text tooling Claude Code expects.
#
# Build with the launcher (`./claude-box --build`) so USER_UID/USER_GID match your host user.

FROM ubuntu:24.04

ARG USERNAME=dev
ARG USER_UID=1000
ARG USER_GID=1000
ARG NODE_MAJOR=24
ARG DOTNET_CHANNELS="8.0 9.0 10.0 11.0"
ARG PYTHON_VERSIONS="3.11 3.12 3.13 3.14"

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=Etc/UTC

# ---- Base OS tooling --------------------------------------------------------
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl wget gnupg \
      sudo gosu tini tzdata \
      git git-lfs openssh-client \
      bash-completion less nano vim-tiny \
      procps psmisc htop lsof strace iproute2 iputils-ping dnsutils netcat-openbsd socat \
      rsync unzip zip xz-utils bzip2 zstd file tree \
      jq ripgrep fd-find bat fzf shellcheck sqlite3 bubblewrap \
      build-essential pkg-config cmake \
      python3 python3-dev python3-venv python-is-python3 \
      libicu74 libssl3 zlib1g libgssapi-krb5-2 \
 && ln -s /usr/bin/fdfind /usr/local/bin/fd \
 && ln -s /usr/bin/batcat /usr/local/bin/bat \
 && rm -rf /var/lib/apt/lists/*

# ---- Docker engine + CLI plugins, GitHub CLI, Node.js -----------------------
RUN install -m 0755 -d /etc/apt/keyrings \
 && arch="$(dpkg --print-architecture)" \
 && codename="$(. /etc/os-release && echo "$VERSION_CODENAME")" \
 && curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc \
 && echo "deb [arch=${arch} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${codename} stable" \
      > /etc/apt/sources.list.d/docker.list \
 && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o /etc/apt/keyrings/githubcli.gpg \
 && echo "deb [arch=${arch} signed-by=/etc/apt/keyrings/githubcli.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
 && curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg \
 && echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" \
      > /etc/apt/sources.list.d/nodesource.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
      gh nodejs \
 && rm -rf /var/lib/apt/lists/*

# yq (mikefarah) — Ubuntu's "yq" package is a different, jq-wrapper tool.
# Pinned so rebuilds are reproducible; bump YQ_VERSION (or set it to "latest") to upgrade.
ARG YQ_VERSION=v4.54.3
RUN if [[ "$YQ_VERSION" == latest ]]; then url=https://github.com/mikefarah/yq/releases/latest/download; \
    else url="https://github.com/mikefarah/yq/releases/download/${YQ_VERSION}"; fi \
 && curl -fsSL "${url}/yq_linux_$(dpkg --print-architecture)" \
      -o /usr/local/bin/yq \
 && chmod 0755 /usr/local/bin/yq

# ---- .NET SDKs (side by side) -----------------------------------------------
ENV DOTNET_ROOT=/usr/share/dotnet \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    NUGET_XMLDOC_MODE=skip
# Appended (not prepended) so it can't shadow system binaries; picks up SDK launchers such as dnx.
ENV PATH=${PATH}:${DOTNET_ROOT}

# A channel without a GA release yet (e.g. a .NET preview/RC) falls back to the latest preview build.
RUN curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh \
 && chmod +x /tmp/dotnet-install.sh \
 && for channel in ${DOTNET_CHANNELS}; do \
      /tmp/dotnet-install.sh --channel "$channel" --install-dir "$DOTNET_ROOT" --no-path \
        || /tmp/dotnet-install.sh --channel "$channel" --quality preview --install-dir "$DOTNET_ROOT" --no-path; \
    done \
 && ln -s "$DOTNET_ROOT/dotnet" /usr/local/bin/dotnet \
 && if [ -e "$DOTNET_ROOT/dnx" ]; then ln -s "$DOTNET_ROOT/dnx" /usr/local/bin/dnx; fi \
 && rm /tmp/dotnet-install.sh \
 && dotnet --list-sdks

# ---- uv ---------------------------------------------------------------------
# UV_VERSION=latest, or a release like 0.9.5. Pinned so rebuilds are reproducible.
ARG UV_VERSION=0.13.8
RUN if [[ "$UV_VERSION" == latest ]]; then url=https://astral.sh/uv/install.sh; \
    else url="https://astral.sh/uv/${UV_VERSION}/install.sh"; fi \
 && curl -LsSf "$url" | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh \
 && uv --version

# ---- Non-root user ----------------------------------------------------------
# ubuntu:24.04 ships a default "ubuntu" user on uid 1000; remove it so our user can take that uid.
RUN (userdel -r ubuntu 2>/dev/null || true) \
 && groupadd --gid "${USER_GID}" "${USERNAME}" \
 && useradd --uid "${USER_UID}" --gid "${USER_GID}" --create-home --shell /bin/bash "${USERNAME}" \
 && usermod -aG docker "${USERNAME}" \
 && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${USERNAME}" \
 && chmod 0440 "/etc/sudoers.d/${USERNAME}" \
 && git config --system safe.directory '*' \
 && git config --system init.defaultBranch main \
 && install -d -o "${USERNAME}" -g "${USERNAME}" /opt/lean

ENV PATH=/home/${USERNAME}/.local/bin:/home/${USERNAME}/.dotnet/tools:/home/${USERNAME}/.npm-global/bin:${PATH} \
    NPM_CONFIG_PREFIX=/home/${USERNAME}/.npm-global \
    UV_LINK_MODE=copy \
    UV_PYTHON_PREFERENCE=managed \
    PYTHONNET_PYDLL=/home/${USERNAME}/.local/lib/libpython3.11.so \
    CLAUDE_CONFIG_DIR=/home/${USERNAME}/.claude \
    DISABLE_AUTOUPDATER=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    DEVBOX_USER=${USERNAME}

USER ${USERNAME}
WORKDIR /home/${USERNAME}

RUN mkdir -p ~/.local/bin ~/.local/lib ~/.npm-global

# ---- Python (uv-managed) + Python CLI tools ---------------------------------
# LEAN embeds Python 3.11 via pythonnet; PYTHONNET_PYDLL points at a stable link to its libpython.
RUN uv python install ${PYTHON_VERSIONS} \
 && py311="$(uv python find 3.11)" \
 && pydll="$(ls "$(dirname "$py311")"/../lib/libpython3.11.so* | head -n1)" \
 && ln -sf "$pydll" "$PYTHONNET_PYDLL" \
 && test -e "$PYTHONNET_PYDLL" \
 && uv tool install lean \
 && uv tool install ruff \
 && uv tool install pre-commit \
 && uv cache clean

# ---- QuantConnect LEAN engine, built from source (backtests without Docker) ---
# LEAN_REF is a full commit SHA (pinned so rebuilds are reproducible), a tag or a branch. A branch
# is only re-fetched when this layer rebuilds, so pair it with LEAN_CACHEBUST=$(date +%s).
# Source and sample data stay in /opt/lean/src for reference.
ARG LEAN_REF=8a0c6494fa02c76ca14fa08cc58d7756afb878e9
ARG LEAN_CACHEBUST=0
ENV LEAN_HOME=/opt/lean
RUN echo "LEAN ref: ${LEAN_REF} (cachebust: ${LEAN_CACHEBUST})" \
 && git init -q "$LEAN_HOME/src" \
 && git -C "$LEAN_HOME/src" fetch -q --depth 1 --no-tags https://github.com/QuantConnect/Lean.git "${LEAN_REF}" \
 && git -C "$LEAN_HOME/src" -c advice.detachedHead=false checkout -q FETCH_HEAD \
 && git -C "$LEAN_HOME/src" rev-parse --short HEAD > "$LEAN_HOME/commit" \
 && rm -rf "$LEAN_HOME/src/.git" \
 && grep -oP '<TargetFramework>\K[^<]+' "$LEAN_HOME/src/Launcher/QuantConnect.Lean.Launcher.csproj" \
      > "$LEAN_HOME/target-framework" \
 && dotnet build "$LEAN_HOME/src/Launcher/QuantConnect.Lean.Launcher.csproj" \
      -c Release -o "$LEAN_HOME/bin" -nologo -v q \
 && find "$LEAN_HOME/src" -type d \( -name bin -o -name obj \) -prune -exec rm -rf {} + \
 && dotnet nuget locals all --clear

# Python 3.11 environment for LEAN, pinned to the versions in LEAN's own foundation image.
ARG LEAN_PY_PACKAGES="numpy pandas scipy wrapt scikit-learn statsmodels matplotlib"
RUN pins="" \
 && for p in ${LEAN_PY_PACKAGES}; do \
      v="$(grep -oP "^\s+\Q${p}\E==\K\S+" "$LEAN_HOME/src/DockerfileLeanFoundation" | head -n1 || true)"; \
      pins+=" ${p}${v:+==$v}"; \
    done \
 && echo "LEAN python packages:${pins}" \
 && uv venv --python 3.11 "$LEAN_HOME/venv" \
 && uv pip install --python "$LEAN_HOME/venv/bin/python" ${pins} \
 && uv cache clean

# ---- .NET global tools ------------------------------------------------------
RUN dotnet tool install --global dotnet-ef \
 && dotnet nuget locals all --clear

# ---- Terraform CLI ----------------------------------------------------------
# HashiCorp release zip, checksum-verified. Pinned so rebuilds are reproducible; placed after LEAN
# so bumping TERRAFORM_VERSION doesn't rebuild it.
ARG TERRAFORM_VERSION=1.17.3
USER root
RUN tmp="$(mktemp -d)" \
 && base="https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}" \
 && zip="terraform_${TERRAFORM_VERSION}_linux_$(dpkg --print-architecture).zip" \
 && curl -fsSL "${base}/${zip}" -o "${tmp}/${zip}" \
 && curl -fsSL "${base}/terraform_${TERRAFORM_VERSION}_SHA256SUMS" -o "${tmp}/SHA256SUMS" \
 && (cd "$tmp" && grep " ${zip}\$" SHA256SUMS | sha256sum -c -) \
 && unzip -q "${tmp}/${zip}" terraform -d /usr/local/bin \
 && chmod 0755 /usr/local/bin/terraform \
 && rm -rf "$tmp" \
 && terraform -version
USER ${USERNAME}
# Providers are cached in the terraform-cache volume, so `terraform init` doesn't re-download them.
ENV TF_PLUGIN_CACHE_DIR=/home/${USERNAME}/.cache/terraform

# tflint, plus the azurerm ruleset baked into the default plugin dir. A .tflint.hcl with
# `plugin "azurerm" { enabled = true }` (no source/version), or one pinned to this ruleset version,
# works without `tflint --init`. Other plugins still need `tflint --init` and are lost on exit.
ARG TFLINT_VERSION=0.66.0
ARG TFLINT_AZURERM_VERSION=0.33.0
USER root
RUN tmp="$(mktemp -d)" \
 && base="https://github.com/terraform-linters/tflint/releases/download/v${TFLINT_VERSION}" \
 && zip="tflint_linux_$(dpkg --print-architecture).zip" \
 && curl -fsSL "${base}/${zip}" -o "${tmp}/${zip}" \
 && curl -fsSL "${base}/checksums.txt" -o "${tmp}/checksums.txt" \
 && (cd "$tmp" && grep " ${zip}\$" checksums.txt | sha256sum -c -) \
 && unzip -q "${tmp}/${zip}" tflint -d /usr/local/bin \
 && chmod 0755 /usr/local/bin/tflint \
 && rm -rf "$tmp" \
 && tflint --version
USER ${USERNAME}
RUN tmp="$(mktemp -d)" \
 && base="https://github.com/terraform-linters/tflint-ruleset-azurerm/releases/download/v${TFLINT_AZURERM_VERSION}" \
 && zip="tflint-ruleset-azurerm_linux_$(dpkg --print-architecture).zip" \
 && dir="$HOME/.tflint.d/plugins/github.com/terraform-linters/tflint-ruleset-azurerm/${TFLINT_AZURERM_VERSION}" \
 && curl -fsSL "${base}/${zip}" -o "${tmp}/${zip}" \
 && curl -fsSL "${base}/checksums.txt" -o "${tmp}/checksums.txt" \
 && (cd "$tmp" && grep " ${zip}\$" checksums.txt | sha256sum -c -) \
 && mkdir -p "$dir" \
 && unzip -q "${tmp}/${zip}" tflint-ruleset-azurerm -d "$dir" \
 && chmod 0755 "$dir/tflint-ruleset-azurerm" \
 && ln -s "$dir/tflint-ruleset-azurerm" "$HOME/.tflint.d/plugins/tflint-ruleset-azurerm" \
 && rm -rf "$tmp"

# terraform-docs (generates module README inputs/outputs tables).
ARG TERRAFORM_DOCS_VERSION=0.25.1
USER root
RUN tmp="$(mktemp -d)" \
 && base="https://github.com/terraform-docs/terraform-docs/releases/download/v${TERRAFORM_DOCS_VERSION}" \
 && tgz="terraform-docs-v${TERRAFORM_DOCS_VERSION}-linux-$(dpkg --print-architecture).tar.gz" \
 && curl -fsSL "${base}/${tgz}" -o "${tmp}/${tgz}" \
 && curl -fsSL "${base}/terraform-docs-v${TERRAFORM_DOCS_VERSION}.sha256sum" -o "${tmp}/SHA256SUMS" \
 && (cd "$tmp" && grep " ${tgz}\$" SHA256SUMS | sha256sum -c -) \
 && tar -xzf "${tmp}/${tgz}" -C "$tmp" terraform-docs \
 && install -m 0755 "${tmp}/terraform-docs" /usr/local/bin/terraform-docs \
 && rm -rf "$tmp" \
 && terraform-docs --version
USER ${USERNAME}

# ---- Linters and formatters -------------------------------------------------
# hadolint (Dockerfile linter). Release assets use uname-style arch names (x86_64, arm64).
ARG HADOLINT_VERSION=2.16.1
USER root
RUN tmp="$(mktemp -d)" \
 && case "$(uname -m)" in aarch64) arch=arm64 ;; *) arch="$(uname -m)" ;; esac \
 && base="https://github.com/hadolint/hadolint/releases/download/v${HADOLINT_VERSION}" \
 && bin="hadolint-linux-${arch}" \
 && curl -fsSL "${base}/${bin}" -o "${tmp}/${bin}" \
 && curl -fsSL "${base}/checksums.sha256" -o "${tmp}/checksums.sha256" \
 && (cd "$tmp" && grep " \*${bin}\$" checksums.sha256 | sha256sum -c -) \
 && install -m 0755 "${tmp}/${bin}" /usr/local/bin/hadolint \
 && rm -rf "$tmp" \
 && hadolint --version

# actionlint (GitHub Actions workflow linter). Runs shellcheck on `run:` steps when it's on PATH.
ARG ACTIONLINT_VERSION=1.7.12
RUN tmp="$(mktemp -d)" \
 && base="https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}" \
 && tgz="actionlint_${ACTIONLINT_VERSION}_linux_$(dpkg --print-architecture).tar.gz" \
 && curl -fsSL "${base}/${tgz}" -o "${tmp}/${tgz}" \
 && curl -fsSL "${base}/actionlint_${ACTIONLINT_VERSION}_checksums.txt" -o "${tmp}/checksums.txt" \
 && (cd "$tmp" && grep " ${tgz}\$" checksums.txt | sha256sum -c -) \
 && tar -xzf "${tmp}/${tgz}" -C "$tmp" actionlint \
 && install -m 0755 "${tmp}/actionlint" /usr/local/bin/actionlint \
 && rm -rf "$tmp" \
 && actionlint --version

# shfmt (shell formatter). Ubuntu's package, as upstream releases publish no checksums. Its own
# layer so the base apt layer stays untouched.
RUN apt-get update \
 && apt-get install -y --no-install-recommends shfmt \
 && rm -rf /var/lib/apt/lists/* \
 && shfmt --version
USER ${USERNAME}

# ---- Playwright + Chromium --------------------------------------------------
# Browsers live in a shared dev-owned dir that every binding (Node, .NET, Python) reads through
# PLAYWRIGHT_BROWSERS_PATH. A binding of the same version (e.g. Microsoft.Playwright 1.66.1) reuses
# this Chromium; other versions download their own build here at runtime, lost on exit.
ARG PLAYWRIGHT_VERSION=1.66.1
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright
USER root
RUN install -d -o "${USERNAME}" -g "${USERNAME}" "$PLAYWRIGHT_BROWSERS_PATH"
USER ${USERNAME}
RUN npm install -g --no-fund --no-audit "playwright@${PLAYWRIGHT_VERSION}" \
 && playwright install chromium \
 && npm cache clean --force
# Chromium's shared libraries and fonts come from apt, so install-deps needs root.
USER root
RUN "/home/${USERNAME}/.npm-global/bin/playwright" install-deps chromium \
 && rm -rf /var/lib/apt/lists/*
USER ${USERNAME}
RUN playwright screenshot --browser chromium 'data:text/html,<p>ok</p>' /tmp/playwright-check.png \
 && rm /tmp/playwright-check.png

# ---- MCP servers ------------------------------------------------------------
# Baked in (not npx/uvx at session start) so they start fast and survive container exit. Claude
# loads them through the plugins in /opt/claude-box/plugins; Microsoft Learn is a remote server
# configured in managed-settings.json. Placed after LEAN so bumping a version doesn't rebuild it.
ARG TERRAFORM_MCP_VERSION=1.4.1
USER root
RUN tmp="$(mktemp -d)" \
 && base="https://releases.hashicorp.com/terraform-mcp-server/${TERRAFORM_MCP_VERSION}" \
 && zip="terraform-mcp-server_${TERRAFORM_MCP_VERSION}_linux_$(dpkg --print-architecture).zip" \
 && curl -fsSL "${base}/${zip}" -o "${tmp}/${zip}" \
 && curl -fsSL "${base}/terraform-mcp-server_${TERRAFORM_MCP_VERSION}_SHA256SUMS" -o "${tmp}/SHA256SUMS" \
 && (cd "$tmp" && grep " ${zip}\$" SHA256SUMS | sha256sum -c -) \
 && unzip -q "${tmp}/${zip}" terraform-mcp-server -d /usr/local/bin \
 && chmod 0755 /usr/local/bin/terraform-mcp-server \
 && rm -rf "$tmp" \
 && terraform-mcp-server --version
USER ${USERNAME}

ARG ALPACA_MCP_VERSION=2.4.1
RUN uv tool install "alpaca-mcp-server==${ALPACA_MCP_VERSION}" \
 && uv cache clean \
 && alpaca-mcp-server --version

# Massive (formerly Polygon.io) isn't on PyPI, so install from a git tag. v0.10.0 doesn't cap its
# `mcp` dependency, and mcp 2.x removed the FastMCP API it imports, hence the `mcp<2` pin.
ARG MASSIVE_MCP_VERSION=v0.10.0
RUN uv tool install "mcp_massive @ git+https://github.com/massive-com/mcp_massive@${MASSIVE_MCP_VERSION}" \
      --with "mcp<2" \
 && uv cache clean \
 && mcp_massive --help > /dev/null

# ---- Security scanners and API testing --------------------------------------
# gitleaks (secret scanner). Release assets call amd64 "x64".
ARG GITLEAKS_VERSION=8.30.1
USER root
RUN tmp="$(mktemp -d)" \
 && case "$(dpkg --print-architecture)" in amd64) arch=x64 ;; *) arch="$(dpkg --print-architecture)" ;; esac \
 && base="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}" \
 && tgz="gitleaks_${GITLEAKS_VERSION}_linux_${arch}.tar.gz" \
 && curl -fsSL "${base}/${tgz}" -o "${tmp}/${tgz}" \
 && curl -fsSL "${base}/gitleaks_${GITLEAKS_VERSION}_checksums.txt" -o "${tmp}/checksums.txt" \
 && (cd "$tmp" && grep " ${tgz}\$" checksums.txt | sha256sum -c -) \
 && tar -xzf "${tmp}/${tgz}" -C "$tmp" gitleaks \
 && install -m 0755 "${tmp}/gitleaks" /usr/local/bin/gitleaks \
 && rm -rf "$tmp" \
 && gitleaks version

# osv-scanner (known vulnerabilities in dependencies, looked up on osv.dev).
ARG OSV_SCANNER_VERSION=2.8.1
RUN tmp="$(mktemp -d)" \
 && base="https://github.com/google/osv-scanner/releases/download/v${OSV_SCANNER_VERSION}" \
 && bin="osv-scanner_linux_$(dpkg --print-architecture)" \
 && curl -fsSL "${base}/${bin}" -o "${tmp}/${bin}" \
 && curl -fsSL "${base}/osv-scanner_SHA256SUMS" -o "${tmp}/SHA256SUMS" \
 && (cd "$tmp" && grep " ${bin}\$" SHA256SUMS | sha256sum -c -) \
 && install -m 0755 "${tmp}/${bin}" /usr/local/bin/osv-scanner \
 && rm -rf "$tmp" \
 && osv-scanner --version
USER ${USERNAME}

# semgrep (static analysis), with usage metrics and update checks off. `--config auto` refuses to
# run without metrics; name a ruleset instead, e.g. `--config p/csharp`.
ARG SEMGREP_VERSION=1.190.0
ENV SEMGREP_SEND_METRICS=off \
    SEMGREP_ENABLE_VERSION_CHECK=0
RUN uv tool install "semgrep==${SEMGREP_VERSION}" \
 && uv cache clean \
 && semgrep --version

# schemathesis (property-based API tests from an OpenAPI or GraphQL schema).
ARG SCHEMATHESIS_VERSION=4.36.5
RUN uv tool install "schemathesis==${SCHEMATHESIS_VERSION}" \
 && uv cache clean \
 && schemathesis --version

# ---- Volume mount points ----------------------------------------------------
# A new named volume copies its mount point's ownership from the image, so these must exist and
# be dev-owned. Created after the cache cleanups above: `dotnet nuget locals all --clear` deletes
# ~/.nuget/packages. The entrypoint repairs volumes created by older images.
RUN mkdir -p ~/.claude ~/.lean ~/.nuget/packages ~/.cache/uv ~/.cache/pre-commit ~/.cache/terraform \
      ~/.npm

# ---- Claude Code (native installer) -----------------------------------------
# Kept last so `claude-box --update` (which changes CLAUDE_CACHEBUST) only rebuilds this layer.
ARG CLAUDE_CACHEBUST=0
RUN echo "claude cachebust: ${CLAUDE_CACHEBUST}" \
 && curl -fsSL https://claude.ai/install.sh | bash \
 && claude --version

# Scripts and Claude's environment guide go last so editing them is a fast rebuild.
USER root
COPY rootfs/ /
RUN chmod 0755 /usr/local/bin/docker-entrypoint.sh /usr/local/bin/claude-box-info \
      /usr/local/bin/claude-box-notify /usr/local/bin/lean-local \
 && chmod 0644 /etc/claude-code/CLAUDE.md /etc/claude-code/managed-settings.json \
 && chmod -R a+rX /opt/claude-box

# The entrypoint runs as root to wire up Docker access, then drops to ${USERNAME} via gosu.
WORKDIR /workspace
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/docker-entrypoint.sh"]
CMD ["claude"]
