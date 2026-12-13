---
name: claude-box-lean
description: QuantConnect LEAN in the claude-box container (lean CLI, lean-local backtests without Docker, engine source for API lookups, Python 3.11 env, data). Use for any LEAN / QuantConnect algorithm, backtest or API question.
---

# QuantConnect LEAN in claude-box

- `lean` (the QuantConnect LEAN CLI) is installed. Its credentials and config live in `~/.lean`
  (persisted). Most commands, including `lean init`, need `lean login`. **The user must run that
  themselves.** Never ask for, echo or store QuantConnect credentials or API tokens.
- Typical flow from a LEAN workspace (the folder with `lean.json`):
  - `lean create-project "My Algo" --language python` (or `csharp`)
  - `lean backtest "My Algo"` runs the engine in the `quantconnect/lean` Docker image, so it
    needs `dood` or `dind` mode. The first pull is many GB. In the default `none` mode, use
    `lean-local backtest` instead.
  - `lean research "My Algo"` starts Jupyter in Docker.
- Python algorithms run on LEAN's embedded **Python 3.11**. Write 3.11-compatible code, and use
  `uv venv --python 3.11` for any local environment. For editor and type stubs, use
  `uv add --dev quantconnect-stubs`.
- C# algorithms build with `dotnet build`. The generated `.csproj` references the
  `QuantConnect.Lean` NuGet package.

## Local engine without Docker: `lean-local`

The LEAN engine is prebuilt in this image, so backtests work in the default `none` mode.
**Use `lean-local` for local backtests unless Docker is enabled and the user asks for
`lean backtest`.**

- `lean-local backtest "My Algo"` takes a lean CLI project dir (`main.py`, or `*.cs` plus
  `config.json`). Data comes from the enclosing `lean.json` workspace's `data/`, and results go
  to `<project>/backtests/<timestamp>/` (`*-summary.json`, `log.txt`, `*-order-events.json`).
- `lean-local backtest path/to/algo.py` (or `.cs`) runs a single file. Without a workspace it
  uses LEAN's bundled sample data (`/opt/lean/src/Data`: SPY, EURUSD, BTCUSD and similar, mostly
  around Oct 2013).
- Options: `--data DIR`, `--output DIR`, `--type-name Class`. Raw launcher flags go after `--`.
  `lean-local info` shows the engine commit, framework and Python packages.
- Backtests can take several minutes. Run long ones with `run_in_background` or a generous Bash
  timeout instead of retrying.
- Python algos run on `/opt/lean/venv` (Python 3.11 with numpy, pandas, scipy, scikit-learn,
  statsmodels and matplotlib, pinned to LEAN's versions). For other packages (for example torch,
  TA-Lib or arch), run `uv pip install --python /opt/lean/venv/bin/python <pkg>`. That lasts only
  for this session, so tell the user to add it to `LEAN_PY_PACKAGES` in the Dockerfile.
- C# algos are compiled against the engine's own assemblies in `/opt/lean/bin`. No NuGet package
  is needed.
- **LEAN source is at `/opt/lean/src`.** Grep it for API questions, for example
  `Algorithm/QCAlgorithm*.cs`, `Indicators/`, `Common/Orders/`, and hundreds of example
  algorithms in `Algorithm.Python/` and `Algorithm.CSharp/`. Prefer it over guessing at API
  names.
- Differences from `lean backtest` (Docker): fewer Python packages than QuantConnect's foundation
  image, no `lean research` notebooks, and no automatic data downloads. Use `lean data download`
  (requires login) or put data in the workspace's `data/` yourself.
