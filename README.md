# Databricks DevOps POC — Azure + Terraform + Azure DevOps

End-to-end proof of concept built by **Yefter Patino** ([GitHub](https://github.com/yefter-patino) · [Azure DevOps](https://dev.azure.com/yefterpatino/)) demonstrating the core skills of a Senior DevOps Engineer role: **Azure infrastructure with Terraform, Databricks big-data jobs, and automated CI/CD**.

## What it does

```
 git push to main
       │
       ▼
┌─────────────────────────────  Azure DevOps Pipeline  ─────────────────────────────┐
│                                                                                   │
│  STAGE 1: CI - Validate                STAGE 2: CD - Deploy                       │
│  ├─ Python syntax check                ├─ Download notebook artifact              │
│  ├─ terraform fmt + validate           ├─ Install Databricks CLI                  │
│  ├─ Build version (output variable) ──►├─ Upload notebook to workspace            │
│  └─ Publish notebook artifact ────────►└─ Trigger the Databricks job              │
│                                                                                   │
└───────────────────────────────────────────────────┬───────────────────────────────┘
                                                    ▼
                                       ┌──────────────────────────┐
                                       │   Azure Databricks       │
                                       │   Job: yefter-sales-job  │
                                       │   (single-node cluster,  │
                                       │    created per run)      │
                                       └──────────────────────────┘

 Provisioned once by Terraform:
   Azure:      rg-yefter-dbxpoc-dev  +  styefterraw<random> storage (raw-data container)
   Databricks: the job definition (cluster spec + notebook task)
```

## How this maps to the job description

| JD requirement | Where this POC covers it |
|---|---|
| Azure infra with Terraform | `terraform/` — azurerm provider: resource group + storage account |
| Databricks for analytics workloads | `notebooks/sales_data_processing.py` — PySpark ETL run as an automated Job |
| Terraform IaC best practices | Variables everywhere (zero hardcoding), data sources, random suffix, fmt/validate in CI |
| GitLab CI → CI pipeline | Azure DevOps `Validate` stage (stages map 1:1 to GitLab stages) |
| GitLab dotenv artifacts | `##vso[task.setvariable ...isOutput=true]` output variable shared across stages |
| Nexus Repository artifacts | Pipeline Artifacts: published in CI, consumed in CD |
| Harness CD | Azure DevOps `Deploy` stage (deploys + triggers the job) |
| Python / Bash automation | PySpark notebook + bash pipeline steps + Databricks CLI |
| Git workflows | Trunk-based: push to `main` triggers the full pipeline |

## Repo structure

```
.
├── terraform/        # IaC: Azure resources + the Databricks job
├── notebooks/        # PySpark notebook deployed by the pipeline
├── pipelines/        # azure-pipelines.yml (multi-stage CI/CD)
├── docs/             # STEP-BY-STEP-GUIDE.md — full build walkthrough
└── screenshots/      # evidence of working runs
```

## Quick start

Full beginner-friendly walkthrough in **[docs/STEP-BY-STEP-GUIDE.md](docs/STEP-BY-STEP-GUIDE.md)**. Short version:

1. Generate a Databricks personal access token, export `DATABRICKS_HOST` + `DATABRICKS_TOKEN`
2. `cd terraform && cp terraform.tfvars.example terraform.tfvars` (add your subscription ID)
3. `az login` → `terraform init` → `terraform plan` → `terraform apply`
4. Push this repo to GitHub, create the Azure DevOps pipeline from `pipelines/azure-pipelines.yml`
5. Add pipeline variables `DATABRICKS_HOST`, `DATABRICKS_TOKEN` (secret), `DATABRICKS_JOB_ID`
6. Push a change to `main` → watch CI validate, CD deploy, and the Databricks job run 🚀

## Cost

Designed to cost almost nothing: the storage account is pennies/month, and the job uses a single-node cluster that exists only for the minutes the job runs. Tear everything down with `terraform destroy`.
