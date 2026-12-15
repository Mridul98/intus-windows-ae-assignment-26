# Sales Pipeline Follow-up: Summary

## Model design and grain

Layers: seeds (`src_*`), staging (`stg_*`, type casting only), intermediate, mart.

- `int_opportunity_latest_stage`: latest stage per opportunity.
- `int_opportunity_task_summary`: open and overdue task counts and latest task activity per opportunity.
- `fct_sales_pipeline_health`: the final mart.

The final grain is one row per opportunity (20 rows). It is enforced by a unique and not-null test on `opportunity_id` and by a test that the row count matches the source.

Business rules live in macros (`macros/`), with thresholds and stage lists as vars in `dbt_project.yml`.

The semantic model and metrics are in `models/marts/_semantic_models.yml`, using the top-level `semantic_models:` and `metrics:` format that dbt-core 1.11.2 reads. The semantic model is `sales_pipeline_health`, with primary entity `opportunity` and default time dimension `created_date`. A `metricflow_time_spine` model is required by the semantic layer.

Metrics:
- `eligible_active_pipeline_amount`
- `stale_pipeline_amount`
- `stale_opportunity_count`
- `stale_pipeline_rate` (ratio of the two amounts above)
- `follow_up_pipeline_amount` (the task-related metric)
- `eligible_opportunity_count` and `avg_days_in_current_stage` (added for the stage chart)

The exposure `sales_pipeline_follow_up_dashboard` is in `models/marts/_exposures.yml`.

The dashboard is a Streamlit app, `app/streamlit_app.py` (screenshot: `app/dashboard_screenshot.png`). The KPIs, team-lead chart and stage chart are MetricFlow queries. The follow-up queue reads the mart directly, because it lists individual opportunities.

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

    a1 --> f[fct_sales_pipeline_health]
    a2 --> f
    i1 --> f
    i2 --> f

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
| `fct_sales_pipeline_health` | mart | `stg_opportunities`, `stg_sales_people`, `int_opportunity_latest_stage`, `int_opportunity_task_summary` |
| `sales_pipeline_health` | semantic model | `fct_sales_pipeline_health` |
| `stale_pipeline_rate` | metric | `stale_pipeline_amount`, `eligible_active_pipeline_amount` |
| other six metrics | metric | `sales_pipeline_health` |
| `sales_pipeline_follow_up_dashboard` | exposure | `fct_sales_pipeline_health` and all seven metrics |

`metricflow_time_spine` has no parents. It is a generated date table that MetricFlow uses for time handling.

## Assumptions

- Reporting date is 2026-08-21, the day after the latest source event. It is the `reporting_date` var. Day counts are calendar-date differences.
- Latest stage is the one with the latest `changed_at`. OPP-020 has two events at the same timestamp, so the higher `stage_event_id` wins (Negotiation).
- Stale: eligible and more than 14 days in the current stage.
- Recent follow-up: latest task activity is 14 days ago or less. Activity is the latest `completed_at`, or the latest task `created_at` when nothing is completed.
- Open task: status is not Completed. Overdue task: open, has a due date, and the due date is before the reporting date.
- Tasks without an opportunity (T025, T026) are ignored.
- Test records, and opportunities whose owner is not in the sales people data (OPP-013, owner E404), stay in the mart but are not eligible.
- OPP-010 has no amount. It counts in opportunity counts and adds nothing to amounts.
- "Discovery" is not a listed stage, so OPP-019 has category `unknown`.
- SDR, Account Executive and Sales Operations roles are not eligible (OPP-008, OPP-009).

## Validation

Environment: dbt-core 1.11.2, dbt-duckdb 1.11.1, MetricFlow 0.214.0, local DuckDB.

| Command | Result |
|---|---|
| `dbt parse` | succeeded |
| `dbt seed` | 4 seeds loaded |
| `dbt run` | 8 models, 0 errors |
| `dbt test` | 25 tests passed, 0 failed |
| `mf validate-configs` | 0 errors, including checks against the database |

The tests cover unique and not-null keys, accepted values for `pipeline_category`, not-null flags, a non-negative days check, flag consistency, and mart row coverage.

KPIs read through MetricFlow match direct SQL on the mart: eligible pipeline $1,070,000, stale pipeline $849,000 (7 deals, 79%).

To rebuild and run:

```bash
.venv/bin/dbt seed && .venv/bin/dbt run && .venv/bin/dbt test
.venv/bin/streamlit run app/streamlit_app.py
```

## Limitations and follow-up

- The starter project was not in the download, so the project was created from scratch. It runs on DuckDB, not a warehouse.
- The SQL uses standard syntax and dbt's cross-database macros but has only been run on DuckDB.
- The app is local only, at http://127.0.0.1:8501 (set in `.streamlit/config.toml`, same as the exposure URL). While it runs it holds the DuckDB file open, so stop it before running `dbt`.
- Suggested follow-up:
  - Use the current date as the reporting date in production.
  - Add a test that every `owner_id` exists in the sales people data. OPP-013 would currently fail it.
  - Decide whether active-stage deals that are not eligible ($487K across 6 deals) should be shown separately.
