# claude-box container environment

You are in **claude-box**, a disposable Ubuntu 24.04 dev container, as user `dev` (passwordless
`sudo`). The project is bind-mounted from the host at the **same absolute path**.
`claude-box-info` prints exact tool versions.

## What persists

- Persists: the workspace (`$PWD`), `~/.claude`, `~/.lean`, `~/.nuget/packages`, `~/.cache/uv`,
  `~/.npm` (npx cache), `~/.cache/pre-commit`, `~/.cache/terraform`.
- Everything else is lost on exit, including `apt-get install`s, `/tmp` and global npm/dotnet tools
  added at runtime. If a tool is needed permanently, tell the user to add it to the claude-box
  `Dockerfile`. A runtime install isn't a fix.

## Hard rules

- **Python: use `uv`, never pip.** System `python3` is externally managed and has no pip. Don't
  install `python3-pip`. Load the `claude-box-python` skill for the uv command cheat sheet.
- **Docker is off unless `$CLAUDE_BOX_DOCKER_MODE` is `dood` or `dind`.** In `none` mode, don't work
  around it. Load the `claude-box-docker` skill before running any `docker` command.
- **QuantConnect credentials:** the user runs `lean login` themselves. Never ask for, echo or
  store QuantConnect credentials or API tokens.
- **API keys:** never echo, print or store `ALPACA_API_KEY`, `ALPACA_SECRET_KEY` or `MASSIVE_API_KEY`.
  The `alpaca` MCP server is paper-only; confirm with the user before placing, replacing or
  cancelling orders.
- **Azure:** there are no Azure credentials here, by design. Don't ask for any or try to sign in.
  Check Terraform with `terraform init -backend=false`, `terraform validate` and `tflint`; for
  `plan`, ask the user to run it and paste the output.

## Notifications

`claude-box-notify [-t TITLE] [-p PRIORITY] MESSAGE` pushes to the user's phone through ntfy when
`NTFY_URL` is set. Use it when the user asks to be notified. Never echo, print or store `NTFY_URL`,
and keep secrets, code and personal details out of messages: they go through a third-party service.

## MCP servers (built in)

- `microsoft-learn`: current .NET, C# and Azure docs. Check APIs here instead of relying on memory.
- `terraform`: Terraform public registry docs (providers such as `azurerm`, modules).
- `alpaca`: the user's Alpaca **paper** account (positions, orders, market data). It's only loaded
  when the user forwarded paper keys.
- `fred`: St. Louis Fed economic data (rates, yield curve, inflation, employment). The user signs
  in once through `/mcp`.
- `massive`: Massive (formerly Polygon.io) market data, only loaded when `MASSIVE_API_KEY` is set.
  The free plan is 5 calls/min, end-of-day only, 2 years of history: batch requests, and don't use
  it to download backtest data.

## Toolchains (load the skill when the task touches it)

| Area | Skill | One-liner |
| --- | --- | --- |
| .NET | `claude-box-dotnet` | SDKs 8–11 side by side; match the repo's TFM, else `net10.0` |
| Python | `claude-box-python` | uv-managed 3.11–3.14; `ruff`, `pre-commit` preinstalled |
| LEAN | `claude-box-lean` | `lean-local backtest` works without Docker; engine source at `/opt/lean/src` |
| Docker | `claude-box-docker` | mode rules for `dood` / `dind` |

Terraform: `terraform` (providers cached in `~/.cache/terraform`), `terraform-docs`, `tflint`
(azurerm ruleset preinstalled; enable it in `.tflint.hcl` with `plugin "azurerm" { enabled = true }`).

Playwright: the `playwright` CLI, with Chromium and its system libraries, in
`$PLAYWRIGHT_BROWSERS_PATH`. Pin `Microsoft.Playwright` / `@playwright/test` to `playwright --version`
to reuse it. Other versions download their own browser at runtime, lost on exit. Don't run
`install-deps` or `--with-deps`.

Security and API testing: `gitleaks` (secrets; pass `--redact` so they aren't printed), `osv-scanner`
(vulnerable dependencies), `semgrep` (metrics are off, so `--config auto` fails; name a ruleset such
as `--config p/csharp`), `schemathesis` (API tests from an OpenAPI/GraphQL schema; it sends many
requests, including writes, so only target local or test APIs). Pre-approved only in these exact forms,
run from the repo root: `gitleaks dir --redact`, `gitleaks git --redact`, `osv-scanner scan source -r .`,
`semgrep scan --config p/<default|security-audit|csharp|python|dockerfile|terraform>` and
`schemathesis run http://localhost:<port>/<path>.json`.

Other tools on PATH: `rg`, `fd`, `fzf`, `tree`, `bat`, `jq`, `yq` (mikefarah v4), `sqlite3`, `git`,
`git-lfs`, `gh`, `node`/`npm`/`npx`, `gcc`/`make`/`cmake`, `shellcheck`, `shfmt`, `hadolint`,
`actionlint`, `bwrap`, `htop`, `lsof`, `strace`, `ss`, `dig`, `nc`, `curl`.
