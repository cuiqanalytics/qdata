# Query Certification (qData Pro)

A revenue pipeline that is checked against a curated **registry** of approved tables and query
patterns. Each SQL step gets a score from 0 to 100 *before it runs*. With a threshold, a step
that scores too low never runs and the pipeline stops there.

> Requires a qData Pro license (`qdata license status`).

## Use case

The finance team owns a few approved sources and the "official" revenue query. Analysts keep
adding steps. Certification shows, for every run:

- which steps use only approved sources and the approved query,
- which steps quietly read a spreadsheet nobody owns (`marketing_leads.csv`),
- which steps opted out, and the reason they gave.

## Layout

```
certification/
├── certified_revenue.toml         # the pipeline ([config] points at the registry)
├── data/
│   ├── orders.csv                 # certified source
│   ├── customers.csv              # certified source
│   └── marketing_leads.csv        # NOT in the registry
├── registry/                      # all *.toml files are merged
│   ├── registry.toml              # name + version
│   ├── tables.toml                # curated tables and the sources that produce them
│   ├── patterns.toml              # curated query patterns
│   └── patterns/
│       └── paid_revenue_by_segment.sql
└── output/
```

In a real project the registry would usually live in its own git repo. Changes to it go through
review, and each score records a hash of the registry files that produced it.

## Pipeline steps and expected scores

| # | Step | Type | Score | Why |
|---|------|------|-------|-----|
| 1 | `ingest_orders` | ingest | trusted | Source `data/orders.csv` is declared for the certified `orders` table |
| 2 | `ingest_customers` | ingest | trusted | Same for `customers` |
| 3 | `ingest_leads` | ingest | untrusted | `marketing_leads.csv` is not in the registry |
| 4 | `revenue_by_segment` | transform | **100** | Exactly the `paid_revenue_by_segment` pattern (aliases and formatting don't matter) |
| 5 | `refunds_by_segment` | transform | **85** | Same pattern, different filter value (`'refunded'`): partial match |
| 6 | `check_revenue` | validate | **100** | Matches the `no_negative_revenue` check pattern |
| 7 | `lead_conversion` | transform | **39** | Reads the untrusted `leads` table, matches no pattern, hardcoded literals |
| 8 | `q3_snapshot` | transform | waived | `certify = false` with a `certify_reason` |
| 9 | `export_revenue` | sink | – | Sinks are not scored |

How the score breaks down:

| Part | Points | Measures |
|------|--------|----------|
| Sources | 40 | Share of the tables and files read that are certified |
| Pattern | 40 | 40 = same query as a pattern · 25 = same apart from literal values · 15 = same tables and functions |
| Hygiene | 20 | Joins, CTEs, nested subqueries, CASE expressions, hardcoded literals, CROSS JOIN, length |

## Walk-through

```bash
cd examples/certification
```

**1. Score every step, never stop.** `[config] certify = true` turns this on for every run:

```bash
qdata run certified_revenue.toml
```

```
🏅 Certifying against registry sales-semantic-layer 2026.10 (3 tables, 2 patterns, report only)
🏅 Certification ingest_orders: certified source, orders is trusted downstream
🏷️  Certification ingest_leads: uncertified source, steps reading leads score lower
🏅 Certification revenue_by_segment: 100/100 — sources 40/40 · pattern 40/40 · hygiene 20/20
   pattern: paid_revenue_by_segment (exact match)
🏅 Certification refunds_by_segment: 85/100 — sources 40/40 · pattern 25/40 · hygiene 20/20
🏅 Certification lead_conversion: 39/100 — sources 20/40 · pattern 0/40 · hygiene 19/20
   • Reads 1 uncertified source(s): leads — read from a certified table or add it to the registry.
🏷️  Certification q3_snapshot: waived — One-off Q3 snapshot for the board deck, owner: finance
```

**2. Enforce a threshold.** The pipeline stops *before* `lead_conversion` runs, so
`lead_conversion` is never created and later steps don't run:

```bash
qdata run certified_revenue.toml --certify-threshold 70
```

```
🛑 Certification lead_conversion: 39/100 (threshold 70) — sources 20/40 · pattern 0/40 · hygiene 19/20
[ERROR] 🛑 Step "lead_conversion" scored 39/100, below the certification threshold of 70
```

To enforce it on every run, add `certify_threshold = 70` to `[config]`.

**3. Audit without stopping.** `--dry-run` scores every step and warns about the ones below the
threshold:

```bash
qdata run certified_revenue.toml --certify-threshold 70 --dry-run
```

**4. Fix it.** Any one of these works:

- Add `marketing_leads.csv` to `registry/tables.toml` once someone owns it. Sources go to 40/40
  and the score rises to 59.
- Get the query approved as a pattern in `registry/patterns.toml`.
- Waive the step with a reason, like `q3_snapshot`:
  `certify = false` + `certify_reason = "..."`.

Then resume from the step that stopped:

```bash
qdata run certified_revenue.toml --certify-threshold 70 --cache cache.db --start-step lead_conversion
```

(`--start-step` needs a cache from an earlier run with `--cache cache.db`.)

**5. Look at the results.**

```bash
qdata run certified_revenue.toml --json | jq .certifications   # per-step results as JSON
qdata report certified_revenue.toml                             # HTML report with a "Query Certification" section
sqlite3 logs.db "SELECT step_name, outcome, score, notes FROM step_certifications ORDER BY created_at DESC LIMIT 9"
```

The HTML report shows the latest certified run: each step's outcome, score breakdown, last few
scores, matched pattern, uncertified sources and waiver reasons.

## Things to try

- Change the filter in `revenue_by_segment` from `'paid'` to `'pending'`. It drops from an exact
  match (100) to a literal match (85).
- Point `ingest_customers` at a copy of the file (`./data/customers_copy.csv`). The table is
  still called `customers`, but its data no longer comes from a certified source, so
  `revenue_by_segment` drops to 80 (sources 20/40). Certification follows where the data came
  from, not the table name.
- Mark `orders` as `status = "deprecated"` in `registry/tables.toml` and rerun.

## Learn more

`qdata docs certify`
