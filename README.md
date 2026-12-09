# qdata

**SQL pipelines on your laptop. Scrape, transform, validate, export.**

`qdata` runs a folder of numbered SQL files, or a `pipeline.toml`, as a pipeline on an embedded
DuckDB engine. Each step is cached and logged, so after a fix you re-run from that step instead of
from the start. It can also fetch web pages and crawl sites, then parse them with XPath in plain
SQL. There is no Airflow, no Python environment and no server.

With Pro, qdata also **certifies every query before it runs**. Each SQL step is scored against a
registry of approved tables and query patterns, and a step below your threshold never runs.
[More below](#query-certification-pro).

```bash
qdata demo && qdata run demo/sql
```

---

## Query certification (Pro)

**Other tools test the data after a model is built. qdata checks the query before it runs.**

A dbt test, or a validate step, catches bad rows. It does not catch a well-formed query that
reads a spreadsheet nobody owns, or that computes "revenue" differently from the finance team's
approved query. Certification catches those. Every SQL step is scored from 0 to 100 against a
**registry**: a folder of TOML files that lists your approved tables and query patterns. You keep
it in git and review changes to it like code.

```bash
qdata run revenue.toml --certify                   # score every step, never stop
qdata run revenue.toml --certify-threshold 70      # stop before any step scoring below 70
qdata run revenue.toml --certify-threshold 70 --dry-run   # audit: score everything, don't stop
```

```
🏅 Certification revenue_by_segment: 100/100 — sources 40/40 · pattern 40/40 · hygiene 20/20
   pattern: paid_revenue_by_segment (exact match)
🏅 Certification refunds_by_segment: 85/100 — sources 40/40 · pattern 25/40 · hygiene 20/20
🛑 Certification lead_conversion: 39/100 (threshold 70) — sources 20/40 · pattern 0/40 · hygiene 19/20
   • Reads 1 uncertified source(s): leads — read from a certified table or add it to the registry.
   • Matches no certified query pattern.
```

| Part | Points | What it checks |
|---|---|---|
| Sources | 40 | Share of the tables and files read that are certified |
| Pattern | 40 | 40 = an approved query, 25 = the same apart from literal values, 15 = the same tables and functions |
| Hygiene | 20 | Joins, CTEs, nested subqueries, CASE, hardcoded literals, CROSS JOIN, length |

- **Trust follows the data, not the name.** A table built during the run is trusted only if its
  inputs were. Loading an unapproved CSV into a table called `customers` doesn't make it certified.
- **Opting out needs a reason.** `certify = false` with `certify_reason = "..."` (or
  `-- certify: off <reason>` in a SQL file) waives a step, and the reason goes into the run log.
  Steps downstream treat its output as uncertified.
- **Every score can be traced.** Each result stores a hash of the registry files it was scored
  against, in `logs.db` (`step_certifications`). It also appears in `--json` output and in the
  "Query Certification" section of `qdata report`.

Turn it on for every run, including scheduled ones:

```toml
[config]
registry = "registry"          # folder of *.toml files, relative to the pipeline file
certify = true
certify_threshold = 70
```

```toml
# registry/tables.toml
[[table]]
name    = "orders"
sources = ["data/orders.csv"]   # ingest sources that produce this table
owner   = "data-eng"
status  = "certified"           # certified | draft | deprecated

# registry/patterns.toml
[[pattern]]
id       = "paid_revenue_by_segment"
sql_file = "patterns/paid_revenue_by_segment.sql"
owner    = "finance"
```

A full walk-through, with a pipeline that scores 100, 85, 39 and one waived step, is in
[`examples/certification`](examples/certification). Run `qdata docs certify` for the reference.

---

## Install

**macOS and Linux** (Apple silicon, arm64 or x86-64):

```bash
curl -fsSL https://cuiqanalytics.github.io/qdata/install.sh | sh
```

No root needed. It unpacks to `~/.local/lib/qdata` and links `qdata` at `~/.local/bin/qdata`.

**Windows** (x86-64), in PowerShell:

```powershell
irm https://cuiqanalytics.github.io/qdata/install.ps1 | iex
```

No admin rights needed. It unpacks to `%LOCALAPPDATA%\qdata` and adds that folder to your user
PATH.

Re-run either command to upgrade in place.

To install by hand instead, download the archive for your platform from the
[latest release](https://github.com/cuiqanalytics/qdata/releases/latest), check it against
`SHA256SUMS`, unpack it anywhere and run `qdata` from that folder. Keep the DuckDB library and
the `extensions/` folder next to it: qdata looks for them there. On macOS, clear the browser's
quarantine flag first: `xattr -dr com.apple.quarantine qdata-cli-macos-*`.

The DuckDB extensions (webbed, excel, mysql, postgres, httpfs and others) ship in the archive,
so pipelines run offline.

---

## Docker

**This is how to run qdata on macOS and Windows.**

```bash
docker pull ghcr.io/cuiqanalytics/qdata
docker run --rm -v "$PWD:/work" ghcr.io/cuiqanalytics/qdata run my_pipeline
```

A shell function makes it feel native:

```bash
qdata() { docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" ghcr.io/cuiqanalytics/qdata "$@"; }
```

- **Apple Silicon (M1–M4):** the image is `linux/amd64`, so add `--platform linux/amd64`.
- **Pro license:** add `-v ~/.cuiq:/home/qdata/.cuiq:ro`.
- **Scheduler and API:** run `docker run -d -p 5000:5000 -v "$PWD:/work" -v ~/.cuiq:/home/qdata/.cuiq:ro ghcr.io/cuiqanalytics/qdata scheduler 0.0.0.0 5000`. The browser UI is then at http://localhost:5000/ui.

---

## Quickstart

```
my_pipeline/
├── 001_ingest.sql       CREATE OR REPLACE TABLE orders AS SELECT * FROM read_csv('data/orders.csv');
├── 002_clean.sql        CREATE OR REPLACE TABLE clean AS SELECT * FROM orders WHERE amount > 0;
├── 003_validate.sql     SELECT * FROM clean WHERE customer_id IS NULL;   -- any row fails the run
└── 004_export.sql       COPY clean TO 'output/clean.parquet' (FORMAT PARQUET);
```

```bash
qdata validate my_pipeline                             # check it without running anything
qdata run my_pipeline                                  # run it
qdata run my_pipeline --preview 5                      # look before you write (implies --dry-run)
qdata run my_pipeline --cache cache.db --start-step 3  # replay from step 3 (or by step name)
qdata run my_pipeline --json                           # machine-readable run summary
qdata exec "SUMMARIZE FROM 'my_pipeline/output/clean.parquet'"
```

Flags can go before or after the pipeline path. With no path, `qdata run` uses
`./pipeline.toml`, then `./sql/`.

Need HTTP fetches, database connectors or a crawl? Use a TOML pipeline. See
**[QUICK_REFERENCE.md](QUICK_REFERENCE.md)**.

---

## Scrape a website

The [webbed](https://duckdb.org/community_extensions/extensions/webbed) extension is loaded on
every run, so you can parse HTML with XPath right in SQL.

```toml
[[steps]]
name = "crawl"
type = "scrape"                     # Pro; a single page is free with type = "ingest"
output_table = "raw_pages"
urls = ["https://books.toscrape.com/catalogue/page-1.html"]
follow = { xpath = "//li[@class='next']/a/@href", max_depth = 4 }
rate_limit = "2/s"
cache = "12h"

[[steps]]
name = "extract"
type = "transform"
output_table = "books"
query = """
CREATE OR REPLACE TABLE books AS
SELECT unnest(xpath_all(body, '//article/h3/a/@title'))                   AS title,
       unnest(xpath_all(body, '//article//p[@class="price_color"]'))      AS price
FROM raw_pages WHERE status = 200
"""
```

The crawler respects robots.txt and rate-limits each host. It retries 429 and 5xx responses
with backoff and caches pages between runs, and a failed page becomes a row with an `error`
instead of aborting the run. It reads server-rendered HTML and does not run JavaScript.
See [`examples/web_scraping`](examples/web_scraping).

---

## Browser UI (Pro)

```bash
qdata server start           # then open http://127.0.0.1:5000/ui
```

Build a pipeline by dragging input, transform, validate and output steps onto a canvas and
writing each step's SQL. Switch to Monitor and press Run to watch each step go from pending to
running, completed or cached. Click a failed step to see the error. Each step is saved as a
numbered `.sql` file in the pipeline folder, so `qdata run` and git work on the same files.

---

## Use it with Claude Code

```bash
./install-skills.sh          # from the unpacked release (or ~/.local/lib/qdata)
```

This installs five skills:

| Skill | Use it for |
|---|---|
| `qdata` | Syntax and mechanics: SQL vs TOML mode, step types, templating, scraping, certification |
| `qdata-pipeline` | Building a pipeline end to end: profiles your files, plans each table's grain, writes numbered `.sql` steps with a validate step, runs and checks the output |
| `qdata-registry` | Creating a certification registry: inventories sources, proves each table's grain, turns official queries into patterns, checks scores with a dry run |
| `qdata-debug` | Fixing a failed or wrong run: reproduces the error against `cache.db`, reads run history in `logs.db`, finds the step where numbers diverge, resumes with `--start-step` and adds a validate step so it can't recur |
| `qdata-migrate` | Porting a pandas/polars script, notebook or dbt project to qdata, then checking that the new outputs match the old ones row for row |

Then ask: *"build a pipeline from data/orders.csv with monthly revenue per customer"*, or
*"create a registry for this pipeline"*, *"step 3 fails, fix it"*, or
*"port etl.py to qdata"*. Claude writes the files, runs them and checks the
output.

## Free and Pro

The CLI is free with no pipeline limits. Pro is $49 one-time and includes a year of updates.
It adds query certification, the crawler, the background scheduler, REST API and browser UI,
any DuckDB extension, and lifts the free tier's DuckDB resource caps. Write to rodrigo.abt@gmail.com to buy it.

© 2026 cuiqanalytics. See [LICENSE](LICENSE).
