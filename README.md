# claude-box

A Docker image plus a launcher script for running the Claude Code CLI against any project
directory. The image includes:

| Area | What's included |
| --- | --- |
| Claude Code | Native install, with config and auth stored in a volume. A short `/etc/claude-code/CLAUDE.md` lists the tools; per-toolchain detail lives in on-demand skills, and `managed-settings.json` pre-approves common build/test/search commands. |
| .NET | SDKs 8.0, 9.0, 10.0 and 11.0 side by side, plus `dotnet-ef` |
| Python | `uv`/`uvx` with uv-managed Python 3.11–3.14, `ruff`, `pre-commit`. System `python3` stays untouched. |
| LEAN | QuantConnect `lean` CLI, plus the LEAN engine built from source in `/opt/lean` with a Python 3.11 env and `lean-local` for backtests without Docker |
| Containers | Docker CLI, buildx, compose, and a full engine for docker-in-docker mode |
| Browser automation | Playwright CLI with Chromium and its system libraries, in a shared `PLAYWRIGHT_BROWSERS_PATH` that .NET and Python bindings of the same version reuse |
| Security and API testing | `gitleaks` (secrets), `osv-scanner` (vulnerable dependencies), `semgrep` (static analysis, metrics off), `schemathesis` (API tests from an OpenAPI/GraphQL schema) |
| MCP servers | Microsoft Learn and FRED (remote), Terraform registry docs, and Alpaca (paper only) and Massive market data when you forward their keys. See [MCP servers](#mcp-servers). |
| General | git, git-lfs, gh, terraform, tflint (+ azurerm ruleset), terraform-docs, node 24 LTS/npm/npx, ripgrep, fd, fzf, jq, yq, bat, shellcheck, shfmt, hadolint, actionlint, bubblewrap, sqlite3, gcc/make/cmake, network/debug tools |

## Install

```bash
cd ~/dev/claude
./claude-box --build                       # first build takes a while
ln -s "$PWD/claude-box" ~/.local/bin/claude-box
```

The build bakes your host UID/GID into the `dev` user, so files Claude creates in your project
are owned by you.

## Use

```bash
cd ~/dev/some-project
claude-box                                   # interactive Claude Code (no Docker access)
claude-box --docker                          # ...with access to the host's Docker
claude-box --dangerously-skip-permissions    # no permission prompts
claude-box -p "explain the build"            # print/headless mode
claude-box --shell                           # bash in the same environment
claude-box --exec dotnet test                # run a single command
claude-box --port 5000:5000                  # publish a port (e.g. an ASP.NET app)
claude-box --help
```

On first run, log in from inside Claude Code (`/login`). The login is stored in the
`claude-box-claude` volume. You can also export `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN`
(from `claude setup-token`) on the host, and the launcher forwards it. `GH_TOKEN`/`GITHUB_TOKEN`,
`~/.gitconfig` (read-only), your SSH agent and `~/.claude/CLAUDE.md` (read-only) are forwarded too,
as are `ALPACA_API_KEY`, `ALPACA_SECRET_KEY`, `ALPACA_TOOLSETS` and `MASSIVE_API_KEY` when set (see
[MCP servers](#mcp-servers)), and `NTFY_URL` (see [Notifications](#notifications)).

## Docker inside the box

Docker access is **off by default**. Turn it on per run with a flag, or permanently with
`CLAUDE_BOX_DOCKER_MODE=dood` (or `dind`) in `~/.config/claude-box/config`.

| Mode | Flag | How it works | Trade-offs |
| --- | --- | --- | --- |
| `none` | default (`--no-docker`) | No socket, no daemon. The `docker` CLI is installed but can't connect. | Most isolated. LEAN backtests still work through `lean-local`. |
| `dood` | `--docker` | Mounts the host's `/var/run/docker.sock` | Fast, shares the host image cache. Containers run on the host. Bind mounts only work for paths under the workspace, which is why it's mounted at the same path. Reach published ports via `host.docker.internal`. |
| `dind` | `--dind` | Starts a private `dockerd` in a `--privileged` container. The image cache lives in the `claude-box-docker` volume. | Isolated from your host containers, and `localhost` works. Needs privileged mode and its own image cache, so expect a big first pull of `quantconnect/lean`. |

> **Security note:** With Docker off, Claude can only reach your project directory and the
> mounted volumes. Neither Docker mode is a security boundary: access to the host socket is
> effectively root on the host, and `--privileged` is close to that.

## MCP servers

Five MCP servers come with the image, so you don't need to run `claude mcp add` for them:

| Server | What it gives Claude | How it's provided |
| --- | --- | --- |
| `microsoft-learn` | Current .NET, C# and Azure docs from Microsoft Learn. Free, no account. | Remote server listed under `managedMcpServers` in `managed-settings.json` |
| `terraform` | HashiCorp's Terraform MCP server, limited to the public registry (`--toolsets=registry`), for exact provider docs such as `azurerm`. Read-only, no token. | Pinned binary in `/usr/local/bin`, loaded by the `terraform-registry` plugin |
| `alpaca` | Your Alpaca **paper** account: positions, orders, market data, news | Pinned `uv tool`, loaded by the `alpaca-paper` plugin only when both keys are forwarded |
| `fred` | St. Louis Fed economic data: 800k+ series (rates, yield curve, CPI, employment), plus charts and CSV/JSON download links. Free. | Remote server listed under `managedMcpServers`; you sign in once with OAuth |
| `massive` | Massive (formerly Polygon.io) market data: bars, fundamentals, news, dividends, splits, filings, Treasury yields | Pinned `uv tool` from the git tag, loaded by the `massive-market-data` plugin only when `MASSIVE_API_KEY` is forwarded |

Microsoft Learn, Terraform, FRED and Massive tools are pre-approved because they're read-only. Alpaca tools
still ask before each call, because the server can place and cancel orders.

### Alpaca (paper keys only)

Create **paper** keys in the Alpaca dashboard, then export them on the host, either in your shell
or in `~/.config/claude-box/config`:

```bash
export ALPACA_API_KEY=PK...           # paper key
export ALPACA_SECRET_KEY=...          # paper secret
# export ALPACA_TOOLSETS=account,trading,assets,stock-data   # optional; see below
```

- The launcher forwards these variables. The entrypoint loads the `alpaca-paper` plugin only when
  both keys are set, so without them there's no failing server in `/mcp`.
- The plugin hard-sets `ALPACA_PAPER_TRADE=true`, so the server always talks to the paper API.
  Live keys won't authenticate there.
- `ALPACA_TOOLSETS` defaults to `account,trading,assets,stock-data,news,corporate-actions`. The
  `trading` toolset is needed to read orders and positions, and it also contains the order tools.
  Other toolsets: `watchlists`, `crypto-data`, `options-data`, `fixed-income-data`.
- The keys are ordinary environment variables in the container, so Bash commands Claude runs can
  read them. That's one more reason to use paper keys only.

### FRED (one-time sign-in)

FRED needs a free **FRED MCP Connector** account. That's separate from a regular FRED account, so
choose "Sign up" the first time. No API key is needed.

1. In Claude Code, run `/mcp`, select `fred` and choose to authenticate. Or, from a shell in the
   box, run `claude mcp login fred --no-browser`.
2. Open the printed URL in your browser and sign in.
3. The browser then tries to load a `localhost` callback, which can't reach the container, so it
   shows a connection error. Copy the full URL from the address bar and paste it at Claude Code's
   prompt.

The token is stored in the `claude-box-claude` volume and refreshes by itself, so you only sign in
once.

### Massive

Sign up for the free **Stocks Basic** plan at massive.com, then export the key on the host, for
example in `~/.profile`:

```bash
export MASSIVE_API_KEY=...
```

- The free plan allows 5 calls a minute and covers end-of-day data only, with 2 years of history.
  That's enough for research but not for downloading backtest data.
- The `mcp_massive` v0.10.0 install pins `mcp<2`. That release doesn't cap its dependency on the
  MCP SDK, and SDK 2.x removed an API it uses. Check whether the pin is still needed when you bump
  `MASSIVE_MCP_VERSION`.

### Managing the built-in servers

- Turn one off for yourself in `/mcp`. You can't `claude mcp remove` the managed `microsoft-learn`
  and `fred` servers, but disabling them in `/mcp` sticks.
- Servers you add with `claude mcp add` still work alongside these and live in the
  `claude-box-claude` volume.
- To bump a server version, rebuild with `--build-arg TERRAFORM_MCP_VERSION=<x.y.z>`,
  `ALPACA_MCP_VERSION=<x.y.z>` or `MASSIVE_MCP_VERSION=<git tag>`, or change the defaults in the
  `Dockerfile`. These
  layers come after the LEAN build, so a bump doesn't rebuild LEAN.

## Notifications

Claude can send push notifications through [ntfy](https://ntfy.sh). Export your topic URL on the
host, for example in `~/.config/claude-box/config`:

```bash
export NTFY_URL=https://ntfy.sh/<your-topic>
```

Then ask for it ("notify me when the backtest finishes"), or run it yourself in the box:

```bash
claude-box-notify -t "Backtest" -p high "Finished"
```

Claude Code also notifies you by itself when a permission prompt has waited about six seconds without
you typing. This is a `Notification` hook in `managed-settings.json`. The message is generic and
doesn't include the command or project, and nothing is sent when `NTFY_URL` is unset.

- Anyone who knows the topic can read and post to it, so use a long random name and keep it out of
  the repo. The URL is only passed at run time and isn't stored in the image.
- The command is pre-approved, so Claude can notify you while you're away from the keyboard.
- Like the API keys, `NTFY_URL` is an ordinary environment variable that Bash commands in the box
  can read.

## LEAN quick start

```bash
mkdir -p ~/dev/lean && cd ~/dev/lean
claude-box --shell
lean login                     # you run this; credentials are stored in the claude-box-lean volume
lean init
lean create-project "My Algo" --language python
lean-local backtest "My Algo"  # built-in engine, no Docker needed
exit
claude-box                     # now let Claude work on the algorithm
```

To use the official engine image instead, start with `claude-box --docker` and run
`lean backtest "My Algo"`. The first run pulls `quantconnect/lean`, which is large.

### Without Docker: `lean-local`

The image contains the LEAN engine, built from source at image build time. `lean-local` runs
backtests on it directly, so it works in the default no-Docker mode:

```bash
lean-local backtest "My Algo"              # lean CLI project (Python or C#) in a lean.json workspace
lean-local backtest algo.py --data ./data  # single file; without a workspace, uses LEAN's sample data
lean-local info                            # engine commit, framework, Python packages
```

- Results go to `<project>/backtests/<timestamp>/`, the same as `lean backtest`.
- Python runs on `/opt/lean/venv`: Python 3.11 with numpy, pandas, scipy, scikit-learn,
  statsmodels and matplotlib, at the versions LEAN's foundation image pins.
- Build args:
  - `LEAN_REF`: full commit SHA, tag or branch. The default is a pinned commit so rebuilds are
    reproducible.
  - `LEAN_CACHEBUST`: change it to re-fetch a branch `LEAN_REF` (see below)
  - `LEAN_PY_PACKAGES`: more packages, pinned from LEAN's foundation file when listed there
- Compared with Docker-based `lean backtest`, you get fewer Python packages, no research
  notebooks and no automatic data downloads.
- The LEAN source in `/opt/lean/src` stays in the image so Claude can look up APIs and example
  algorithms.
- To move to a newer LEAN, rebuild with a new commit:
  `claude-box --build --build-arg LEAN_REF=<sha>` (or change the default in the `Dockerfile`).
  To follow a branch instead, pass
  `--build-arg LEAN_REF=master --build-arg LEAN_CACHEBUST=$(date +%s)`. The branch is fetched
  again only when `LEAN_CACHEBUST` changes.

## Persistence

Named volumes: `claude-box-claude` (Claude config, auth, history), `claude-box-lean`,
`claude-box-nuget`, `claude-box-uv-cache`, `claude-box-npm-cache` (npx / MCP servers),
`claude-box-pre-commit`, `claude-box-terraform-cache` (Terraform providers), and
`claude-box-docker` (dind only). Everything else in the container is thrown away on exit. To make a
tool permanent, add it to the `Dockerfile`.

Reset everything: `docker volume rm claude-box-claude claude-box-lean claude-box-nuget claude-box-uv-cache claude-box-npm-cache claude-box-pre-commit claude-box-terraform-cache claude-box-docker`

## Updating

- `claude-box --update` rebuilds only the Claude Code layer. Auto-update is disabled in the
  container because updates would be lost on exit.
- `claude-box --build --pull --no-cache` does a full refresh: OS packages, .NET patches, uv, node.

## Customizing

- Build args (pass after `--build`, e.g. `claude-box --build --build-arg NODE_MAJOR=22`):
  `DOTNET_CHANNELS` (default `"8.0 9.0 10.0 11.0"`), `PYTHON_VERSIONS`, `NODE_MAJOR`, `UV_VERSION`
  and `YQ_VERSION` (both pinned; pass `latest` to float), `TERRAFORM_VERSION`, `TFLINT_VERSION`,
  `TFLINT_AZURERM_VERSION`, `TERRAFORM_DOCS_VERSION`, `HADOLINT_VERSION`, `ACTIONLINT_VERSION`,
  `PLAYWRIGHT_VERSION`, `TERRAFORM_MCP_VERSION`, `ALPACA_MCP_VERSION`, `MASSIVE_MCP_VERSION`,
  `GITLEAKS_VERSION`, `OSV_SCANNER_VERSION`, `SEMGREP_VERSION` and `SCHEMATHESIS_VERSION` (pinned).
- Per-user launcher config lives in `~/.config/claude-box/config`. It's sourced as bash:

  ```bash
  # e.g. make Windows screenshots visible to Claude at the same path
  EXTRA_DOCKER_ARGS+=(-v /mnt/c/Users/me/Pictures/Screenshots:/mnt/c/Users/me/Pictures/Screenshots:ro)
  # CLAUDE_BOX_DOCKER_MODE=dind
  # CLAUDE_BOX_SHARE_CLAUDE_MD=0
  ```
- To change what Claude is told about the environment, edit `rootfs/etc/claude-code/CLAUDE.md` and
  rebuild. Claude Code loads it as managed policy memory in every session, and a project's own
  `CLAUDE.md` adds to it. Keep it short: it costs context in every session.
- Toolchain detail (.NET, Python/uv, LEAN, Docker) lives in skills under
  `rootfs/opt/claude-box/skills/`. Claude loads one only when a task needs it. The entrypoint
  symlinks them into `~/.claude/skills/` on each start; a real directory of the same name there
  takes precedence.
- `rootfs/etc/claude-code/managed-settings.json` pre-approves common build, test, format and
  backtest commands, plus `jq`, `shellcheck` and the read-only MCP servers. It also lists the
  `microsoft-learn` and `fred` servers under `managedMcpServers` and raises the Bash timeout (default 10 min,
  max 30 min) for long builds and backtests. Read-only git commands need no rule, because Claude
  Code approves those by itself after checking their flags. Managed settings take priority over
  user and project settings. Don't add prefix rules for tools whose flags can write files or run
  other commands, such as `git branch -D`, `fd -x` or `rg --pre`.

## Layout

```
Dockerfile
claude-box                               # host launcher
rootfs/etc/claude-code/CLAUDE.md         # short tool guide Claude always loads in the container
rootfs/etc/claude-code/managed-settings.json  # pre-approved commands, Bash timeouts, permission notification hook
rootfs/opt/claude-box/skills/            # on-demand skills: dotnet, python, lean, docker
rootfs/opt/claude-box/plugins/           # plugins that load the stdio MCP servers (terraform, alpaca, massive)
rootfs/usr/local/bin/docker-entrypoint.sh  # volume ownership, MCP plugin dirs, docker socket group / dind startup, drops to `dev`
rootfs/usr/local/bin/claude-box-info     # prints the installed toolchain
rootfs/usr/local/bin/claude-box-notify   # sends a push notification to $NTFY_URL
```
