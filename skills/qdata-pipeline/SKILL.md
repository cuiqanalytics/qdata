---
name: qdata-pipeline
description: Use when the user wants a qdata pipeline built or extended from their data — "build a pipeline that loads X and outputs Y", "add a step that…", "clean/aggregate/export this CSV with qdata", "turn this script/query/notebook into a qdata pipeline", or converting a pipeline between TOML and a folder of numbered .sql files. Adds the end-to-end workflow (profile inputs, plan steps and grain, write numbered SQL files, validate, preview, run, check output) on top of the `qdata` skill, which owns all syntax.
---

# Building a qdata pipeline end to end

## Purpose

The base `qdata` skill owns syntax: step-type naming, TOML keys, templating, scraping,
certification, Free vs Pro. This skill is the workflow that turns "I have these files and
want that output" into a pipeline that runs and has been checked. It is what `qdata ask`
does for one step (gather context → generate numbered SQL → preview → run), done for a
whole pipeline and with the data actually inspected.

**Load the `qdata` skill too.** Don't guess at step-type rules, TOML keys or template
variables — read them there (and in its `references/`).

## Workflow

1. **Gather context** — before writing any SQL:
   - List the target directory: existing numbered `.sql` files (read each one's first
     statement), `pipeline.toml` / `*.toml`, and data files (`.csv .tsv .parquet .json
     .jsonl .xlsx`), including under `data/`.
   - Profile every input you will read:
     ```bash
     qdata exec "DESCRIBE FROM 'data/orders.csv'"
     qdata exec "SUMMARIZE FROM 'data/orders.csv'"
     qdata exec "FROM 'data/orders.csv' LIMIT 5"
     ```
     Use the column names and types DuckDB reports, not the header you read by eye. Wrong
     column names are the most common reason a generated step fails. Note nulls, distinct
     counts (candidate keys) and date ranges from `SUMMARIZE`.
   - For a database source, profile through a scratch ingest step or ask the user for the
     table's columns. Never invent them.
   - See `references/ingest-recipes.md` for reading each format.

2. **Pick the mode** — direct SQL (a folder of numbered `.sql` files) by default. Use TOML
   only when the job needs something only TOML has: an HTTP fetch or crawl, a MySQL/Postgres
   connector ingest, a declarative sink with a templated path, certification settings in
   `[config]`, or extra extensions. Tell the user in one line which need forced TOML.

3. **Plan the steps** — write a short numbered list before any file:
   ```
   001_ingest_orders     orders          one row per order
   002_ingest_customers  customers       one row per customer
   003_orders_enriched   orders_enriched one row per order (left join keeps all orders)
   004_monthly_spend     monthly_spend   one row per customer × month
   005_check_monthly     (validate)      no null keys, no duplicate customer×month
   006_export_monthly    → output/monthly_spend.parquet
   ```
   State the **grain** of every table. A join that changes the grain is the most common
   source of wrong numbers. Ask the user only when the output or its grain is ambiguous;
   otherwise proceed.

4. **Write the files** — the same rules `qdata ask` enforces:
   - Every ingest and transform step is `CREATE OR REPLACE TABLE <name> AS …`. Never a
     bare `SELECT` (only validate steps are bare SELECTs, returning the *bad* rows).
   - File names are `NNN_<name>.sql`, zero-padded to 3 digits. A new step takes the
     largest existing number + 1.
   - If an existing file already creates the table you are about to create, edit that file
     in place rather than adding a duplicate step.
   - Name files so the auto-detected type is right: `ingest`/`load` for ingest,
     `validate`/`check` for validate, `export`/`sink` for sink. Everything else is a
     transform. Remember the first file is always ingest and the last file always sink.
   - One table per file. Keep raw ingest separate from cleaning: replays with
     `--start-step` stay cheap and the raw table stays inspectable.
   - Add at least one validate step that returns rows that must not exist: null keys,
     duplicate keys at the stated grain, negative amounts, dates out of range. A changed
     input should then fail loudly instead of producing wrong output.
   - Sinks write under `./output/` with an explicit format:
     `COPY t TO './output/t.parquet' (FORMAT PARQUET);`
   - Use relative paths (`./data/…`) so the folder can be moved or scheduled.

5. **Verify** — exit code 0 is not acceptance:
   ```bash
   qdata validate <dir>                       # static checks, no execution
   qdata run <dir> --preview 5                # each step's first rows, no exports written
   qdata run <dir> --cache cache.db           # the real run
   qdata exec "SUMMARIZE FROM 'output/monthly_spend.parquet'"
   ```
   - On failure read the error and its 💡 Fix line, fix that one step, and resume with
     `qdata run <dir> --cache cache.db --start-step N` (N is the number or step name).
   - Check the output against the plan: row count matches the grain (e.g. ≤ customers ×
     months), keys are unique, totals reconcile with the input
     (`SELECT sum(amount) FROM 'data/orders.csv'` vs the output's sum).
   - Inspect an intermediate table with `qdata exec --dir <dir> "FROM orders_enriched LIMIT 5"`
     (it reads that pipeline's `cache.db`).

6. **Hand off** — show the file tree, the one command to re-run it, what each validate
   step guards against, and that `qdata report` writes an HTML run report. Mention
   scheduling (Pro) only if the user wants it to run on its own.

## Changing an existing pipeline

- Read every step first. Insert a step between two existing ones by renumbering the
  following files (`git mv` when the folder is in git), never by giving two files the
  same number. Say which files you renamed.
- Never delete a step file without telling the user. To turn one off, use a `.skip.sql`
  suffix or a leading `-- skip` comment.
- After a change, re-run from the first changed step with `--start-step`.

## Converting between modes

- **TOML → SQL folder:** one file per `[[steps]]` entry, in order. An ingest `source`
  becomes `CREATE OR REPLACE TABLE <output_table> AS SELECT * FROM '<source>'`; a sink
  becomes `COPY <previous table> TO '<destination>'`. Template variables (`{{…}}`) work in
  SQL files too. If a step uses an HTTP fetch, crawl or DB connector, keep TOML.
- **SQL folder → TOML:** each file becomes a `[[steps]]` entry with its `query`, `type`
  and `output_table`. A sink writes the previous step's table, so keep the order.
- Run both versions and compare the outputs (`SELECT count(*), sum(<measure>)`) before
  telling the user they are equivalent.

## Hard rules

- **Never invent a column, table or file.** Everything comes from the profiling in step 1.
- **Never overwrite the user's data files.** Pipelines read `data/` and write `output/`.
- **Pro features get one sentence.** If the plan needs one (crawl, scheduler, certify, a
  non-allowlisted extension), say so and offer the free route from the base skill's
  Free vs Pro table.
- **Report what actually ran.** If you skipped the real run or a check, say so.

## References

- `references/ingest-recipes.md` — reading CSV/TSV, Parquet, JSON, Excel, globs, URLs and
  databases, plus common type fixes.
