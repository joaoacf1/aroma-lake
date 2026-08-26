-- Gold: quatro dimensoes conformadas. Le so da silver, nunca da bronze.
--
-- dim_cliente usa um mapa cliente_id_original -> cliente_id porque a
-- deduplicacao da silver (prompt 3) descarta cliente_id duplicados e
-- guarda os descartados em cliente_ids_duplicados: pedidos antigos ainda
-- apontam para o id descartado (36 pedidos nao cancelados, nesta base).
-- Sem resolver isso aqui, o teste 7 (cliente_id sem orfao) do prompt 4
-- falharia de verdade. O mesmo mapa e reconstruido em 06-fato-vendas.sql.

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.dim_cliente')
COMMENT 'Uma linha por cliente (ja deduplicado), com historico de pedidos nao cancelados.'
AS
WITH mapa_cliente AS (
  SELECT cliente_id AS cliente_id_original, cliente_id
  FROM IDENTIFIER(:catalog || '.silver.clientes')
  UNION ALL
  SELECT explode(cliente_ids_duplicados) AS cliente_id_original, cliente_id
  FROM IDENTIFIER(:catalog || '.silver.clientes')
  WHERE cliente_ids_duplicados IS NOT NULL
),
pedidos_resolvidos AS (
  SELECT m.cliente_id, p.pedido_id, p.data_pedido, p.valor_liquido
  FROM IDENTIFIER(:catalog || '.silver.pedidos') p
  JOIN mapa_cliente m ON m.cliente_id_original = p.cliente_id
  WHERE NOT p.cancelado
),
agregado AS (
  SELECT
    cliente_id,
    min(data_pedido) AS data_primeiro_pedido,
    max(data_pedido) AS data_ultimo_pedido,
    count(DISTINCT pedido_id) AS total_pedidos,
    sum(valor_liquido) AS receita_acumulada
  FROM pedidos_resolvidos
  GROUP BY cliente_id
)
SELECT
  c.cliente_id,
  c.segmento,
  c.cidade,
  c.uf,
  c.data_cadastro,
  a.data_primeiro_pedido,
  a.data_ultimo_pedido,
  coalesce(a.total_pedidos, 0) AS total_pedidos,
  coalesce(a.receita_acumulada, CAST(0 AS DECIMAL(18, 2))) AS receita_acumulada,
  datediff(current_date(), a.data_ultimo_pedido) AS dias_sem_comprar,
  current_timestamp() AS _processado_em
FROM IDENTIFIER(:catalog || '.silver.clientes') c
LEFT JOIN agregado a ON a.cliente_id = c.cliente_id;

ALTER TABLE IDENTIFIER(:catalog || '.gold.dim_cliente') ALTER COLUMN dias_sem_comprar
  COMMENT 'Dias entre hoje e o ultimo pedido nao cancelado. Relativo a data de execucao: deriva a cada run, nao e um valor fixo.';

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.dim_produto')
COMMENT 'Uma linha por SKU.'
AS
SELECT
  sku,
  marca,
  categoria,
  nota_olfativa,
  custo_unitario,
  preco_tabela,
  data_lancamento,
  NOT ativo AS descontinuado,
  current_timestamp() AS _processado_em
FROM IDENTIFIER(:catalog || '.silver.produtos');

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.dim_vendedor')
COMMENT 'Uma linha por vendedor.'
AS
SELECT
  vendedor_id,
  nome,
  regiao,
  meta_mensal,
  NOT desligado AS ativo,
  current_timestamp() AS _processado_em
FROM IDENTIFIER(:catalog || '.silver.vendedores');

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.dim_calendario')
COMMENT 'Uma linha por dia, cobrindo o periodo de silver.pedidos.data_pedido (calculado dinamicamente, nao fixo).'
AS
WITH limites AS (
  SELECT
    date_trunc('month', min(data_pedido)) AS inicio,
    last_day(date_trunc('month', max(data_pedido))) AS fim
  FROM IDENTIFIER(:catalog || '.silver.pedidos')
)
SELECT
  data,
  year(data) AS ano,
  month(data) AS mes,
  CASE month(data)
    WHEN 1 THEN 'Janeiro' WHEN 2 THEN 'Fevereiro' WHEN 3 THEN 'Marco'
    WHEN 4 THEN 'Abril' WHEN 5 THEN 'Maio' WHEN 6 THEN 'Junho'
    WHEN 7 THEN 'Julho' WHEN 8 THEN 'Agosto' WHEN 9 THEN 'Setembro'
    WHEN 10 THEN 'Outubro' WHEN 11 THEN 'Novembro' ELSE 'Dezembro'
  END AS nome_mes,
  quarter(data) AS trimestre,
  CASE dayofweek(data)
    WHEN 1 THEN 'Domingo' WHEN 2 THEN 'Segunda-feira' WHEN 3 THEN 'Terca-feira'
    WHEN 4 THEN 'Quarta-feira' WHEN 5 THEN 'Quinta-feira' WHEN 6 THEN 'Sexta-feira'
    ELSE 'Sabado'
  END AS dia_semana,
  month(data) IN (4, 6, 10) AS mes_pico_setor,
  current_timestamp() AS _processado_em
FROM limites, LATERAL explode(sequence(inicio, fim, interval 1 day)) AS t(data);

ALTER TABLE IDENTIFIER(:catalog || '.gold.dim_calendario') ALTER COLUMN mes_pico_setor
  COMMENT 'Abril, junho e outubro sao pico de vendas do setor (decisao de negocio, nao um calculo derivado dos dados).';
