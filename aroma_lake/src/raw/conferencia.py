# Databricks notebook source
# COMMAND ----------
# MAGIC %md
# MAGIC # Conferência de chegada do raw
# MAGIC
# MAGIC Confere que os 10 arquivos ERP/CRM esperados chegaram ao Volume
# MAGIC `{catalog}.bronze.raw` e registra o resultado em
# MAGIC `{catalog}.bronze._raw_arquivos`. Se algum arquivo faltar ou vier vazio,
# MAGIC interrompe o job -- um arquivo que não chega não dá erro no dashboard,
# MAGIC dá número menor.

# COMMAND ----------
dbutils.widgets.text("catalog", "")
catalog = dbutils.widgets.get("catalog")
if not catalog:
    raise ValueError("Widget 'catalog' is required.")

ARQUIVOS_ESPERADOS = {
    "erp": ["produtos", "pedidos", "itens_pedido", "pagamentos", "estoque"],
    "crm": ["clientes", "vendedores", "carteira", "oportunidades", "visitas"],
}

VOLUME_RAW = f"/Volumes/{catalog}/bronze/raw"
TABELA_CONTROLE = f"{catalog}.bronze._raw_arquivos"

# COMMAND ----------
from datetime import datetime, timezone

registros = []
faltando = []

for sistema, arquivos in ARQUIVOS_ESPERADOS.items():
    for arquivo in arquivos:
        caminho = f"{VOLUME_RAW}/{sistema}/{arquivo}.csv"
        try:
            info = dbutils.fs.ls(caminho)[0]
        except Exception:
            faltando.append(caminho)
            continue

        linhas = spark.read.option("header", True).csv(caminho).count()
        if info.size == 0 or linhas == 0:
            faltando.append(caminho)
            continue

        registros.append(
            {
                "sistema": sistema,
                "arquivo": f"{arquivo}.csv",
                "bytes": info.size,
                "linhas": linhas,
                "conferido_em": datetime.now(timezone.utc),
            }
        )

if faltando:
    raise Exception(f"Arquivo(s) faltando ou vazio(s) em {VOLUME_RAW}: {faltando}")

# COMMAND ----------
spark.sql(f"""
    CREATE TABLE IF NOT EXISTS {TABELA_CONTROLE} (
        sistema STRING,
        arquivo STRING,
        bytes BIGINT,
        linhas BIGINT,
        conferido_em TIMESTAMP
    )
    COMMENT 'Conferência de chegada dos arquivos raw: um registro por execução do job.'
""")

spark.createDataFrame(registros).write.mode("append").saveAsTable(TABELA_CONTROLE)

# COMMAND ----------
print(f"{len(registros)} arquivo(s) conferido(s) em {VOLUME_RAW}:\n")
largura = max(len(r["arquivo"]) for r in registros)
for r in sorted(registros, key=lambda r: r["linhas"], reverse=True):
    print(f"  {r['sistema']:>3} / {r['arquivo']:<{largura}}  {r['bytes']:>10,} bytes  {r['linhas']:>8,} linhas")
