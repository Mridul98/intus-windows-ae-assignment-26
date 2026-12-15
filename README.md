# intus-windows-ae-assignment-26


# How to run the project

## Requirements

- Python 3.9 or newer on your PATH.
- Internet access for the first install (packages come from PyPI).

Nothing else is needed. The database is a local DuckDB file that dbt creates.

## Quick start

macOS, Linux, and Windows (Git Bash or WSL):

```bash
./run.sh all     # install, build, test, validate
./run.sh app     # start the dashboard
```

Windows PowerShell:

```powershell
.\run.ps1 all
.\run.ps1 app
```

If PowerShell blocks the script, run `Set-ExecutionPolicy -Scope Process Bypass` once in that window and try again.

Then open http://127.0.0.1:8501.

## Script commands

| Command | What it does |
|---|---|
| `setup` | Creates `.venv` and installs `requirements.txt` |
| `build` | `dbt seed`, `dbt run`, `dbt test` |
| `validate` | `dbt parse` and `mf validate-configs` (checks the semantic layer) |
| `app` | Starts the Streamlit dashboard |
| `all` | `setup`, `build`, `validate` (does not start the app) |

Expected results after `all`: 4 seeds loaded, 8 models built, 25 tests passed, and `mf validate-configs` reporting 0 errors.

## Running the steps by hand

Use the virtual environment's executables. On macOS and Linux they are in `.venv/bin/`, on Windows in `.venv\Scripts\`.

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt

.venv/bin/dbt seed
.venv/bin/dbt run
.venv/bin/dbt test
.venv/bin/dbt docs generate     # optional: builds the lineage site
.venv/bin/streamlit run app/streamlit_app.py
```

Run all dbt commands from the project root, because `profiles.yml` and `dbt_project.yml` are there.

## Querying the semantic layer

Run `dbt parse` after any YAML change, then:

```bash
.venv/bin/mf list metrics
.venv/bin/mf query --metrics stale_pipeline_amount,stale_pipeline_rate --group-by opportunity__team_lead
.venv/bin/mf query --metrics follow_up_pipeline_amount --group-by opportunity__owner_name
.venv/bin/mf query --metrics stale_pipeline_rate --group-by opportunity__team_lead --explain   # show the SQL
```

Dimension names are the entity name, two underscores, then the dimension: `opportunity__team_lead`.

## Changing the reporting date

Stale, overdue and recent follow-up are all measured against a reporting date. The default is 2026-08-21, set in `dbt_project.yml` under `vars`. To try another date without editing the file:

```bash
.venv/bin/dbt run --vars '{reporting_date: "2026-09-01"}'
.venv/bin/dbt test --vars '{reporting_date: "2026-09-01"}'
```

The dashboard reads the date from `dbt_project.yml`, so edit the file if you want the page and the tables to agree. Restart the app after the change.

## Project layout

| Path | Contents |
|---|---|
| `seeds/` | The four source CSVs |
| `models/staging`, `intermediate`, `marts` | dbt models, YAML docs and tests |
| `models/marts/_semantic_models.yml` | Semantic model and metrics |
| `models/marts/_exposures.yml` | Dashboard exposure |
| `macros/` | Reusable business-rule macros |
| `tests/` | Singular and generic tests |
| `app/streamlit_app.py` | The dashboard |
| `.streamlit/config.toml` | Fixed host and port for the dashboard |
| `SUMMARY.md` | Design, assumptions, lineage, validation |

## Troubleshooting

| Problem | Fix |
|---|---|
| `Could not set lock on file ... sales_pipeline.duckdb` | Another process has the database open. Stop the dashboard (or any open DuckDB session) and rerun the dbt command. |
| `Port 8501 is already in use` | Another dashboard is running. Close it, or start this one elsewhere: `STREAMLIT_SERVER_PORT=8502 ./run.sh app`. |
| `No .venv found` | Run `./run.sh setup` first. |
| `Python 3.9 or newer is required` | Install Python and make sure `python3`, `python` or `py` is on your PATH. |
| SSL certificate errors during install | Usually a company proxy or certificate. Ask IT (IT@optimizely.com) rather than disabling certificate checks. |
| Metric query says a dimension does not exist | Check the `opportunity__` prefix, and run `dbt parse` after editing YAML. |

## Notes

- `run.sh` is tested on macOS from a clean copy of the project. `run.ps1` follows the same steps for native Windows, but has not been run, because no PowerShell was available here.
- Everything stays on your machine. The dashboard listens on 127.0.0.1 only.
- To start over, delete `.venv`, `target`, `logs` and `sales_pipeline.duckdb`, then run `./run.sh all`.
