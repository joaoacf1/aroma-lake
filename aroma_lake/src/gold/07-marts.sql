-- Gold: um mart por diretoria, todos sobre o MESMO fato (gold.fato_vendas)
-- ou, no caso do financeiro, sobre silver.pagamentos. O que separa um mart
-- do outro e a dimensao dominante e as metricas, nunca uma tabela base
-- diferente -- por isso os tres somam igual (teste 8 confere isso).

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.mart_vendas_por_vendedor')
COMMENT 'Mart comercial. Grao: vendedor x mes. Sobre gold.fato_vendas.'
AS
WITH agregado AS (
  SELECT
    vendedor_id,
    ano,
    mes,
    sum(receita) AS receita,
    sum(margem) AS margem,
    count(DISTINCT cliente_id) AS clientes_atendidos,
    count(DISTINCT pedido_id) AS pedidos
  FROM IDENTIFIER(:catalog || '.gold.fato_vendas')
  GROUP BY vendedor_id, ano, mes
)
SELECT
  a.vendedor_id,
  a.ano,
  a.mes,
  a.receita,
  a.margem,
  v.meta_mensal AS meta,
  round(100 * a.receita / v.meta_mensal, 1) AS atingimento_pct,
  a.clientes_atendidos,
  round(a.receita / a.pedidos, 2) AS ticket_medio,
  current_timestamp() AS _processado_em
FROM agregado a
LEFT JOIN IDENTIFIER(:catalog || '.gold.dim_vendedor') v ON v.vendedor_id = a.vendedor_id;

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.mart_produto_performance')
COMMENT 'Mart de produto. Grao: SKU x mes. Sobre gold.fato_vendas. Curva ABC por receita acumulada dentro de cada mes.'
AS
WITH agregado AS (
  SELECT
    sku,
    ano,
    mes,
    sum(receita) AS receita,
    sum(margem) AS margem,
    sum(quantidade) AS quantidade
  FROM IDENTIFIER(:catalog || '.gold.fato_vendas')
  GROUP BY sku, ano, mes
),
ranqueado AS (
  SELECT
    *,
    sum(receita) OVER (
      PARTITION BY ano, mes ORDER BY receita DESC
      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS receita_acumulada,
    sum(receita) OVER (PARTITION BY ano, mes) AS receita_total_mes
  FROM agregado
)
SELECT
  sku,
  ano,
  mes,
  receita,
  margem,
  round(100 * margem / receita, 1) AS margem_pct,
  quantidade,
  CASE
    WHEN receita_acumulada / receita_total_mes <= 0.8 THEN 'A'
    WHEN receita_acumulada / receita_total_mes <= 0.95 THEN 'B'
    ELSE 'C'
  END AS curva_abc,
  current_timestamp() AS _processado_em
FROM ranqueado;

ALTER TABLE IDENTIFIER(:catalog || '.gold.mart_produto_performance') ALTER COLUMN curva_abc
  COMMENT 'Classificacao ABC por receita acumulada dentro do mes (A ate 80%, B ate 95%, C o resto) -- SKUs que mais importam para o mes, nao um valor fixo por produto.';

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.mart_financeiro_recebimento')
COMMENT 'Mart financeiro. Grao: mes de vencimento. Sobre silver.pagamentos.'
AS
SELECT
  year(data_vencimento) AS ano,
  month(data_vencimento) AS mes,
  sum(valor) AS valor_a_receber,
  sum(valor_liquido) FILTER (WHERE status_pagamento IN ('Pago', 'Pago com atraso')) AS recebido,
  avg(datediff(data_pagamento, data_vencimento)) FILTER (WHERE data_pagamento IS NOT NULL) AS atraso_medio_dias,
  sum(valor - valor_liquido) FILTER (WHERE status_pagamento IN ('Pago', 'Pago com atraso')) AS custo_taxa,
  current_timestamp() AS _processado_em
FROM IDENTIFIER(:catalog || '.silver.pagamentos')
GROUP BY year(data_vencimento), month(data_vencimento);

ALTER TABLE IDENTIFIER(:catalog || '.gold.mart_financeiro_recebimento') ALTER COLUMN valor_a_receber
  COMMENT 'Soma de valor (bruto, antes da taxa) de todos os pagamentos com vencimento no mes, recebidos ou nao.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.mart_financeiro_recebimento') ALTER COLUMN recebido
  COMMENT 'Soma de valor_liquido dos pagamentos efetivamente recebidos (status Pago ou Pago com atraso).';
ALTER TABLE IDENTIFIER(:catalog || '.gold.mart_financeiro_recebimento') ALTER COLUMN atraso_medio_dias
  COMMENT 'Media de (data_pagamento - data_vencimento) entre os pagamentos recebidos. Negativo significa pago adiantado, em media.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.mart_financeiro_recebimento') ALTER COLUMN custo_taxa
  COMMENT 'Soma de (valor - valor_liquido) dos pagamentos recebidos: quanto a forma de pagamento custou em taxa.';
