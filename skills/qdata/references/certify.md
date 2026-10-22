# Query Certification (Pro)

Certification scores each SQL step against a **registry**: a folder of curated tables and query
patterns kept in git and reviewed like code. Each step is scored **before it runs**. If you set a
threshold, a step that scores below it does not run and the pipeline stops there.

## Running

```
qdata run pipeline.toml --certify                       # score and report, never stop
qdata run pipeline.toml --certify-threshold 70          # stop before any step below 70
qdata run pipeline.toml --certify-threshold 70 --dry-run  # audit: score every step, don't stop
qdata run sql/ --registry ./registry --certify          # SQL mode (no [config] section)
```

Or turn it on in the pipeline file:

```toml
[config]
registry = "registry"        # relative to the pipeline file
certify = true               # certify every run (and scheduled runs)
certify_threshold = 70       # CLI --certify-threshold overrides this
```

## The registry

A directory containing any number of `*.toml` files, all merged together:

```toml
[registry]
name = "finance-layer"
version = "2026.10"

[[table]]
name    = "fct_orders"                     # name used in queries (schema optional)
sources = ["data/orders.csv"]             # ingest sources that produce this table
owner   = "data-eng"
grain   = "one row per order"
status  = "certified"                      # certified (default) | draft | deprecated

[[pattern]]
id          = "paid_revenue"
description = "Revenue from paid orders per customer"
sql_file    = "patterns/paid_revenue.sql"  # or: sql = """SELECT ..."""
owner       = "finance"
```

Only entries with `status = "certified"` count. Every score stores a hash of the registry
files, so each result can be traced back to the registry version that produced it.

## The score (0-100)

| Part        | Points | What it checks |
|-------------|--------|----------------|
| Sources     | 40     | Share of tables and files read that are certified |
| Pattern     | 40     | 40 = same query as a certified pattern, 25 = same apart from literal values, 15 = same tables and functions |
| Hygiene     | 20     | Joins, CTEs, nested subqueries, CASE expressions, hardcoded literals, CROSS JOIN, length |

A clean query on certified sources that matches no pattern scores up to 60.

**Tables built during the run are judged by where their data came from, not by their name.**
- An ingest step's output is trusted if its source is listed in a certified table's `sources`.
- A transform step's output is trusted if every table it reads is trusted.
- A table built earlier in the run that happens to share a certified table's name is not
  certified unless its own inputs were.

Ingest and sink steps are not scored. Ingest steps only decide which tables are trusted.

## Waiving a step

Waivers need a reason, and the run log records it:

```toml
[[steps]]
name = "backfill"
type = "transform"
certify = false
certify_reason = "one-off backfill, TICKET-12"
```

In SQL mode, add a comment line to the file: `-- certify: off one-off backfill, TICKET-12`.
Downstream steps treat a waived step's output as uncertified.

## Where results go

- Terminal: one score line per step, plus the top three reasons it lost points.
- `--json`: a `certifications` array in the run summary.
- `logs.db`: the `step_certifications` table, plus `certified` / `certification_failed` /
  `certification_waived` events.
