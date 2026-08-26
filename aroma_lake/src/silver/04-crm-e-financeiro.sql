-- Silver: vendedores, carteira, oportunidades, visitas, pagamentos, estoque.
-- vendedores vem primeiro porque carteira faz LEFT JOIN nele para expor
-- carteiras vigentes de vendedor ja desligado (o dado NAO e corrigido, so
-- exposto). Nenhuma destas seis tabelas tem ADD CONSTRAINT -- o prompt so
-- pede contrato em clientes/pedidos/itens_pedido (ja em outros arquivos).

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.vendedores')
COMMENT 'Vendedores tipados.'
AS
SELECT
  vendedor_id,
  nome,
  regiao,
  uf,
  try_to_date(data_admissao) AS data_admissao,
  try_to_date(data_desligamento) AS data_desligamento,
  CAST(meta_mensal AS DECIMAL(18, 2)) AS meta_mensal,
  try_to_date(data_desligamento) IS NOT NULL AS desligado,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.vendedores')) AS _linhas_origem
FROM IDENTIFIER(:catalog || '.bronze.vendedores');

ALTER TABLE IDENTIFIER(:catalog || '.silver.vendedores') ALTER COLUMN desligado
  COMMENT 'data_desligamento IS NOT NULL.';

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.carteira')
COMMENT 'Carteira cliente-vendedor. vigente respeita data_fim E desligamento do vendedor; orfao_vendedor_desligado EXPOE o caso em que a carteira parece vigente mas o vendedor ja saiu.'
AS
WITH c AS (
  SELECT
    carteira_id,
    cliente_id,
    vendedor_id,
    try_to_date(data_inicio) AS data_inicio,
    try_to_date(data_fim) AS data_fim
  FROM IDENTIFIER(:catalog || '.bronze.carteira')
),
v AS (
  SELECT vendedor_id, desligado FROM IDENTIFIER(:catalog || '.silver.vendedores')
)
SELECT
  c.carteira_id,
  c.cliente_id,
  c.vendedor_id,
  c.data_inicio,
  c.data_fim,
  (c.data_fim IS NULL OR c.data_fim >= current_date()) AND NOT coalesce(v.desligado, false) AS vigente,
  (c.data_fim IS NULL OR c.data_fim >= current_date()) AND coalesce(v.desligado, false) AS orfao_vendedor_desligado,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.carteira')) AS _linhas_origem
FROM c
LEFT JOIN v ON c.vendedor_id = v.vendedor_id;

ALTER TABLE IDENTIFIER(:catalog || '.silver.carteira') ALTER COLUMN vigente
  COMMENT 'data_fim ainda nao passou E o vendedor nao esta desligado.';
ALTER TABLE IDENTIFIER(:catalog || '.silver.carteira') ALTER COLUMN orfao_vendedor_desligado
  COMMENT 'Carteira parece vigente pela data, mas o vendedor ja foi desligado -- o dado nao e corrigido, essa coluna so expoe o problema para o gestor.';

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.oportunidades')
COMMENT 'Oportunidades tipadas. Etapas de fechamento na origem sao Fechado ganho / Fechado perdido.'
AS
SELECT
  oportunidade_id,
  cliente_id,
  vendedor_id,
  origem,
  try_to_date(data_abertura) AS data_abertura,
  etapa,
  try_cast(probabilidade_pct AS INT) AS probabilidade_pct,
  CAST(valor_estimado AS DECIMAL(18, 2)) AS valor_estimado,
  try_to_date(data_fechamento) AS data_fechamento,
  try_cast(ciclo_dias AS INT) AS ciclo_dias,
  motivo_perda,
  etapa = 'Fechado ganho' AS ganha,
  etapa = 'Fechado perdido' AS perdida,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.oportunidades')) AS _linhas_origem
FROM IDENTIFIER(:catalog || '.bronze.oportunidades');

ALTER TABLE IDENTIFIER(:catalog || '.silver.oportunidades') ALTER COLUMN ganha
  COMMENT 'etapa = ''Fechado ganho'' (confirmado por SELECT DISTINCT etapa antes de escrever -- nao e ''Ganha'').';
ALTER TABLE IDENTIFIER(:catalog || '.silver.oportunidades') ALTER COLUMN perdida
  COMMENT 'etapa = ''Fechado perdido'' (confirmado por SELECT DISTINCT etapa antes de escrever -- nao e ''Perdida'').';

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.visitas')
COMMENT 'Visitas de vendedor tipadas.'
AS
SELECT
  visita_id,
  cliente_id,
  vendedor_id,
  try_to_date(data_visita) AS data_visita,
  resultado,
  try_cast(duracao_min AS INT) AS duracao_min,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.visitas')) AS _linhas_origem
FROM IDENTIFIER(:catalog || '.bronze.visitas');

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.pagamentos')
COMMENT 'Pagamentos tipados.'
AS
SELECT
  pagamento_id,
  pedido_id,
  forma_pagamento,
  try_cast(parcelas AS INT) AS parcelas,
  CAST(valor AS DECIMAL(18, 2)) AS valor,
  CAST(taxa_pct AS DECIMAL(18, 2)) AS taxa_pct,
  CAST(valor_liquido AS DECIMAL(18, 2)) AS valor_liquido,
  try_to_date(data_vencimento) AS data_vencimento,
  try_to_date(data_pagamento) AS data_pagamento,
  status_pagamento,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.pagamentos')) AS _linhas_origem
FROM IDENTIFIER(:catalog || '.bronze.pagamentos');

CREATE OR REPLACE TABLE IDENTIFIER(:catalog || '.silver.estoque')
COMMENT 'Snapshots diarios de estoque. ruptura e recalculada a partir de saldo, nao copiada da origem.'
AS
SELECT
  try_to_date(data_snapshot) AS data_snapshot,
  sku,
  try_cast(saldo AS INT) AS saldo,
  try_cast(saldo AS INT) = 0 AS ruptura,
  current_timestamp() AS _processado_em,
  (SELECT count(*) FROM IDENTIFIER(:catalog || '.bronze.estoque')) AS _linhas_origem
FROM IDENTIFIER(:catalog || '.bronze.estoque');

ALTER TABLE IDENTIFIER(:catalog || '.silver.estoque') ALTER COLUMN ruptura
  COMMENT 'Recalculada como saldo = 0; o valor de ruptura que veio na origem e ignorado de proposito.';
