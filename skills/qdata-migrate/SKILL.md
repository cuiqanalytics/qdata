---
name: qdata-migrate
description: Use when the user wants existing data code turned into a qdata pipeline — a Python/pandas or polars script, a Jupyter notebook, a dbt project or model, an Airflow/cron job running SQL, a stored procedure, an Excel/Power Query workflow, or a long ad-hoc SQL file — "port this script to qdata", "replace our pandas ETL with qdata", "move these dbt models to qdata". Adds the inventory → map → translate → parity-check workflow on top of `qdata-pipeline` (build steps) and `qdata` (syntax).
---

# Migrating existing data code to qdata

## Purpose

Move a working process to qdata **without changing its results**. The test of a migration
is parity: the new pipeline's outputs match the old process's outputs on the same input.
Load `qdata-pipeline` (how steps are planned, written and checked) and `qdata` (syntax) too.

## Workflow

1. **Inventory the old process** — read all of it before translating anything. Write down:
   - **Inputs**: every file, table, URL and environment variable it reads, with the read
     options (delimiter, encoding, dtypes, `parse_dates`, sheet names).
   - **Outputs**: every file/table it writes, its format, and its columns and order if a
     consumer depends on them.
   - **Steps**: each logical transformation in order (filter, join, group, pivot, dedupe,
     fill, rename, derived column) with the table it produces.
   - **Side effects qdata won't do**: emails, API posts, file moves, plots. List them for
     the user; they stay outside the pipeline (or become a later step of their scheduler).
   - **Parameters**: dates, "last 7 days", env names. These become template variables.

2. **Capture a baseline** — run the old process (or ask the user for its latest outputs)
   and keep those outputs in `baseline/` for the parity check. If it can't be run, say
   parity will only be checked against a hand-computed sample.

3. **Map to steps** — one qdata step per table the old code materialises or depends on.
   Use direct SQL mode unless the mapping needs a TOML-only feature (HTTP, DB connector,
   templated sink paths). Show the mapping as a table: old code location → step file →
   output table → grain.

4. **Translate** — see `references/translation-cheatsheet.md` for pandas and dbt idioms.
   Watch the semantic traps, which are where parity breaks:
   - **NULL handling**: pandas `groupby` drops NaN keys by default, SQL keeps a NULL group;
     `sum` of all-NaN is 0 in pandas, NULL in SQL; `==` against NaN.
   - **Join semantics**: `merge` defaults to inner; `how='left'` + filter on the right
     table is not the same as a SQL `WHERE` after a `LEFT JOIN`.
   - **Dedupe order**: `drop_duplicates(keep='first')` depends on row order; in SQL make the
     order explicit with `QUALIFY row_number() OVER (PARTITION BY … ORDER BY …) = 1`.
   - **Types**: pandas reads IDs with leading zeros as ints, dates as strings unless
     `parse_dates`; integer division; float vs `DECIMAL` rounding.
   - **Implicit state**: in-place mutation, index-based alignment, `ffill` that depends on
     sort order, notebook cells run out of order.
   Keep step names close to the old variable/model names so the user can follow the
   mapping.

5. **Run and check parity** — with `qdata-pipeline`'s verify loop, then compare each
   output with its baseline:
   ```bash
   qdata exec "SELECT count(*) FROM 'baseline/out.csv'"
   qdata exec "SELECT count(*) FROM 'output/out.csv'"
   # rows in one and not the other (both directions)
   qdata exec "(FROM 'baseline/out.csv' EXCEPT FROM 'output/out.csv')
               UNION ALL
               (FROM 'output/out.csv' EXCEPT FROM 'baseline/out.csv') LIMIT 20"
   ```
   For floats, compare rounded values (`round(x, 6)`) or aggregate totals per key. Explain
   every difference: a translation bug (fix it) or a bug in the old code (tell the user and
   let them choose which behaviour to keep). Never call it equivalent without the check.

6. **Hand off** — the mapping table, the parity result per output, the list of side
   effects left outside qdata, and what the user gains (validate steps, logs.db history,
   `--start-step` replays, scheduling). Don't delete or edit the old code; the user retires
   it once they trust the new pipeline.

## dbt specifics

- Each model → one transform step; `ref('x')` → table `x`; `source('s','t')` → an ingest
  step reading the underlying file or table.
- Order steps by the DAG (topological order of `ref`s).
- Materialisations don't matter inside a run: every step builds a table.
- dbt tests → validate steps: `unique` → `GROUP BY key HAVING count(*) > 1`, `not_null` →
  `WHERE col IS NULL`, `accepted_values` → `WHERE col NOT IN (…)`, `relationships` →
  anti-join.
- Jinja: `{{ var('x') }}` → a qdata template variable or env var; macros → inline SQL
  (or a shared view in an early step). Incremental models: rebuild fully, or use date
  templating (`{{date_sub(YYYYMMDD, 7)}}`) for a windowed load. Say which.

## Hard rules

- **Parity before praise.** Don't report the migration done until every output was compared.
- **Preserve behaviour, including oddities**, unless the user chooses to change it; list
  each deliberate change.
- **Never touch the old code or its outputs.** Write the new pipeline in its own folder.
- **Never move credentials into files.** Use `{{ENV:NAME}}`.

## References

- `references/translation-cheatsheet.md` — pandas / polars / dbt → DuckDB SQL equivalents.
