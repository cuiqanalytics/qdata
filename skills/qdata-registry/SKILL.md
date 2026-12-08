---
name: qdata-registry
description: Use when the user wants to create, extend or review a qdata certification registry — "make a registry for these tables", "approve these sources", "certify our revenue query", "set up a semantic layer for qdata", "why did this step score 39?" — or wants an existing pipeline audited against one. Adds the workflow for inventorying sources, proving grain, promoting official queries to patterns, wiring the registry in and checking scores, on top of the `qdata` skill, which owns certification syntax and scoring rules.
---

# Building a qdata certification registry

## Purpose

A registry is a folder of `*.toml` files listing the tables and query patterns a team has
approved. qdata scores each SQL step against it before the step runs. The base `qdata`
skill (and its `references/certify.md`) owns the TOML keys, the 40/40/20 score and the
run flags. This skill is the workflow for writing a registry that is accurate: every
source, column list and grain checked against the data, every owner supplied by the user.

**Load the `qdata` skill too**, and read its `references/certify.md` before writing entries.

Certification is a **Pro** feature. Run `qdata license status` first. On the free tier
you can still write the registry, but scores won't run — say so in one sentence.

## Workflow

1. **Inventory** — from the pipeline (SQL folder or TOML) the registry will cover:
   - every ingest source, **exactly as the step writes it** (`data/orders.csv`,
     `./data/orders.csv` and `data/*.csv` are different strings; only a leading `./`
     is ignored when matching),
   - the table each ingest produces, and
   - the transform and validate queries.
   Show this inventory as a table before writing anything.

2. **Describe each table** — with the data, not from memory:
   ```bash
   qdata exec "DESCRIBE FROM 'data/orders.csv'"          # → columns
   qdata exec "SELECT order_id, count(*) FROM 'data/orders.csv' GROUP BY 1 HAVING count(*) > 1 LIMIT 5"
   ```
   Write `grain = "one row per <key>"` only when that uniqueness query returns 0 rows. If it
   returns rows, report the duplicates and ask what the grain really is.
   Ask the user for each `owner`. Never make one up.

3. **Pick patterns** — promote only queries the user calls official (the revenue
   definition, the churn rule, a standard data-quality check), not every step.
   - Put each in `patterns/<id>.sql` and reference it with `sql_file`, so changes are
     reviewed as SQL diffs. Short checks can use inline `sql`.
   - Store the `SELECT` only. A step's `CREATE OR REPLACE TABLE x AS` wrapper, aliases
     and formatting don't affect matching.
   - Set `tables` and a one-line `description` that says what the number means.

4. **Set status** — new entries are `status = "draft"` until the owner says they are
   reviewed. Only `certified` entries count toward scores; `deprecated` marks a table
   steps should stop reading. Tell the user that drafts don't raise any score yet.

5. **Lay it out** — copy `references/registry-template/` (registry.toml, tables.toml,
   patterns.toml, patterns/). Keep it in git, ideally its own repo or a folder with a
   CODEOWNERS rule, and bump `[registry].version` with each reviewed change. Every score
   records a hash of the registry files, so old results remain traceable.

6. **Wire it in and verify**:
   - TOML pipeline: in `[config]`, `registry = "registry"` (relative to the pipeline
     file) and `certify = true`. SQL folder: pass `--registry ./registry --certify`.
   - Run `qdata run <pipeline> --certify --dry-run`. This loads the registry and fails on
     invalid TOML, a missing `name`/`id`, a bad status, a missing `sql_file`, or a table or
     pattern declared twice. Fix and re-run until it loads.
   - Show the per-step lines. For each step below 100, explain the points lost using the
     40 sources / 40 pattern / 20 hygiene split, from the step's reasons.
   - Expected after promoting entries to `certified`: ingest steps on registry sources
     say *trusted*, and steps that reproduce a pattern score 100 (or 85 when only literal
     values differ).
   - `qdata run <pipeline> --certify --json | jq .certifications` gives machine-readable
     results.

7. **Thresholds** — suggest `certify_threshold` only after a dry run shows where the
   current steps land. A threshold above most current scores stops the pipeline on its next
   run. Recommend `--dry-run` audits first, then a threshold the team agrees on.

## Explaining a low score

When the user asks why a step scored low, read the step and its reason lines, then say
which of these applies:

- **Sources** — it reads a file or table that isn't a certified source, or a table built
  earlier in the run from an uncertified one. Trust follows the data, not the name.
- **Pattern** — no certified pattern matches. Show the nearest pattern and the difference.
- **Hygiene** — hardcoded literals, CROSS JOIN, deep nesting, many CASE branches, length.

Then propose the smallest change: read from the certified table, reuse the pattern's query,
or move a literal into a template variable. The registry is not the first fix.

## Hard rules

- **Never raise a score by renaming a table** to match a certified one. It won't work
  (lineage is checked) and it hides the real source.
- **Don't add a waiver** (`certify = false` + `certify_reason`, or `-- certify: off <reason>`)
  or **loosen the registry** (adding a source, marking an entry certified) unless the user
  asks. Registry changes are reviewed by their owners; propose the diff and let them decide.
- **Never invent owners, grains or columns.** Each comes from the user or a query you ran.
- **Don't certify on the user's behalf.** Write `draft`, and say what review is needed to
  promote it.

## References

- `references/registry-template/` — starting files with every field and comment.
- The base skill's `references/certify.md` — keys, score table, waivers, where results go.
