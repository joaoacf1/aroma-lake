-- Nove testes de qualidade. Cada um e um SELECT que levanta raise_error()
-- quando a condicao falha -- raise_error aborta a declaracao assim que e
-- avaliado, o que interrompe esta sql_task e, por dependencia, para o job.
-- raise_error retorna tipo NOTHING, entao ele so pode aparecer dentro do
-- ramo ELSE de um CASE WHEN, nunca sozinho.
--
-- Se um teste falhar, o certo e corrigir a transformacao que o alimenta,
-- nunca o teste.

-- 1: a receita da gold tem que ser a mesma da silver (o teste que mais importa)
SELECT CASE
  WHEN abs(
    (SELECT sum(receita) FROM IDENTIFIER(:catalog || '.gold.fato_vendas')) -
    (SELECT sum(valor_liquido) FROM IDENTIFIER(:catalog || '.silver.pedidos'))
  ) < 0.01
  THEN 'PASSOU'
  ELSE raise_error('teste 1 (receita gold = receita silver) falhou')
END AS teste_1_receita_conformada;

-- 2: CNPJ unico na silver.clientes
SELECT CASE
  WHEN (SELECT count(*) FROM IDENTIFIER(:catalog || '.silver.clientes')) =
       (SELECT count(DISTINCT cnpj) FROM IDENTIFIER(:catalog || '.silver.clientes'))
  THEN 'PASSOU'
  ELSE raise_error('teste 2 (cnpj unico em silver.clientes) falhou')
END AS teste_2_cnpj_unico;

-- 3: nenhuma data_pedido nula na silver.pedidos
SELECT CASE
  WHEN (SELECT count(*) FROM IDENTIFIER(:catalog || '.silver.pedidos') WHERE data_pedido IS NULL) = 0
  THEN 'PASSOU'
  ELSE raise_error('teste 3 (data_pedido nula em silver.pedidos) falhou')
END AS teste_3_data_pedido_nao_nula;

-- 4: receita negativa so onde devolucao = true
SELECT CASE
  WHEN (SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas') WHERE receita < 0 AND NOT devolucao) = 0
  THEN 'PASSOU'
  ELSE raise_error('teste 4 (receita negativa fora de devolucao) falhou')
END AS teste_4_receita_negativa_so_devolucao;

-- 5: volume de gold.fato_vendas dentro do esperado
SELECT CASE
  WHEN (SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas')) BETWEEN 140000 AND 250000
  THEN 'PASSOU'
  ELSE raise_error('teste 5 (volume de gold.fato_vendas fora de 140000-250000) falhou')
END AS teste_5_volume_fato;

-- 6: nenhum pedido_id em gold.fato_vendas que nao exista em silver.pedidos
--    (LEFT ANTI JOIN, nao NOT EXISTS correlacionado: combinar dois NOT
--    EXISTS correlacionados num UNION ALL mais adiante neste arquivo aciona
--    um bug conhecido do otimizador Catalyst -- INTERNAL_ERROR na fase de
--    otimizacao. LEFT ANTI JOIN da o mesmo resultado sem o bug.)
SELECT CASE
  WHEN (
    SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas') f
    LEFT ANTI JOIN IDENTIFIER(:catalog || '.silver.pedidos') p ON p.pedido_id = f.pedido_id
  ) = 0
  THEN 'PASSOU'
  ELSE raise_error('teste 6 (pedido_id orfao em gold.fato_vendas) falhou')
END AS teste_6_pedido_id_sem_orfao;

-- 7: nenhum cliente_id em gold.fato_vendas que nao exista em silver.clientes
SELECT CASE
  WHEN (
    SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas') f
    LEFT ANTI JOIN IDENTIFIER(:catalog || '.silver.clientes') c ON c.cliente_id = f.cliente_id
  ) = 0
  THEN 'PASSOU'
  ELSE raise_error('teste 7 (cliente_id orfao em gold.fato_vendas) falhou')
END AS teste_7_cliente_id_sem_orfao;

-- 8: mart_produto_performance soma o mesmo que fato_vendas (conformidade)
SELECT CASE
  WHEN abs(
    (SELECT sum(receita) FROM IDENTIFIER(:catalog || '.gold.mart_produto_performance')) -
    (SELECT sum(receita) FROM IDENTIFIER(:catalog || '.gold.fato_vendas'))
  ) < 0.01
  THEN 'PASSOU'
  ELSE raise_error('teste 8 (mart_produto_performance nao conforma com fato_vendas) falhou')
END AS teste_8_mart_produto_conformado;

-- 9: todo CNPJ com exatamente 14 digitos
SELECT CASE
  WHEN (SELECT count(*) FROM IDENTIFIER(:catalog || '.silver.clientes') WHERE length(cnpj) <> 14) = 0
  THEN 'PASSOU'
  ELSE raise_error('teste 9 (cnpj sem 14 digitos em silver.clientes) falhou')
END AS teste_9_cnpj_14_digitos;

-- Resumo final: so chega aqui se os nove testes acima passaram.
SELECT 'teste_1_receita_conformada' AS teste,
       (SELECT round(sum(receita), 2) FROM IDENTIFIER(:catalog || '.gold.fato_vendas')) AS valor_calculado,
       (SELECT round(sum(valor_liquido), 2) FROM IDENTIFIER(:catalog || '.silver.pedidos')) AS valor_esperado,
       'PASSOU' AS status
UNION ALL
SELECT 'teste_2_cnpj_unico',
       (SELECT count(DISTINCT cnpj) FROM IDENTIFIER(:catalog || '.silver.clientes')),
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.silver.clientes')),
       'PASSOU'
UNION ALL
SELECT 'teste_3_data_pedido_nao_nula',
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.silver.pedidos') WHERE data_pedido IS NULL),
       0,
       'PASSOU'
UNION ALL
SELECT 'teste_4_receita_negativa_so_devolucao',
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas') WHERE receita < 0 AND NOT devolucao),
       0,
       'PASSOU'
UNION ALL
SELECT 'teste_5_volume_fato',
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas')),
       NULL,
       'PASSOU'
UNION ALL
SELECT 'teste_6_pedido_id_sem_orfao',
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas') f
          LEFT ANTI JOIN IDENTIFIER(:catalog || '.silver.pedidos') p ON p.pedido_id = f.pedido_id),
       0,
       'PASSOU'
UNION ALL
SELECT 'teste_7_cliente_id_sem_orfao',
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.gold.fato_vendas') f
          LEFT ANTI JOIN IDENTIFIER(:catalog || '.silver.clientes') c ON c.cliente_id = f.cliente_id),
       0,
       'PASSOU'
UNION ALL
SELECT 'teste_8_mart_produto_conformado',
       (SELECT round(sum(receita), 2) FROM IDENTIFIER(:catalog || '.gold.mart_produto_performance')),
       (SELECT round(sum(receita), 2) FROM IDENTIFIER(:catalog || '.gold.fato_vendas')),
       'PASSOU'
UNION ALL
SELECT 'teste_9_cnpj_14_digitos',
       (SELECT count(*) FROM IDENTIFIER(:catalog || '.silver.clientes') WHERE length(cnpj) <> 14),
       0,
       'PASSOU';
