---
name: claude-box-python
description: How to install packages and run Python in the claude-box container with uv (never pip). Use before creating a Python project, adding dependencies, running scripts or tests, or picking a Python version.
---

# Python in claude-box: use uv, never pip

`pip`/`pip3` are not the way to install anything here. The system `python3` (3.12) has no pip and
is externally managed (PEP 668), so leave it alone. Don't install `python3-pip`.

| Need | Command |
| --- | --- |
| New project | `uv init` then `uv add <pkg>` (`uv add --dev <pkg>` for dev deps) |
| Run code in a project | `uv run python script.py`, `uv run pytest` |
| Install from lockfile/pyproject | `uv sync` |
| Legacy `requirements.txt` | `uv venv && uv pip install -r requirements.txt` |
| One-off script with deps | `uv run --with requests script.py`, or PEP 723 inline metadata + `uv run script.py` |
| Run a CLI tool once | `uvx <tool>` (e.g. `uvx black .`, `uvx --from httpie http ...`) |
| Install a CLI tool | `uv tool install <tool>` (lost on exit; prefer `uvx`) |
| Pick a Python version | `uv run --python 3.11 ...`, `uv venv --python 3.13`, `uv python pin 3.12` |

Installed uv Pythons: 3.11, 3.12, 3.13, 3.14 (`uv python list --only-installed`).
Preinstalled: `ruff` (lint + format), `pre-commit`. The uv cache persists across runs.
