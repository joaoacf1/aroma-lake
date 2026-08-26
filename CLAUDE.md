# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository layout

This repo has two parts:

- `aroma_lake/` — a Databricks Declarative Automation Bundle (DAB) project, generated from the `default-python` bundle template. This is where all code, jobs, and pipeline resources live.
- `data/` — raw source CSVs (`data/erp/*` and `data/crm/*`) for a fictional B2B perfume distributor. These are not yet part of any bundle resource; they represent the "raw" data a pipeline in `aroma_lake/` is meant to ingest (typically by uploading to a Unity Catalog Volume and building bronze/silver/gold tables from there).

**Current state:** the full medallion pipeline is implemented, raw through gold (10 job tasks), plus a commercial AI/BI dashboard deployed as a bundle resource. Raw CSVs land in a Unity Catalog Volume and get verified (`raw_conferencia`); bronze loads them untouched as Delta/STRING (`bronze_ingestao`); silver cleans, types, deduplicates and adds `CHECK` constraints as data contracts (4 tasks, run in parallel); gold models the silver tables for consumption — 4 conformed dimensions, one `fato_vendas` fact table (grain: order line item), 3 department-facing marts, and 9 data-quality tests that abort the job via `raise_error()` if a rule is violated (`gold_dimensoes` → `gold_fato_vendas` → `gold_marts` → `testes`). Each target deploys to its own catalog (`aroma_lake_dev` / `aroma_lake`, see below).

All bundle commands below must be run from `aroma_lake/`, not the repo root.

## Commands

Run from `aroma_lake/`:

```bash
uv sync --dev                              # install dependencies (requires the uv package manager)
uv run pytest                              # run all tests
uv run pytest tests/path_to_test.py::test_name   # run a single test
uv run ruff check .                        # lint (line-length 120, configured in pyproject.toml)

databricks bundle validate --target dev    # validate bundle config (target defaults to dev)
databricks bundle deploy --target dev      # deploy a dev copy
databricks bundle deploy --target prod     # deploy the production copy
databricks bundle run aroma_lake_pipeline  # run the deployed job

bash scripts/criar-catalogo.sh <profile> <catalog>  # create the UC catalog (run once, before first deploy)
bash scripts/subir-raw.sh <profile> <catalog>       # upload data/erp + data/crm to the bronze.raw volume
```

Deploy order matters: the catalog must exist before `bundle deploy` creates schemas/volume in it, and the volume must exist before `subir-raw.sh` uploads into it — `criar-catalogo.sh` → `bundle deploy` → `subir-raw.sh` → `bundle run aroma_lake_pipeline`.

Tests use Databricks Connect (`aroma_lake/tests/conftest.py`), not local Spark — `uv run pytest` needs a live Databricks connection (falls back to serverless compute if no cluster/profile compute is configured) and will fail without one.

## Architecture notes

