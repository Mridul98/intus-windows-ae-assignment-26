"""Sales pipeline follow-up dashboard.

The KPIs, team-lead comparison and stage view are MetricFlow queries against the semantic
model in models/marts/_semantic_models.yml, so their definitions cannot drift from dbt.
The follow-up queue is the exception: it lists individual opportunities, which metrics do not
express, so it reads the mart through the same warehouse connection.

Run from the project root:
    .venv/bin/streamlit run app/streamlit_app.py
"""
from __future__ import annotations

from pathlib import Path

import altair as alt
import pandas as pd
import streamlit as st
import yaml
from dbt_metricflow.cli.cli_configuration import CLIConfiguration
from metricflow.engine.metricflow_engine import MetricFlowQueryRequest

PROJECT_ROOT = Path(__file__).resolve().parent.parent
ENTITY = "opportunity"  # primary entity of the sales_pipeline_health semantic model


def dim(name: str) -> str:
    """Qualified MetricFlow dimension name, e.g. opportunity__team_lead."""
    return f"{ENTITY}__{name}"


@st.cache_data
def project_vars() -> dict:
    """Business settings (reporting date, stale threshold, stage order) from dbt_project.yml."""
    with open(PROJECT_ROOT / "dbt_project.yml") as f:
        return yaml.safe_load(f)["vars"]


@st.cache_resource
def metricflow() -> CLIConfiguration:
    """One shared MetricFlow setup for the app; building it parses the dbt manifest."""
    config = CLIConfiguration()
    config.setup(
        dbt_profiles_path=PROJECT_ROOT,
        dbt_project_path=PROJECT_ROOT,
        configure_file_logging=False,
    )
    return config


@st.cache_data(ttl=300)
def query_metrics(
    metrics: tuple[str, ...],
    group_by: tuple[str, ...] = (),
    where: tuple[str, ...] = (),
) -> pd.DataFrame:
    """Run a MetricFlow query and return it as a DataFrame. Arguments are tuples so they can be cache keys."""
    request = MetricFlowQueryRequest.create(
        metric_names=list(metrics),
        group_by_names=list(group_by) or None,
        where_constraints=list(where) or None,
    )
    table = metricflow().mf.query(request).result_df
    return pd.DataFrame(table.rows, columns=list(table.column_names))


@st.cache_data(ttl=300)
def follow_up_queue() -> pd.DataFrame:
    """Opportunities that need follow-up, largest first."""
    config = metricflow()
    # Table name comes from the dbt manifest, so it follows the target schema, not a hardcoded string.
    relation = config.semantic_manifest.semantic_models[0].node_relation.relation_name
    table = config.sql_client.query(
        f"""
        select opportunity_name, owner_name, team_lead, latest_stage, opportunity_amount,
               days_in_current_stage, open_task_count, overdue_task_count, follow_up_reason
        from {relation}
        where requires_follow_up
        order by opportunity_amount desc, days_in_current_stage desc
        """
    )
    return pd.DataFrame(table.rows, columns=list(table.column_names))


def team_filter(selected: list[str], known: list[str]) -> tuple[str, ...]:
    """Build a MetricFlow where-clause for the chosen team leads.

    Values are checked against the list of known team leads and quotes are doubled, so nothing
    typed or selected by a user reaches the query unescaped.
    """
    chosen = [t for t in selected if t in known]
    if not chosen or len(chosen) == len(known):
        return ()
    quoted = ", ".join("'" + t.replace("'", "''") + "'" for t in chosen)
    return (f"{{{{ Dimension('{dim('team_lead')}') }}}} in ({quoted})",)


def money(value: float | None) -> str:
    return "n/a" if value is None or pd.isna(value) else f"${value:,.0f}"


st.set_page_config(page_title="Sales Pipeline Follow-up", layout="wide")
settings = project_vars()
stale_after_days = settings["stale_after_days"]

st.title("Sales Pipeline Follow-up Dashboard")
st.caption(
    f"As of {settings['reporting_date']}. Stale means an eligible deal with no stage change in more than "
    f"{stale_after_days} days. Eligible means not a test record, owner active with role Sales Representative "
    "or Sales Manager, and an active stage."
)

# Team leads only exist for eligible deals here; this list drives the sidebar filter.
team_leads = sorted(
    query_metrics(("eligible_active_pipeline_amount",), (dim("team_lead"),))[dim("team_lead")].dropna()
)
selected_teams = st.sidebar.multiselect("Team lead", team_leads, default=team_leads)
where = team_filter(selected_teams, team_leads)

# KPI summary
kpi = query_metrics(
    (
        "eligible_active_pipeline_amount",
        "stale_pipeline_amount",
        "stale_pipeline_rate",
        "stale_opportunity_count",
        "follow_up_pipeline_amount",
    ),
    where=where,
).iloc[0]

cols = st.columns(5)
cols[0].metric("Eligible active pipeline", money(kpi["eligible_active_pipeline_amount"]))
cols[1].metric("Stale pipeline", money(kpi["stale_pipeline_amount"]))
cols[2].metric("Stale pipeline rate", "n/a" if pd.isna(kpi["stale_pipeline_rate"]) else f"{kpi['stale_pipeline_rate']:.0%}")
cols[3].metric("Stale opportunities", "0" if pd.isna(kpi["stale_opportunity_count"]) else f"{int(kpi['stale_opportunity_count'])}")
cols[4].metric("Pipeline requiring follow-up", money(kpi["follow_up_pipeline_amount"]))

