# Ingest recipes

Ingest steps are `CREATE OR REPLACE TABLE <name> AS SELECT … FROM <reader>`. DuckDB picks the
reader from the file extension, so `FROM 'data/x.csv'` usually works. Use the explicit reader
when you need options.

## Files

```sql
-- CSV / TSV: auto-detects delimiter, header and types
CREATE OR REPLACE TABLE orders AS
SELECT * FROM read_csv('./data/orders.csv');

-- Force types or fix a bad guess (e.g. leading-zero IDs read as integers)
CREATE OR REPLACE TABLE customers AS
SELECT * FROM read_csv('./data/customers.csv',
    types = {'customer_id': 'VARCHAR', 'signup_date': 'DATE'});

-- European CSV: semicolon delimiter, comma decimals, day-first dates
SELECT * FROM read_csv('./data/x.csv', delim = ';', decimal_separator = ',', dateformat = '%d/%m/%Y');

-- Many files with the same layout; filename column records where each row came from
SELECT * FROM read_csv('./data/daily/*.csv', filename = true, union_by_name = true);

-- Parquet (one file or a glob)
SELECT * FROM read_parquet('./data/events/*.parquet');

-- JSON array or newline-delimited JSON
SELECT * FROM read_json('./data/events.jsonl');
-- Nested fields: dot access, or unnest lists
SELECT e.id, e.user.name AS user_name, unnest(e.items) AS item FROM read_json('./data/e.json') e;

-- Excel (DuckDB excel extension). Test it first with --preview: if read_xlsx is not
-- found, the extension isn't loaded in this install; ask the user for a CSV export instead.
SELECT * FROM read_xlsx('./data/budget.xlsx', sheet = 'FY26', header = true);
```

Profile with `qdata exec "DESCRIBE FROM read_csv('./data/x.csv')"` using the same options
you will put in the step, so the profile matches what the step sees.

## URLs

A JSON, CSV or Parquet URL can go straight into `FROM 'https://…'` in SQL mode. For an HTML
page, a crawl, a custom `user_agent` or a private CA, use a TOML ingest or scrape step — see
the base `qdata` skill.

## Databases

MySQL and Postgres ingest go through a TOML step:

```toml
[[steps]]
name = "load_orders"
type = "ingest"
source = "postgres://{{ENV:PG_USER}}:{{ENV:PG_PASSWORD}}@db.internal:5432/shop?table=orders&schema=public"
output_table = "orders"
```

URI forms: `mysql://[user[:password]@]host[:port]/database?table=name` and
`postgres://[user[:password]@]host[:port]/database?table=name[&schema=schema]`. Keep
credentials in environment variables (`{{ENV:NAME}}`, see the base skill's
`references/templating.md`), never in the file.

## Common type fixes in the first transform

```sql
CREATE OR REPLACE TABLE orders_clean AS
SELECT
    order_id,
    TRY_CAST(amount AS DECIMAL(12,2))                      AS amount,      -- NULL instead of failing
    TRY_STRPTIME(order_date, '%d/%m/%Y')::DATE             AS order_date,
    NULLIF(TRIM(status), '')                                AS status,
    LOWER(TRIM(email))                                      AS email
FROM orders;
```

Follow a `TRY_CAST` with a validate step that returns the rows where the cast produced NULL
from a non-NULL input, so bad values are reported instead of silently dropped.
