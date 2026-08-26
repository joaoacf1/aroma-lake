-- CONTRATO DE gold.fato_vendas (escrito antes do SQL, de proposito)
--
-- Granularidade : uma linha por ITEM de pedido (silver.itens_pedido).
-- Filtro        : exclui pedidos cancelados. NAO exclui devolucao.
-- Dimensoes     : item_id, pedido_id, data_pedido, ano, mes, canal,
--                 cliente_id, razao_social, segmento, cidade, vendedor_id,
--                 sku, categoria, marca, nota_olfativa.
--                 (pedido_id nao estava na lista original do prompt, mas e
--                 exigido pela propria verificacao do prompt: COUNT(*) /
--                 COUNT(DISTINCT pedido_id) roda em cima desta tabela.)
-- Metricas      : quantidade, preco_praticado, receita, custo, margem,
--                 devolucao.
--   custo   = quantidade * custo_unitario do produto
--   margem  = receita - custo
--   Devolucao entra com quantidade e receita NEGATIVAS (usa o valor
--   assinado de silver.itens_pedido.quantidade, nao quantidade_abs), com a
--   flag devolucao = true. Fica DENTRO do fato de proposito: se ficasse de
--   fora, a gold somaria R$ 103,6 mi contra R$ 102,3 mi da silver. Quem
--   quiser o bruto pede SUM(receita) FILTER (WHERE NOT devolucao).
-- Particionamento: ano, mes.
--
-- cliente_id usa o mesmo mapa cliente_id_original -> cliente_id de
-- 05-dimensoes.sql (deduplicacao da silver descarta ids que pedidos antigos
-- ainda referenciam).

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.gold.fato_vendas')
COMMENT 'Grao: uma linha por item de pedido. Exclui pedidos cancelados; inclui devolucao (quantidade/receita negativas, flag devolucao).'
PARTITIONED BY (ano, mes)
AS
WITH mapa_cliente AS (
  SELECT cliente_id AS cliente_id_original, cliente_id
  FROM IDENTIFIER(:catalog || '.silver.clientes')
  UNION ALL
  SELECT explode(cliente_ids_duplicados) AS cliente_id_original, cliente_id
  FROM IDENTIFIER(:catalog || '.silver.clientes')
  WHERE cliente_ids_duplicados IS NOT NULL
)
SELECT
  i.item_id,
  i.pedido_id,
  p.data_pedido,
  p.ano,
  p.mes,
  p.canal,
  m.cliente_id,
  c.razao_social,
  c.segmento,
  c.cidade,
  p.vendedor_id,
  i.sku,
  pr.categoria,
  pr.marca,
  pr.nota_olfativa,
  i.quantidade,
  i.preco_praticado,
  i.quantidade * i.preco_praticado AS receita,
  i.quantidade * pr.custo_unitario AS custo,
  (i.quantidade * i.preco_praticado) - (i.quantidade * pr.custo_unitario) AS margem,
  i.devolucao,
  current_timestamp() AS _processado_em
FROM IDENTIFIER(:catalog || '.silver.itens_pedido') AS i
JOIN IDENTIFIER(:catalog || '.silver.pedidos') AS p ON p.pedido_id = i.pedido_id
LEFT JOIN IDENTIFIER(:catalog || '.silver.produtos') AS pr ON pr.sku = i.sku
JOIN mapa_cliente AS m ON m.cliente_id_original = p.cliente_id
LEFT JOIN IDENTIFIER(:catalog || '.silver.clientes') AS c ON c.cliente_id = m.cliente_id
WHERE NOT p.cancelado;

ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN item_id
  COMMENT 'Identificador do item de pedido de origem; grao da tabela.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN pedido_id
  COMMENT 'Pedido ao qual o item pertence. Varios itens compartilham o mesmo pedido_id.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN data_pedido
  COMMENT 'Data em que o pedido foi feito.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN ano
  COMMENT 'Ano do pedido; coluna de particionamento.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN mes
  COMMENT 'Mes do pedido; coluna de particionamento.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN canal
  COMMENT 'Canal de venda pelo qual o pedido entrou (ex.: WhatsApp, Visita).';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN cliente_id
  COMMENT 'Cliente do pedido, ja resolvido para o cadastro sobrevivente da deduplicacao (nunca um id descartado).';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN razao_social
  COMMENT 'Razao social do cliente.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN segmento
  COMMENT 'Segmento comercial do cliente.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN cidade
  COMMENT 'Cidade do cliente.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN vendedor_id
  COMMENT 'Vendedor responsavel pelo pedido.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN sku
  COMMENT 'Produto vendido no item.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN categoria
  COMMENT 'Categoria do produto.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN marca
  COMMENT 'Marca do produto.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN nota_olfativa
  COMMENT 'Nota olfativa do produto.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN quantidade
  COMMENT 'Quantidade vendida no item. Negativa quando o item e uma devolucao.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN preco_praticado
  COMMENT 'Preco unitario efetivamente praticado no item.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN receita
  COMMENT 'quantidade * preco_praticado. Negativa em devolucao. Para o bruto vendido, filtre WHERE NOT devolucao.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN custo
  COMMENT 'quantidade * custo_unitario do produto. Negativo em devolucao, na mesma proporcao da receita.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN margem
  COMMENT 'Receita menos custo do produto. Nao considera desconto comercial nem frete.';
ALTER TABLE IDENTIFIER(:catalog || '.gold.fato_vendas') ALTER COLUMN devolucao
  COMMENT 'true quando o item e uma devolucao (quantidade negativa na origem). A linha fica no fato, nunca e descartada.';
