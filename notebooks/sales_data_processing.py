# Databricks notebook source
# MAGIC %md
# MAGIC # Sales Data Processing — DevOps POC
# MAGIC
# MAGIC **Author:** Yefter Patino
# MAGIC
# MAGIC This notebook simulates a simple big-data job with 3 classic ETL steps:
# MAGIC 1. **Load** raw sales data
# MAGIC 2. **Clean** it (remove rows with missing amounts)
# MAGIC 3. **Aggregate** revenue per region
# MAGIC
# MAGIC It is deployed and triggered automatically by the Azure DevOps pipeline.

# COMMAND ----------

# STEP 1 — Load the raw data
# --------------------------
# In a real project this data would come from the Azure storage account
# (the "raw-data" container Terraform created). For the POC we create it
# inline so the job runs with zero external dependencies.

raw_data = [
    ("2026-06-01", "North", "Laptop", 1200.00),
    ("2026-06-01", "South", "Monitor", 300.50),
    ("2026-06-02", "North", "Keyboard", 75.00),
    ("2026-06-02", "East", "Laptop", 1150.00),
    ("2026-06-03", "West", "Mouse", None),  # bad row -> missing amount
    ("2026-06-03", "South", "Laptop", 1300.00),
    ("2026-06-04", "East", "Monitor", 280.00),
    ("2026-06-04", "West", "Keyboard", 80.00),
    ("2026-06-05", "North", "Monitor", None),  # bad row -> missing amount
    ("2026-06-05", "West", "Laptop", 1250.00),
]

columns = ["sale_date", "region", "product", "amount"]

# spark.createDataFrame turns a normal Python list into a distributed
# Spark DataFrame — the core data structure of every Databricks job.
raw_df = spark.createDataFrame(raw_data, columns)

print(f"Raw rows loaded: {raw_df.count()}")
raw_df.show()

# COMMAND ----------

# STEP 2 — Clean the data
# -----------------------
# dropna(subset=["amount"]) removes any row where "amount" is missing.
# Real pipelines always have a cleaning step like this.

clean_df = raw_df.dropna(subset=["amount"])

rows_removed = raw_df.count() - clean_df.count()
print(f"Rows removed during cleaning: {rows_removed}")
print(f"Clean rows remaining: {clean_df.count()}")

# COMMAND ----------

# STEP 3 — Aggregate: total revenue and order count per region
# ------------------------------------------------------------
# groupBy + agg is the bread and butter of Spark analytics.

from pyspark.sql import functions as F

summary_df = (
    clean_df.groupBy("region")
    .agg(
        F.sum("amount").alias("total_revenue"),
        F.count("*").alias("total_orders"),
    )
    .orderBy(F.col("total_revenue").desc())
)

summary_df.show()

# COMMAND ----------

# STEP 4 — Final confirmation
# ---------------------------
# Whatever we print here shows up in the job's run output in the
# Databricks UI — your proof that the CI/CD pipeline worked end to end.

print("=" * 45)
print("Job finished successfully!")
print(f"Regions processed: {summary_df.count()}")
print("Deployed automatically via Azure DevOps CI/CD")
print("=" * 45)
