---
name: qdata-debug
description: Use when a qdata pipeline fails, a validate step fails, a run is slow, or the output looks wrong — "qdata run failed", "Binder Error / Catalog Error in step 3", "validation failed", "the numbers don't match", "rows are missing/duplicated", "it worked yesterday", "why is this step slow". Adds a diagnose → reproduce → fix → resume → guard workflow using the error output, logs.db, cache.db and --start-step, on top of the `qdata` skill, which owns syntax.
---

# Debugging a qdata pipeline

## Purpose

Find the step that is wrong, prove why with a query, fix that one step, resume from it, and
add a validate step so the same problem fails loudly next time. The base `qdata` skill owns
syntax; load it too.

## Triage: which kind of failure?

| Symptom | Kind | Go to |
|---|---|---|
| `🛑 … step N - <name> - Binder Error / Catalog Error / Parser Error / Conversion Error` | The step's SQL fails | **A** |
| `Validation failed:` followed by a table of rows | A validate step found bad rows | **B** |
| Run succeeds, output is wrong (counts, totals, duplicates, missing rows) | Logic error | **C** |
| Worked before, fails now with no SQL change | Input changed | **D** |
| Slow, or a free-tier limit message | Performance / limits | **E** |

Always start by re-running the failing command yourself and reading the **whole** output,
including any `💡` hint line. `qdata run` exits 1 on failure. DuckDB errors usually name
the culprit directly (`Candidate bindings: "transaction_date"`).

## A. The step's SQL fails

1. Read the failing file (the step number and name are in the 🛑 line).
2. Reproduce against the tables the earlier steps built. They are in the pipeline's
   `cache.db` once a run used `--cache cache.db`:
   ```bash
   qdata exec --dir <dir> "DESCRIBE transactions"          # what the step actually sees
   qdata exec --dir <dir> "<the failing SELECT, without CREATE … AS>"
   ```
   If there is no `cache.db`, run once with `qdata run <dir> --cache cache.db` first.
3. Typical causes:
   - **Binder Error / column not found** — wrong name or table alias. Use DuckDB's candidate.
     Check the upstream table with `DESCRIBE`, not the CSV header.
   - **Catalog Error / table does not exist** — the upstream step names its table
     differently, a step was skipped (`.skip.sql` or `-- skip`), or step order is wrong.
   - **Conversion Error** — a value can't be cast. Find the offending rows:
     `SELECT col FROM t WHERE TRY_CAST(col AS DATE) IS NULL AND col IS NOT NULL LIMIT 10`.
     Fix with `TRY_CAST`/`TRY_STRPTIME` in the cleaning step, and add a validate step for
     the rows it turns into NULL.
   - **Bare SELECT in an ingest/transform** — it must be `CREATE OR REPLACE TABLE … AS`.
4. Fix the file, then resume from it:
   `qdata run <dir> --cache cache.db --start-step <N or name>`.

## B. A validate step failed

The printed rows are the bad rows. Decide which side is wrong — **don't loosen the check
to make it pass** unless the user confirms the rule itself was wrong.

1. Count and characterise them:
   `qdata exec --dir <dir> "SUMMARIZE <validate query>"` (works when the validate query is a plain SELECT).
2. Trace one bad row back through the steps (same key, each upstream table) to the first
   step where it looks wrong. That step is the fix.
3. If the input data is genuinely bad, tell the user what is bad and where (file, key,
   value). Options: fix the source, filter and quarantine the rows in a cleaning step
   (write them to `output/rejected_*.csv`), or change the rule — their call.

## C. Output is wrong but the run succeeded

Check the grain at every step. Most wrong numbers are a join that changed it.

```bash
# row count per step's table
qdata exec --dir <dir> "SELECT 'orders' t, count(*) FROM orders UNION ALL SELECT 'orders_enriched', count(*) FROM orders_enriched"
# key uniqueness at the stated grain
qdata exec --dir <dir> "SELECT order_id, count(*) FROM orders_enriched GROUP BY 1 HAVING count(*) > 1 LIMIT 5"
# reconcile a total against the source
qdata exec "SELECT sum(amount) FROM 'data/orders.csv'"
```

- Row count **grew** after a join → duplicate keys on the other side (fan-out).
- Row count **shrank** → an inner join dropped unmatched rows, or a `WHERE` on a
  left-joined column turned it into an inner join.
- Totals off by a constant factor → fan-out; off by a little → NULLs (`sum` skips them,
  `count(col)` ≠ `count(*)`), filters, or type truncation (`INTEGER` amounts).
- Dates off by a day or a month boundary → timestamps vs dates, time zones, or a string
  date sorted as text.

Find the first step where the number diverges, fix it there, resume with `--start-step`,
and re-run the reconciliation query.

## D. Worked before, fails now

1. Look at recent runs in `logs.db` (next section): when did it last succeed, which step
   fails now, with which error?
2. Compare the input now with what the pipeline expects:
   `qdata exec "DESCRIBE FROM 'data/x.csv'"` — new/renamed columns, a type that changed
   (a stray text value turns a numeric column into VARCHAR), an empty or partial file.
3. Fix the step to be explicit about what it relies on (`read_csv(…, types = {…})`) and
   add a validate step that checks the assumption (expected columns non-null, row count
   above a floor).

## E. Slow or limited

- Time each step: `step_executions.duration_ms` in `logs.db` (below), or `--preview 5` to
  see where it stalls.
- Usual causes: a join without a selective key (accidental cross join), re-reading a large
  CSV in several steps (ingest once into a table), `SELECT *` from wide Parquet.
- Free tier caps DuckDB at 2 threads and 2 GB and rejects recursive or very complex
  queries. If a limit message appears, say so in one sentence: simplify the step, or Pro
  lifts the caps.

## Reading logs.db

Every run is logged to `logs.db` (SQLite) next to the pipeline. Read it with `qdata exec`
and DuckDB's `sqlite_scan`; no extra tool needed:

```bash
# recent runs
qdata exec "SELECT started_at, status, total_steps, failed_step_count,
                   left(replace(first_error_message, chr(10), ' '), 80) AS error
            FROM sqlite_scan('logs.db', 'runs') ORDER BY started_at DESC LIMIT 10"

# steps of the latest run: status, rows, time, error
qdata exec "SELECT e.started_at, e.status, e.rows_processed, e.duration_ms,
                   left(replace(e.error_message, chr(10), ' '), 80) AS error
            FROM sqlite_scan('logs.db', 'step_executions') e
            WHERE e.run_id = (SELECT id FROM sqlite_scan('logs.db', 'runs')
                              ORDER BY started_at DESC LIMIT 1)
            ORDER BY e.started_at"
```

Other tables: `events` (state transitions with messages), `step_certifications` (scores),
`lineage`. Use the terminal output for the step *name*: step ids in `step_executions` don't
always resolve in the `steps` table.

## Fix discipline

- **One step at a time.** Change the step that is wrong, resume from it, re-check. Don't
  rewrite the pipeline.
- **Show the evidence.** Before editing, tell the user the query that proves the cause and
  its result.
- **Guard it.** After the fix, add (or tighten) a validate step that would have caught it,
  so a recurrence fails instead of producing wrong output. Name the file so it is detected
  as validate (`NNN_check_<what>.sql`).
- **Never delete** `cache.db`, `logs.db` or output files to "start clean". To rebuild from
  scratch, run without `--start-step`.
- **Report what you verified:** the failing command now passes, plus the reconciliation or
  validate result. If you couldn't run it, say so.