left, right = st.columns(2)

# Team-lead comparison
with left:
    st.subheader("Stale pipeline by team lead")
    teams = query_metrics(
        ("stale_pipeline_amount", "stale_pipeline_rate"), (dim("team_lead"),), where
    ).dropna(subset=[dim("team_lead")])
    teams["stale_pipeline_amount"] = teams["stale_pipeline_amount"].fillna(0)
    bars = (
        alt.Chart(teams)
        .mark_bar(color="#2f6fb5")
        .encode(
            y=alt.Y(f"{dim('team_lead')}:N", title=None, sort="-x"),
            # Head-room on the axis so the rate label at the end of the longest bar is not clipped.
            x=alt.X(
                "stale_pipeline_amount:Q",
                title="Stale pipeline amount",
                scale=alt.Scale(domainMax=max(teams["stale_pipeline_amount"].max() * 1.25, 1)),
            ),
            tooltip=[
                alt.Tooltip(f"{dim('team_lead')}:N", title="Team lead"),
                alt.Tooltip("stale_pipeline_amount:Q", title="Stale amount", format="$,.0f"),
                alt.Tooltip("stale_pipeline_rate:Q", title="Stale rate", format=".0%"),
            ],
        )
    )
    labels = bars.mark_text(align="left", dx=4, color="#9aa5b1").encode(
        text=alt.Text("stale_pipeline_rate:Q", format=".0%")
    )
    st.altair_chart(bars + labels, width="stretch")
    st.caption("Label shows the stale rate: stale amount divided by eligible amount for that team.")

# Pipeline bottleneck by stage; bars turn red when the average time in stage passes the stale threshold.
with right:
    st.subheader("Pipeline by current stage")
    stages = query_metrics(
        ("eligible_active_pipeline_amount", "eligible_opportunity_count", "avg_days_in_current_stage"),
        (dim("latest_stage"),),
        where,
    )
    stage_order = settings["pipeline_stages"]["active"]
    stages = stages[stages[dim("latest_stage")].isin(stage_order)]
    stages["over_threshold"] = stages["avg_days_in_current_stage"] > stale_after_days
    chart = (
        alt.Chart(stages)
        .mark_bar()
        .encode(
            x=alt.X(f"{dim('latest_stage')}:N", sort=stage_order, title=None),
            y=alt.Y("eligible_active_pipeline_amount:Q", title="Pipeline amount"),
            color=alt.Color(
                "over_threshold:N",
                scale=alt.Scale(domain=[False, True], range=["#2f6fb5", "#c0392b"]),
                legend=None,
            ),
            tooltip=[
                alt.Tooltip(f"{dim('latest_stage')}:N", title="Stage"),
                alt.Tooltip("eligible_active_pipeline_amount:Q", title="Amount", format="$,.0f"),
                alt.Tooltip("eligible_opportunity_count:Q", title="Opportunities"),
                alt.Tooltip("avg_days_in_current_stage:Q", title="Avg days in stage", format=".1f"),
            ],
        )
    )
    st.altair_chart(chart, width="stretch")
    st.caption(f"Red: average time in stage is over {stale_after_days} days.")

# Follow-up queue
st.subheader("Follow-up queue")
queue = follow_up_queue()
if selected_teams:
    queue = queue[queue["team_lead"].isin(selected_teams)]
st.dataframe(
    queue.rename(
        columns={
            "opportunity_name": "Opportunity",
            "owner_name": "Owner",
            "team_lead": "Team lead",
            "latest_stage": "Stage",
            "opportunity_amount": "Amount",
            "days_in_current_stage": "Days in stage",
            "open_task_count": "Open tasks",
            "overdue_task_count": "Overdue tasks",
            "follow_up_reason": "Reason",
        }
    ),
    hide_index=True,
    width="stretch",
    column_config={"Amount": st.column_config.NumberColumn(format="dollar")},
)

# Observations, built from the numbers above so they stay correct when the data or filters change.
st.subheader("Observations")
obs_left, obs_right = st.columns(2)
with obs_left:
    st.markdown("**Pattern**")
    if teams.empty or pd.isna(kpi["stale_pipeline_rate"]):
        st.write("No eligible pipeline for the current selection.")
    else:
        worst = teams.sort_values("stale_pipeline_rate", ascending=False).iloc[0]
        st.write(
            f"{kpi['stale_pipeline_rate']:.0%} of eligible pipeline ({money(kpi['stale_pipeline_amount'])}) "
            f"has not changed stage in over {stale_after_days} days. "
            f"{worst[dim('team_lead')]} is the most exposed at {worst['stale_pipeline_rate']:.0%}."
        )
with obs_right:
    st.markdown("**Recommended action**")
    if queue.empty:
        st.write("Nothing in the queue for the current selection.")
    else:
        top = queue.iloc[0]
        st.write(
            f"Review the stale deals with their owners, starting with {top['opportunity_name']} "
            f"({money(top['opportunity_amount'])}, {int(top['days_in_current_stage'])} days in "
            f"{top['latest_stage']}). Also reassign active-stage deals whose owner is inactive or "
            "missing, since they do not appear in this view."
        )
