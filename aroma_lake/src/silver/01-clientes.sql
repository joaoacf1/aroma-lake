-- Silver: clientes limpos, CNPJ normalizado, deduplicados por CNPJ mantendo
-- o cadastro mais antigo. Os cliente_id descartados ficam em
-- cliente_ids_duplicados: pedidos antigos continuam apontando para eles.
--
-- :catalog vem do sql_task.parameters (databricks.yml separa dev/prod em
-- catalogos diferentes, entao o nome do catalogo nao pode ser hardcoded aqui).

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.clientes')
COMMENT 'Clientes limpos e deduplicados por CNPJ (mantem o cadastro mais antigo).'
AS
WITH normalizado AS (
  SELECT
    cliente_id,
    lpad(regexp_replace(trim(cnpj), '[^0-9]', ''), 14, '0') AS cnpj,
    initcap(regexp_replace(trim(razao_social), '\\s+', ' ')) AS razao_social,
    segmento,
    cidade,
    uf,
    bairro,
    coalesce(try_to_date(data_cadastro), try_to_date(data_cadastro, 'dd/MM/yyyy')) AS data_cadastro,
    ativo = 'S' AS ativo
  FROM IDENTIFIER(:catalog || '.bronze.clientes')
),
ranqueado AS (
  SELECT
    *,
    row_number() OVER (PARTITION BY cnpj ORDER BY data_cadastro ASC, cliente_id ASC) AS rn,
    collect_list(cliente_id) OVER (PARTITION BY cnpj) AS todos_ids
  FROM normalizado
)
SELECT
  cliente_id,
  cnpj,
  razao_social,
  segmento,
  cidade,
  uf,
  bairro,
  data_cadastro,
  ativo,
  CASE WHEN size(todos_ids) > 1 THEN filter(todos_ids, x -> x <> cliente_id) END AS cliente_ids_duplicados,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.clientes')) AS _linhas_origem
FROM ranqueado
WHERE rn = 1;

ALTER TABLE IDENTIFIER(:catalog || '.silver.clientes') ALTER COLUMN cnpj
  COMMENT 'Normalizado para 14 digitos numericos (trim + regexp_replace + lpad); nunca convertido para numero.';
ALTER TABLE IDENTIFIER(:catalog || '.silver.clientes') ALTER COLUMN razao_social
  COMMENT 'Padronizado com initcap; espacos duplicados colapsados.';
ALTER TABLE IDENTIFIER(:catalog || '.silver.clientes') ALTER COLUMN data_cadastro
  COMMENT 'Convertido de ISO ou dd/MM/yyyy (bronze mistura os dois formatos) via try_to_date duplo.';
ALTER TABLE IDENTIFIER(:catalog || '.silver.clientes') ALTER COLUMN cliente_ids_duplicados
  COMMENT 'cliente_id de cadastros duplicados do mesmo CNPJ, descartados ao manter o mais antigo; preservados porque pedidos antigos apontam para eles.';

ALTER TABLE IDENTIFIER(:catalog || '.silver.clientes')
  ADD CONSTRAINT cnpj_14 CHECK (length(cnpj) = 14);
ALTER TABLE IDENTIFIER(:catalog || '.silver.clientes')
  ADD CONSTRAINT data_cadastro_not_null CHECK (data_cadastro IS NOT NULL);
