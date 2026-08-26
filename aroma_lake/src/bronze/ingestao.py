# Databricks notebook source
# COMMAND ----------
# MAGIC %md
# MAGIC # Ingestão da bronze
# MAGIC
# MAGIC Lê os 10 CSVs de `{catalog}.bronze.raw` e grava cada um como uma tabela
# MAGIC Delta em `{catalog}.bronze`, sem nenhuma limpeza: tudo como STRING, só
# MAGIC duas colunas técnicas a mais (`_ingerido_em`, `_arquivo_origem`). A
# MAGIC sujeira do dado de origem é preservada de propósito -- converter é
# MAGIC trabalho da silver, feito sabendo o que se faz.

# COMMAND ----------
dbutils.widgets.text("catalog", "")
catalog = dbutils.widgets.get("catalog")
if not catalog:
    raise ValueError("Widget 'catalog' is required.")

TABELAS = {
    "erp": ["produtos", "pedidos", "itens_pedido", "pagamentos", "estoque"],
    "crm": ["clientes", "vendedores", "carteira", "oportunidades", "visitas"],
}

COMENTARIO_SISTEMA = {
    "erp": "Dados brutos vindos do sistema ERP, sem limpeza (bronze).",
    "crm": "Dados brutos vindos do sistema CRM, sem limpeza (bronze).",
}

VOLUME_RAW = f"/Volumes/{catalog}/bronze/raw"

# COMMAND ----------
from datetime import datetime, timezone
from pyspark.sql import functions as F

ingerido_em = datetime.now(timezone.utc)


def ingerir(sistema: str, tabela: str) -> int:
    """Lê o CSV raw de uma tabela e grava a versão bronze. Retorna a contagem de linhas gravadas."""
    caminho = f"{VOLUME_RAW}/{sistema}/{tabela}.csv"
    arquivo_origem = f"{tabela}.csv"

    df = (
        spark.read.option("header", True)
        .option("inferSchema", False)
        .csv(caminho)
    )
    if "_rescued_data" in df.columns:
        df = df.drop("_rescued_data")

    df = df.withColumn("_ingerido_em", F.lit(ingerido_em)).withColumn(
        "_arquivo_origem", F.lit(arquivo_origem)
    )

    tabela_fqn = f"{catalog}.bronze.{tabela}"
    df.write.format("delta").mode("overwrite").option("overwriteSchema", "true").saveAsTable(tabela_fqn)
    spark.sql(f"COMMENT ON TABLE {tabela_fqn} IS '{COMENTARIO_SISTEMA[sistema]}'")

    return df.count()

# COMMAND ----------
linhas_gravadas = {}
for sistema, tabelas in TABELAS.items():
    for tabela in tabelas:
        linhas_gravadas[tabela] = ingerir(sistema, tabela)

# COMMAND ----------
linhas_esperadas = {
    row["arquivo"][: -len(".csv")]: row["linhas"]
    for row in spark.sql(f"""
        SELECT arquivo, linhas
        FROM (
            SELECT arquivo, linhas,
                   ROW_NUMBER() OVER (PARTITION BY arquivo ORDER BY conferido_em DESC) AS rn
            FROM {catalog}.bronze._raw_arquivos
        )
        WHERE rn = 1
    """).collect()
}

divergencias = [
    f"{tabela}: bronze={linhas} raw_arquivos={linhas_esperadas.get(tabela)}"
    for tabela, linhas in linhas_gravadas.items()
    if linhas_esperadas.get(tabela) != linhas
]
if divergencias:
    raise Exception(f"Contagem divergente entre bronze e _raw_arquivos: {divergencias}")

# COMMAND ----------
print(f"{len(linhas_gravadas)} tabela(s) gravada(s) em {catalog}.bronze:\n")
largura = max(len(t) for t in linhas_gravadas)
for tabela, linhas in sorted(linhas_gravadas.items(), key=lambda item: item[1], reverse=True):
    print(f"  {tabela:<{largura}}  {linhas:>8,} linhas")
print(f"\n  {'total':<{largura}}  {sum(linhas_gravadas.values()):>8,} linhas")
