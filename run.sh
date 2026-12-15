#!/usr/bin/env bash
# Project runner for macOS, Linux, and Windows (Git Bash or WSL).
# Usage: ./run.sh {setup|lint|build|validate|app|all}
set -euo pipefail

cd "$(dirname "$0")"
VENV=".venv"

usage() {
  cat <<USAGE
Usage: ./run.sh <command>

  setup     create the virtual environment, install requirements.txt and dbt packages
  lint      lint the SQL in models/ and tests/ with SQLFluff (run after build)
  build     dbt seed, dbt run, dbt test
  validate  dbt parse and mf validate-configs (semantic layer)
  app       start the Streamlit dashboard at http://127.0.0.1:8501
  all       setup, build, lint and validate (does not start the app)
USAGE
}

# Find a Python 3.9+ interpreter. 'py -3' is the Windows launcher.
find_python() {
  local candidate
  for candidate in python3 python "py -3"; do
    if $candidate -c 'import sys; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1; then
      echo "$candidate"
      return 0
    fi
  done
  echo "Python 3.9 or newer is required but was not found on PATH." >&2
  return 1
}

# Virtual environment executables live in bin/ on macOS and Linux, Scripts/ on Windows.
venv_bin() {
  if [ -d "$VENV/bin" ]; then echo "$VENV/bin"; else echo "$VENV/Scripts"; fi
}

require_venv() {
  if [ ! -d "$VENV" ]; then
    echo "No $VENV found. Run './run.sh setup' first." >&2
    exit 1
  fi
}

cmd_setup() {
  if [ ! -d "$VENV" ]; then
    local py
    py="$(find_python)"
    echo "Creating virtual environment with: $py"
    $py -m venv "$VENV"
  fi
  local bin
  bin="$(venv_bin)"
  "$bin/python" -m pip install --quiet --upgrade pip
  "$bin/python" -m pip install --quiet -r requirements.txt
  "$bin/dbt" deps
  echo "Setup complete."
}

cmd_lint() {
  require_venv
  local bin
  bin="$(venv_bin)"
  "$bin/sqlfluff" lint models tests
}

cmd_build() {
  require_venv
  local bin
  bin="$(venv_bin)"
  "$bin/dbt" seed
  "$bin/dbt" run
  "$bin/dbt" test
}

cmd_validate() {
  require_venv
  local bin
  bin="$(venv_bin)"
  "$bin/dbt" parse
  "$bin/mf" validate-configs
}

cmd_app() {
  require_venv
  local bin
  bin="$(venv_bin)"
  # Host and port come from .streamlit/config.toml.
  exec "$bin/streamlit" run app/streamlit_app.py
}

case "${1:-}" in
  setup)    cmd_setup ;;
  lint)     cmd_lint ;;
  build)    cmd_build ;;
  validate) cmd_validate ;;
  app)      cmd_app ;;
  all)      cmd_setup; cmd_build; cmd_lint; cmd_validate ;;
  *)        usage; [ -z "${1:-}" ] || exit 1 ;;
esac
