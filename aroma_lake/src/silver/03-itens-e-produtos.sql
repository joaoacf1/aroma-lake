-- Silver: produtos tipados, depois itens_pedido -- quantidade negativa e
-- devolucao, nao erro, e nunca e descartada. itens_pedido faz LEFT JOIN em
-- silver.produtos (ja criado acima, no mesmo arquivo) para marcar SKU
-- descontinuado.

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.produtos')
COMMENT 'Catalogo de produtos tipado.'
AS
SELECT
  sku,
  descricao,
  categoria,
  marca,
  nota_olfativa,
  CAST(preco_tabela AS DECIMAL(18, 2)) AS preco_tabela,
  CAST(custo_unitario AS DECIMAL(18, 2)) AS custo_unitario,
  unidade,
  ativo = 'S' AS ativo,
  try_to_date(data_lancamento) AS data_lancamento,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.produtos')) AS _linhas_origem
FROM IDENTIFIER(:catalog || '.bronze.produtos');

ALTER TABLE IDENTIFIER(:catalog || '.silver.produtos') ALTER COLUMN data_lancamento
  COMMENT 'try_to_date; fica NULL quando a bronze ja trouxe vazio.';

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.itens_pedido')
COMMENT 'Itens de pedido tipados. Quantidade negativa e devolucao (sinalizada, nao descartada).'
AS
WITH tipado AS (
  SELECT
    i.item_id,
    i.pedido_id,
    i.sku,
    try_cast(i.quantidade AS INT) AS quantidade,
    CAST(i.preco_praticado AS DECIMAL(18, 2)) AS preco_praticado,
    CAST(i.desconto_pct AS DECIMAL(18, 2)) AS desconto_pct,
    CAST(i.valor_bruto AS DECIMAL(18, 2)) AS valor_bruto,
    p.ativo AS produto_ativo
  FROM IDENTIFIER(:catalog || '.bronze.itens_pedido') AS i
  LEFT JOIN IDENTIFIER(:catalog || '.silver.produtos') AS p
    ON i.sku = p.sku
)
SELECT
  item_id,
  pedido_id,
  sku,
  quantidade,
  abs(quantidade) AS quantidade_abs,
  quantidade < 0 AS devolucao,
  preco_praticado,
  desconto_pct,
  valor_bruto,
  NOT coalesce(produto_ativo, true) AS sku_descontinuado,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.itens_pedido')) AS _linhas_origem
FROM tipado;

ALTER TABLE IDENTIFIER(:catalog || '.silver.itens_pedido') ALTER COLUMN devolucao
  COMMENT 'quantidade < 0 na origem: e devolucao, nao erro. A linha nunca e descartada.';
ALTER TABLE IDENTIFIER(:catalog || '.silver.itens_pedido') ALTER COLUMN sku_descontinuado
  COMMENT 'true quando o produto do item nao esta mais ativo em silver.produtos.';

ALTER TABLE IDENTIFIER(:catalog || '.silver.itens_pedido')
  ADD CONSTRAINT quantidade_abs_positiva CHECK (quantidade_abs > 0);
