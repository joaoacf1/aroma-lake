-- Silver: pedidos tipados. Cancelamento vira flag (nao descarta a linha);
-- valor_liquido zera so quando cancelado -- devolucao legitima pode deixar
-- o pedido negativo, e isso fica.

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.pedidos')
COMMENT 'Pedidos tipados; cancelamento e devolucao ficam sinalizados, nunca descartados.'
AS
WITH tipado AS (
  SELECT
    pedido_id,
    cliente_id,
    vendedor_id,
    coalesce(try_to_date(data_pedido), try_to_date(data_pedido, 'dd/MM/yyyy')) AS data_pedido,
    canal,
    status,
    CAST(valor_total AS DECIMAL(18, 2)) AS valor_total,
    status = 'Cancelado' AS cancelado
  FROM IDENTIFIER(:catalog || '.bronze.pedidos')
)
SELECT
  pedido_id,
  cliente_id,
  vendedor_id,
  data_pedido,
  canal,
  status,
  valor_total,
  cancelado,
  CASE WHEN cancelado THEN CAST(0 AS DECIMAL(18, 2)) ELSE valor_total END AS valor_liquido,
  year(data_pedido) AS ano,
  month(data_pedido) AS mes,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.pedidos')) AS _linhas_origem
FROM tipado;

ALTER TABLE IDENTIFIER(:catalog || '.silver.pedidos') ALTER COLUMN data_pedido
  COMMENT 'Convertido de ISO ou dd/MM/yyyy via try_to_date duplo (ANSI mode aborta com to_date em data malformada).';
ALTER TABLE IDENTIFIER(:catalog || '.silver.pedidos') ALTER COLUMN cancelado
  COMMENT 'status = ''Cancelado''.';
ALTER TABLE IDENTIFIER(:catalog || '.silver.pedidos') ALTER COLUMN valor_liquido
  COMMENT 'Zero quando cancelado, valor_total caso contrario. Pode ficar negativo quando ha devolucao -- e legitimo, nao e sujeira.';

ALTER TABLE IDENTIFIER(:catalog || '.silver.pedidos')
  ADD CONSTRAINT data_pedido_not_null CHECK (data_pedido IS NOT NULL);
ALTER TABLE IDENTIFIER(:catalog || '.silver.pedidos')
  ADD CONSTRAINT pedido_cancelado_zerado CHECK (NOT cancelado OR valor_liquido = 0);
