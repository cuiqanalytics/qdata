# Translation cheatsheet: pandas / polars / dbt → DuckDB SQL

Every ingest/transform step wraps the SQL in `CREATE OR REPLACE TABLE <name> AS …`.

## Reading

| pandas | DuckDB |
|---|---|
| `pd.read_csv(p, sep=';', dtype={'id': str}, parse_dates=['d'])` | `read_csv(p, delim=';', types={'id':'VARCHAR','d':'DATE'})` |
| `pd.read_csv(p, encoding='latin-1')` | `read_csv(p, encoding='latin-1')` |
| `pd.read_parquet(p)` | `read_parquet(p)` |
| `pd.read_excel(p, sheet_name='S')` | `read_xlsx(p, sheet='S')` (excel extension; if the function is missing, ask for a CSV export of the sheet) |
| `pd.read_json(p, lines=True)` | `read_json(p)` (auto-detects NDJSON) |
| `pd.concat([pd.read_csv(f) for f in glob('d/*.csv')])` | `read_csv('d/*.csv', union_by_name=true, filename=true)` |

## Transforming

| pandas | DuckDB SQL |
|---|---|
| `df[df.amount > 0]` | `WHERE amount > 0` |
| `df.query('a == 1 and b != "x"')` | `WHERE a = 1 AND b <> 'x'` (NULL `b` is excluded in SQL, kept in pandas) |
| `df.rename(columns={'a':'b'})` | `SELECT * RENAME (a AS b)` |
| `df.drop(columns=['a'])` | `SELECT * EXCLUDE (a)` |
| `df.assign(c=df.a * df.b)` | `SELECT *, a * b AS c` |
| `np.where(cond, x, y)` | `CASE WHEN cond THEN x ELSE y END` |
| `df.fillna({'a': 0})` | `coalesce(a, 0) AS a` |
| `df.dropna(subset=['a'])` | `WHERE a IS NOT NULL` |
| `df.astype({'a': int})` | `CAST(a AS BIGINT)` (`TRY_CAST` to get NULL instead of an error) |
| `pd.to_datetime(s, format='%d/%m/%Y')` | `strptime(s, '%d/%m/%Y')` |
| `s.str.lower().str.strip()` | `lower(trim(s))` |
| `s.str.contains('x', case=False)` | `s ILIKE '%x%'` (`regexp_matches` for regex) |
| `df.merge(o, on='k', how='left')` | `FROM df LEFT JOIN o USING (k)` |
| `df.merge(o, how='inner')` (default) | `JOIN` (inner) |
| `df.groupby('k').agg(t=('v','sum'), n=('v','size'))` | `SELECT k, sum(v) AS t, count(*) AS n … GROUP BY k` (NULL `k` forms a group in SQL; pandas drops it unless `dropna=False`) |
| `df.groupby('k').v.transform('sum')` | `sum(v) OVER (PARTITION BY k)` |
| `df.sort_values('d').groupby('k').head(1)` | `QUALIFY row_number() OVER (PARTITION BY k ORDER BY d) = 1` |
| `df.drop_duplicates(['k'], keep='last')` | `QUALIFY row_number() OVER (PARTITION BY k ORDER BY <explicit order> DESC) = 1` |
| `s.shift(1)` / `s.diff()` | `lag(s) OVER (ORDER BY …)` / `s - lag(s) OVER (…)` |
| `s.rolling(7).mean()` | `avg(s) OVER (ORDER BY d ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)` (pandas gives NaN for the first 6 rows; SQL averages what's there) |
| `s.cumsum()` | `sum(s) OVER (ORDER BY … ROWS UNBOUNDED PRECEDING)` |
| `df.ffill()` | `last_value(a IGNORE NULLS) OVER (ORDER BY …)` |
| `pd.pivot_table(df, index='r', columns='c', values='v', aggfunc='sum')` | `PIVOT df ON c USING sum(v) GROUP BY r` |
| `df.melt(id_vars=['id'])` | `UNPIVOT df ON COLUMNS(* EXCLUDE (id)) INTO NAME variable VALUE value` |
| `df.explode('items')` | `SELECT * EXCLUDE (items), unnest(items) AS items` |
| `pd.cut(s, bins=[0,10,100])` | `CASE WHEN s <= 10 THEN '(0,10]' WHEN s <= 100 THEN '(10,100]' END` |
| `s.dt.to_period('M')` | `date_trunc('month', d)` |
| `df.sample(frac=0.1, random_state=1)` | `USING SAMPLE 10% (bernoulli, 1)` |

polars maps the same way: `filter` → `WHERE`, `with_columns` → `SELECT *, …`,
`group_by().agg()` → `GROUP BY`, `join(how=…)` → the matching SQL join, `unique(subset,
keep=…)` → `QUALIFY row_number()`. polars `group_by` keeps NULL keys, like SQL.

## Writing

| pandas | DuckDB |
|---|---|
| `df.to_csv(p, index=False)` | `COPY t TO p (HEADER, DELIMITER ',')` |
| `df.to_parquet(p)` | `COPY t TO p (FORMAT PARQUET)` |
| `df.to_excel(p)` | `COPY t TO p (FORMAT XLSX)` — needs the excel extension; if it fails with `Copy Function with name xlsx does not exist`, write CSV instead and tell the user |
| one file per group | `COPY t TO 'output/by_k' (FORMAT PARQUET, PARTITION_BY (k))` |

Column order in the output follows the final `SELECT`; match the old file's order if a
consumer depends on it.

## dbt → qdata

| dbt | qdata |
|---|---|
| `models/stg_orders.sql` | `NNN_stg_orders.sql` with `CREATE OR REPLACE TABLE stg_orders AS <model SQL>` |
| `{{ ref('stg_orders') }}` | `stg_orders` |
| `{{ source('shop', 'orders') }}` | an ingest step building `orders` from the file/DB |
| `{{ var('start_date') }}` | `'{{ENV:START_DATE}}'` or a date template such as `{{date_sub(YYYYMMDD, 7)}}` |
| `{{ config(materialized='incremental') }}` + `is_incremental()` | full rebuild, or a windowed ingest with date templating |
| `unique` / `not_null` / `accepted_values` / `relationships` tests | validate steps returning the violating rows |
| seeds (`seeds/*.csv`) | ingest steps from `data/*.csv` |
| macros | inline SQL, or DuckDB `CREATE MACRO` in the first step |
