# Sales Pipeline Follow-up: Summary

## Model design and grain

Layers: seeds (`src_*`), staging (`stg_*`, type casting only), intermediate, mart.

- `int_opportunity_latest_stage`: latest stage per opportunity.
- `int_opportunity_task_summary`: open and overdue task counts and latest task activity per opportunity.
- `int_opportunity_enriched`: opportunities joined to owner, latest stage and task rollup, with day counts.
- `int_opportunity_flags`: adds the eligibility and recent follow-up flags.
- `fct_sales_pipeline_health`: the final mart. It adds the stale, requires-follow-up and reason columns.

Models select columns with `dbt_utils.star()` instead of `select *`.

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

The lineage diagram and table are in `README.md`.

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
| `sqlfluff lint models tests` | no violations |
| `dbt parse` | succeeded |
| `dbt seed` | 4 seeds loaded |
| `dbt deps` | `dbt_utils` 1.4.2 installed |
| `dbt run` | 10 models, 0 errors |
| `dbt test` | 29 tests passed, 0 failed |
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
