# qdata quick reference

## Commands

| Command | What it does |
|---|---|
| `qdata demo` | Create a `demo/` project with sample data |
| `qdata init <name>` | Scaffold a project with a template pipeline and docs |
| `qdata run [dir\|file.toml]` | Run a pipeline (default `./pipeline.toml`, then `./sql/`) |
| `qdata validate [dir\|file.toml]` | Check a pipeline for errors without running it |
| `qdata exec "<sql>" [--dir dir]` | Run ad-hoc SQL, against `dir/cache.db` when present |
| `qdata docs` | Built-in documentation |
| `qdata report <pipeline>` | HTML run report |
| `qdata server start` / `stop` | Background scheduler, REST API and browser UI (`/ui`) on 127.0.0.1:5000 (Pro) |
| `qdata schedule add\|list\|remove\|update` | Cron schedules (Pro) |
| `qdata license install <KEY>` / `status` | Manage the license |

### `run` flags

Flags can go before or after the pipeline path.

| Flag | Meaning |
|---|---|
| `-d, --dry-run` | Execute queries but skip writes |
| `-p, --preview N` | Show N rows per step (implies `--dry-run`) |
| `-c, --cache FILE` | Keep step outputs in a DuckDB file |
| `-s, --start-step N\|name` | Replay from a step, by number or name (needs `--cache`) |
| `--list-steps` | Show steps of the latest run |
| `--json` | Print a JSON run summary instead of progress output |
| `--certify` | Score each SQL step against the registry before it runs (Pro) |
| `--certify-threshold N` | Stop before any step scoring below N (0-100); implies `--certify` (Pro) |
| `--registry DIR` | Certification registry folder, overrides `[config] registry` (Pro) |
| `--scheduler now\|"<cron>"` | Queue to the scheduler (Pro) |
| `--server HOST:PORT` | Scheduler address for `--scheduler` (default `$QDATA_SERVER` or 127.0.0.1:5000) |

Global: `-q, --quiet` prints only results and errors.

## SQL mode

Numbered files (`001_*.sql`, `002_*.sql`, …) run in order. Type comes from the name:
`ingest`/`load`/first file → ingest, `validate`/`check` → validate (returning any rows fails it),
`export`/`sink`/last file → sink, everything else → transform. `x.skip.sql` is skipped.

## TOML mode

| Step `type` | Keys |
|---|---|
| `ingest` | `source` (path, `https://` URL, `mysql://` / `postgres://` URI), `output_table`, `source_fields`; for URLs: `user_agent`, `headers`, `retries`, `tls_verify`, `ca_bundle` |
| `transform` | `output_table`, `query` (must `CREATE OR REPLACE TABLE`), or `transforms = [{field, fn}]` |
| `validate` | `query` returning failing rows |
| `sink` | `destination` (format from extension, or a DB URI); writes the previous step's table |
| `scrape` (Pro) | `urls` / `urls_query`, `pages = {from, to}`, `follow = {xpath, max_depth, same_host}`, `max_pages`, `rate_limit`, `concurrency`, `respect_robots`, `cache`, `max_error_pct`, `user_agent`, `headers`, `retries`, `tls_verify`, `ca_bundle` |

HTTPS certificates are verified against the system CA bundle (`$SSL_CERT_FILE`, or the usual
`/etc/ssl/...` locations). Set `ca_bundle = "/path/ca.pem"` for a private CA, or `tls_verify = false`
to skip verification.

`[config]` keys: `project_name`, `db_path` (run log, default `./logs.db`), `extensions`,
`registry`, `certify`, `certify_threshold`.

## Query certification (Pro)

Each SQL step is scored 0-100 **before it runs** against a registry of approved tables and query
patterns. Below `--certify-threshold`, the step doesn't run and the pipeline stops.

| Part | Points | Checks |
|---|---|---|
| Sources | 40 | Share of tables/files read that are certified |
| Pattern | 40 | 40 exact pattern · 25 same but literals · 15 same tables and functions |
| Hygiene | 20 | Joins, CTEs, subqueries, CASE, literals, CROSS JOIN, length |

Registry: a folder of `*.toml` files, all merged.

```toml
[registry]
name = "finance-layer"
version = "2026.10"

[[table]]
name = "orders"
sources = ["data/orders.csv"]     # ingest sources that produce it
owner = "data-eng"
status = "certified"              # certified | draft | deprecated

[[pattern]]
id = "paid_revenue"
sql_file = "patterns/paid_revenue.sql"   # or sql = """..."""
owner = "finance"
```

- A table built in the run is trusted only if its inputs were, whatever its name.
- Waive a step with `certify = false` + `certify_reason = "..."`, or `-- certify: off <reason>`
  in a SQL file. Downstream steps treat its output as uncertified.
- Ingest and sink steps aren't scored. Ingest steps decide which tables are trusted.
- Results: one line per step in the terminal, `certifications` in `--json`, the
  `step_certifications` table in `logs.db`, and a section in `qdata report`.
- `qdata docs certify` has the full reference.

## Scraping helpers

| Function | Returns |
|---|---|
| `xpath_all(html, xpath)` | `VARCHAR[]` of all matches |
| `xpath_first(html, xpath)` | first match, whitespace-cleaned |
| `page_links(html)` | `[{text, href, title, line_number}]` |
| `abs_url(page_url, href)` | absolute URL |
| `clean_text(s)` | trimmed text, `&nbsp;` and runs of whitespace collapsed, empty → NULL |
| `html_extract_tables(html)`, `html_extract_images(html)`, `read_html(glob)`, `xml_extract_text(xml, xpath)`, `read_xml(glob)` | webbed built-ins |

## Template variables

`{{YYYYMMDD}}`, `{{YYYY}}`, `{{MM}}`, `{{DD}}`, `{{HHMMSS}}`, `{{TIMESTAMP}}`, `{{ISO8601}}`,
`{{YESTERDAY_YYYYMMDD}}`, `{{date_sub(YYYYMMDD, 7)}}`, `{{date_add(YYYY-MM-01, 1, months)}}`,
`{{RUN_ID}}`, `{{PIPELINE_NAME}}`, `{{STEP_NAME}}`, and environment variables.
