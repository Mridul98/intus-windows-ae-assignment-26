# intus-windows-ae-assignment-26

**Contents**

- [How to run the project](#how-to-run-the-project)
  - [Requirements](#requirements)
  - [Quick start](#quick-start)
  - [Script commands](#script-commands)
  - [Running the steps by hand](#running-the-steps-by-hand)
  - [Querying the semantic layer](#querying-the-semantic-layer)
  - [Changing the reporting date](#changing-the-reporting-date)
  - [Troubleshooting](#troubleshooting)
  - [Notes](#notes)
- [Project reference](#project-reference)
  - [Architecture (medallion)](#architecture-medallion)
  - [Design decisions](#design-decisions)
  - [Project layout](#project-layout)
  - [Lineage](#lineage)
  - [Linting](#linting)
  - [Naming conventions](#naming-conventions)

# How to run the project

## Requirements

- Python 3.9 or newer on your PATH.
- Internet access for the first install (packages come from PyPI).

Nothing else is needed. The database is a local DuckDB file that dbt creates.

## Quick start

macOS, Linux, and Windows (Git Bash or WSL):

```bash
./run.sh all     # install, build, test, lint, validate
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
| `setup` | Creates `.venv`, installs `requirements.txt` and the dbt packages (`dbt deps`) |
| `lint` | Lints the SQL in `models/` and `tests/` with SQLFluff (run after `build`) |
| `build` | `dbt seed`, `dbt run`, `dbt test` |
| `validate` | `dbt parse` and `mf validate-configs` (checks the semantic layer) |
| `app` | Starts the Streamlit dashboard |
| `all` | `setup`, `build`, `lint`, `validate` (does not start the app) |

Expected results after `all`: 4 seeds loaded, 10 models built, 29 tests passed, lint clean, and `mf validate-configs` reporting 0 errors.

## Running the steps by hand

Use the virtual environment's executables. On macOS and Linux they are in `.venv/bin/`, on Windows in `.venv\Scripts\`.

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/dbt deps              # installs dbt_utils from packages.yml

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

- `run.sh` is tested on macOS from a clean copy of the project. `run.ps1` follows the same steps for native Windows but has not been tested.
- Everything stays on your machine. The dashboard listens on 127.0.0.1 only.
- To start over, delete `.venv`, `target`, `logs` and `sales_pipeline.duckdb`, then run `./run.sh all`.

# Project reference

## Architecture (medallion)

The project follows the medallion pattern, with three layers from raw to business-ready. The folders use dbt's usual names (seeds, staging, intermediate, marts), not bronze, silver and gold. This table maps one to the other.

| Medallion layer | Purpose | In this project | Materialized as |
|---|---|---|---|
| Bronze (raw) | Source data exactly as received, no business logic | `seeds/` (`src_*` CSVs) | tables, loaded by `dbt seed` |
| Silver (cleaned and conformed) | Typed, joined data that is still general purpose | `models/staging` (`stg_*`, type casting only) and `models/intermediate` (`int_*`, joins and rollups) | views |
| Gold (business-ready) | Final tables shaped for one use, with the business rules applied | `models/marts` (`fct_sales_pipeline_health`), plus the semantic model and metrics built on it | table |

What each layer does here:

- **Bronze:** the four CSVs are loaded unchanged. Nothing is filtered or renamed.
- **Silver:** `stg_*` models only cast types, one per source. `int_*` models pick the latest stage per opportunity, roll up tasks, join everything together and add the base flags.
- **Gold:** `fct_sales_pipeline_health` has one row per opportunity with the stale and follow-up flags. The semantic model reads only from gold, and the dashboard reads gold through MetricFlow.

Layer rules:

- A layer reads only from the layer directly below it. The one exception is the dashboard's follow-up queue, which reads the gold table directly.
- Business definitions (eligibility, stale, follow-up) are applied as late as possible, so earlier layers can be reused.
- There is one gold model because there is one use case. A new subject would add another `fct_` or `dim_` model in `models/marts`, reading from the same silver models.

## Design decisions

- **Why medallion:** the four sources each need their own cleanup before they can be joined, and the business rules (eligible, stale, follow-up) are the part most likely to change. Layering keeps raw data untouched and separates cleanup from the rules. A rule change then touches only the last two models (`int_opportunity_flags` and the mart).
- **Why this grain:** the question is which opportunities need follow-up, so one row per opportunity fits the queue and every metric, and amounts and counts sum without double counting. Stage history and tasks have many rows per opportunity, so each is reduced to one row before the joins, which stops the joins from multiplying rows.

## Project layout

| Path | Contents |
|---|---|
| `seeds/` | The four source CSVs |
| `models/staging`, `intermediate`, `marts` | dbt models, YAML docs and tests |
| `models/marts/_semantic_models.yml` | Semantic model and metrics |
| `models/marts/_exposures.yml` | Dashboard exposure |
| `packages.yml` | dbt packages (`dbt_utils`) |
| `macros/` | Reusable business-rule macros |
| `.sqlfluff`, `.sqlfluffignore` | Lint settings and excluded paths |
| `tests/` | Singular and generic tests |
| `app/streamlit_app.py` | The dashboard |
| `.streamlit/config.toml` | Fixed host and port for the dashboard |
| `SUMMARY.md` | Design, assumptions, validation, limitations |

## Lineage

Generated from the `parent_map` in `target/manifest.json`. Arrows point from a parent to the node built from it.

```mermaid
flowchart LR
    s1[src_crm_opportunities] --> a1[stg_opportunities]
    s2[src_sales_people] --> a2[stg_sales_people]
    s3[src_opportunity_stage_history] --> a3[stg_stage_history]
    s4[src_crm_tasks] --> a4[stg_tasks]

    a3 --> i1[int_opportunity_latest_stage]
    a4 --> i2[int_opportunity_task_summary]

    a1 --> i3[int_opportunity_enriched]
    a2 --> i3
    i1 --> i3
    i2 --> i3
    i3 --> i4[int_opportunity_flags]

    i4 --> f[fct_sales_pipeline_health]

    f --> sm{{semantic model: sales_pipeline_health}}
    sm --> m1([eligible_active_pipeline_amount])
    sm --> m2([stale_pipeline_amount])
    sm --> m3([stale_opportunity_count])
    sm --> m4([follow_up_pipeline_amount])
    sm --> m5([eligible_opportunity_count])
    sm --> m6([avg_days_in_current_stage])
    m1 --> m7([stale_pipeline_rate])
    m2 --> m7

    f --> e[[exposure: sales_pipeline_follow_up_dashboard]]
    m1 --> e
    m2 --> e
    m3 --> e
    m4 --> e
    m5 --> e
    m6 --> e
    m7 --> e
```

The same lineage as a list:

| Node | Type | Built from |
|---|---|---|
| `src_crm_opportunities` | seed | CSV |
| `src_sales_people` | seed | CSV |
| `src_opportunity_stage_history` | seed | CSV |
| `src_crm_tasks` | seed | CSV |
| `stg_opportunities` | staging | `src_crm_opportunities` |
| `stg_sales_people` | staging | `src_sales_people` |
| `stg_stage_history` | staging | `src_opportunity_stage_history` |
| `stg_tasks` | staging | `src_crm_tasks` |
| `int_opportunity_latest_stage` | intermediate | `stg_stage_history` |
| `int_opportunity_task_summary` | intermediate | `stg_tasks` |
| `int_opportunity_enriched` | intermediate | `stg_opportunities`, `stg_sales_people`, `int_opportunity_latest_stage`, `int_opportunity_task_summary` |
| `int_opportunity_flags` | intermediate | `int_opportunity_enriched` |
| `fct_sales_pipeline_health` | mart | `int_opportunity_flags` |
| `sales_pipeline_health` | semantic model | `fct_sales_pipeline_health` |
| `stale_pipeline_rate` | metric | `stale_pipeline_amount`, `eligible_active_pipeline_amount` |
| other six metrics | metric | `sales_pipeline_health` |
| `sales_pipeline_follow_up_dashboard` | exposure | `fct_sales_pipeline_health` and all seven metrics |

`metricflow_time_spine` has no parents. It is a generated date table that MetricFlow uses for time handling.

## Linting

SQL in `models/` and `tests/` is checked with SQLFluff, using its dbt templater so `ref()`, `var()` and the macros are expanded before the rules run.

```bash
./run.sh lint                          # check
.venv/bin/sqlfluff fix models tests    # apply safe automatic fixes, then review the diff
```

Settings are in `.sqlfluff`: lowercase keywords and functions, 4-space indents, lines up to 120 characters, DuckDB dialect (the SQL the macros render to). Macro files (`macros/`, `tests/generic/`) are not linted, because they are not plain SQL.

Lint notes:
- Table aliases must be explicit (`from opps as o`, not `from opps o`).
- A macro call plus its alias counts as one line, so a long expansion followed by `as column_name` is put on two lines.
- Models use `dbt_utils.star()` instead of `select *`. It reads columns from the database, so run `build` before `lint`. Before the first build, lint passes but sees no columns for those models.

## Naming conventions

All names are `snake_case`. A model's layer and a column's type can be read from its name.

**Models and files**

| Layer | Pattern | Example |
|---|---|---|
| Seed (raw source) | `src_<system>_<entity>` | `src_crm_opportunities` |
| Staging | `stg_<entity>`, one per source, casting only | `stg_tasks` |
| Intermediate | `int_<entity>_<what it computes>` | `int_opportunity_latest_stage` |
| Mart | `fct_<subject>` for facts (`dim_` for dimensions) | `fct_sales_pipeline_health` |
| YAML files | `_<folder or purpose>.yml`, underscore first so they sort to the top | `_marts.yml`, `_semantic_models.yml` |
| Singular tests | `assert_<what must be true>` | `assert_flag_logic_consistent` |

**Columns**

| Kind | Rule | Example |
|---|---|---|
| Keys | `<entity>_id` | `opportunity_id`, `owner_id` |
| Yes/no flags | `is_` or `has_` prefix | `is_stale`, `has_recent_followup` |
| Dates and timestamps | `_date` for dates, `_at` for timestamps | `created_date`, `latest_stage_changed_at` |
| Counts, amounts, durations | `_count`, `_amount`, `days_` prefix | `open_task_count`, `opportunity_amount`, `days_in_current_stage` |

`requires_follow_up` is the one flag without a prefix. It reads as a sentence, and it is the name used in the assignment.

**Semantic layer**

- Metrics are `snake_case` and start with the scope or the measure, for example `stale_pipeline_amount` and `eligible_opportunity_count`.
- Dimensions are queried as `<entity>__<dimension>` (two underscores), for example `opportunity__team_lead`.

**Macros and variables**

- Macros are named for what they return: a condition (`is_overdue_task`), a value (`reporting_date`) or a SQL fragment (`follow_up_reason_sql`).
- Variables in `dbt_project.yml` hold business settings such as `reporting_date` and `stale_after_days`, so thresholds are not typed into models.