- **`tests/conftest.py`** provides two fixtures for the test suite: `spark` (a `DatabricksSession`, connected via Databricks Connect) and `load_fixture(filename)`, which loads a JSON or CSV file from `aroma_lake/fixtures/` into a Spark DataFrame. New tests that need data should add a fixture file under `fixtures/` and load it through `load_fixture` rather than hardcoding data inline.
- **`resources/*.yml`** is where jobs/pipelines/schemas/volumes get defined as bundle resources; `databricks.yml` includes it wholesale (`include: - resources/*.yml`). Any new resource is added as a YAML file here, not by editing `databricks.yml` directly. `resources/catalog.yml` defines the `bronze`/`silver`/`gold` schemas and the `bronze.raw` volume; `resources/pipeline.job.yml` defines the `aroma_lake_pipeline` job.
- **Catalog is not a bundle resource** — DABs has no `catalogs` resource type, so the catalog itself is created imperatively by `scripts/criar-catalogo.sh` (`CREATE CATALOG IF NOT EXISTS` via a SQL warehouse) before the first `bundle deploy`, not managed by the bundle.
- **`databricks.yml` targets**: `dev` (default) and `prod` (`mode: production`, fixed `root_path` under the owning user's workspace folder, explicit `CAN_MANAGE` permission grant) each set their own `catalog` variable — `aroma_lake_dev` and `aroma_lake` respectively — so dev/prod isolation happens via separate catalogs. **`dev` deliberately does not use `mode: development`**: that mode prefixes deployed resource names, including UC schema names, which would break the fixed `bronze`/`silver`/`gold` names referenced throughout the code. Scheduled-trigger pausing in dev is set explicitly instead, via `presets.trigger_pause_status: PAUSED`. Keep this in mind before reintroducing `mode: development` on the dev target. `warehouse_id` is a top-level variable resolved by `lookup: { warehouse: 'Serverless Starter Warehouse' }` (same warehouse for both targets, since both use the same workspace).
- **`src/raw/conferencia.py`** is a serverless notebook task (job: `raw_conferencia` in `resources/pipeline.job.yml`) that verifies the 10 expected CSVs landed in `{catalog}.bronze.raw` and records size/row counts into `{catalog}.bronze._raw_arquivos`; it raises and halts the job if a file is missing or empty.
- **`src/bronze/ingestao.py`** loads each raw CSV as-is into `{catalog}.bronze.{table}` (all columns STRING, no cleaning) and fails the job if a table's row count doesn't match the latest count recorded in `_raw_arquivos`.
- **`src/silver/*.sql`** (`01-clientes.sql`, `02-pedidos.sql`, `03-itens-e-produtos.sql`, `04-crm-e-financeiro.sql`) run as `sql_task` jobs on a SQL warehouse, not notebooks — they clean/type the bronze tables into `{catalog}.silver.*` and declare `ALTER TABLE ... ADD CONSTRAINT ... CHECK` contracts on 3 of the tables. Because `sql_task` doesn't interpolate a Python f-string like the notebooks do, every table reference in these files uses `IDENTIFIER(:catalog || '.silver.x')` / `IDENTIFIER(:catalog || '.bronze.x')`, with `catalog` passed in via `sql_task.parameters` in `resources/pipeline.job.yml` — this is what makes the same SQL file correct for both the `aroma_lake_dev` and `aroma_lake` catalogs. Always use `try_to_date`, never `to_date`/`date_trunc` on a raw string column: ANSI mode is on in this workspace, so a malformed date aborts the query instead of returning `NULL`. Business decisions worth knowing before touching this layer: cancelled orders and returned line items are flagged, never dropped (`cancelado`, `devolucao`); duplicate customer records (same CNPJ) are deduplicated keeping the oldest, with discarded IDs kept in `cliente_ids_duplicados` for traceability; `carteira.orfao_vendedor_desligado` intentionally exposes a data-quality issue (an active assignment to a terminated rep) rather than silently fixing it.
- **`src/gold/*.sql`** (`05-dimensoes.sql`, `06-fato-vendas.sql`, `07-marts.sql`, `08-testes.sql`) follow the same `sql_task` + `IDENTIFIER(:catalog || ...)` convention as silver, and read **only from silver, never from bronze**. `gold.fato_vendas` has grain "one row per order line item", excludes cancelled orders but *keeps* returns (negative quantity/receita, flagged `devolucao`) — that inclusion is deliberate, see the contract comment at the top of `06-fato-vendas.sql`. Because silver dedups `clientes` by CNPJ (see above), any join from `pedidos.cliente_id` to `silver.clientes` must first resolve through the `cliente_id_original → cliente_id` map built from `cliente_ids_duplicados` (repeated as a CTE in both `05-dimensoes.sql` and `06-fato-vendas.sql`) — 36 non-cancelled orders in this dataset reference a discarded duplicate id, and skipping this resolution breaks the "no orphan cliente_id in gold" test. `08-testes.sql` runs 9 checks, each `raise_error()`-ing inside a `CASE` when a rule is violated (a bare `raise_error()` doesn't type-check outside `CASE ... ELSE`), which aborts that statement and fails the task/job — fix the transformation, never the test, when one fails. **Avoid correlated `NOT EXISTS` subqueries combined via `UNION ALL`** in these SQL files: two or more decorrelated anti-join subqueries unioned together reliably trigger a Catalyst `INTERNAL_ERROR` during query optimization on this workspace; `LEFT ANTI JOIN` produces the same result without the bug (see the orphan-check tests in `08-testes.sql`).
- **`resources/dashboard-comercial.lvdash.json`** + **`resources/dashboard.dashboard.yml`** — an AI/BI (Lakeview) dashboard over `gold.fato_vendas`, deployed and auto-published by `bundle deploy` like any other resource (confirmed via `databricks lakeview get-published`; no separate `lakeview publish` needed). Queries inside the JSON use **bare table names** (`FROM fato_vendas`, never `gold.fato_vendas`) — `dataset_catalog`/`dataset_schema` in the `.dashboard.yml` fill those in at deploy time, so a hardcoded prefix silently breaks portability across `aroma_lake_dev`/`aroma_lake`. Two datasets, deliberately: `ds_fato_vendas` (row-level, backs the 4 KPI counters + trend line + 3 bar charts + the ano/segmento/cidade filters — sharing one dataset is what makes clicking a bar cross-filter the rest of the page) and `ds_top_clientes` (a separate, pre-aggregated `GROUP BY ... LIMIT 20` dataset for the table — a Top-N cut needs pre-aggregation, so it can't share the row-level dataset, and isn't reached by the global filters). Reusable metrics (`Total Receita`, `Total Margem`, `Pedidos`, `Ticket Medio`, `Margem %`) are declared once via `dataset.columns[]` and referenced with `MEASURE(...)` in every widget, so no two widgets can show a different number for the same metric. **A dataset-level measure's `displayName` must not collide (case-insensitively) with a raw column selected in the same dataset's `queryLines`** — e.g. a measure named `Receita` defined as `SUM(\`receita\`)` in a dataset that also `SELECT`s a raw `receita` column fails at query time with `BAD_REQUEST: Circular reference detected in calculated field: receita`, because SQL identifiers are case-insensitive and the engine resolves `SUM(\`receita\`)` back to the measure itself. This only surfaces when a widget actually runs the query (`bundle deploy`/`bundle validate` do not catch it) — hence the `Total ` prefix on `Total Receita`/`Total Margem` here. Watch for the same trap in any `query.orders` clause that sorts by `MEASURE(...)` — it must reference the current (possibly renamed) measure name too.
- **`AGENTS.md`** (imported by `aroma_lake/CLAUDE.md`) instructs agents working in that bundle to read the `databricks-core` skill before taking any action there — it covers CLI auth/profile selection and the deploy workflow. Follow that instruction when doing bundle work.

## Data model (`data/`)

Two source systems, joined through `cliente_id` / `vendedor_id` / `sku` / `pedido_id`:

- **ERP** (`data/erp/`): `produtos.csv` (sku catalog: categoria, marca, nota_olfativa, preco_tabela, custo_unitario), `pedidos.csv` (orders: cliente_id, vendedor_id, canal, status, valor_total), `itens_pedido.csv` (order line items, keyed by pedido_id + sku), `pagamentos.csv` (payments per pedido_id, with forma_pagamento/status_pagamento), `estoque.csv` (daily stock snapshots per sku: saldo, ruptura).
- **CRM** (`data/crm/`): `clientes.csv` (customers: cnpj, segmento, cidade/uf), `vendedores.csv` (sales reps: regiao, meta_mensal), `carteira.csv` (customer↔rep assignment over time), `oportunidades.csv` (sales pipeline: etapa, probabilidade_pct, valor_estimado), `visitas.csv` (rep visit log per customer).

Row counts range from ~40 (`vendedores.csv`) to ~198k (`itens_pedido.csv`); total dataset is ~15 MB.
