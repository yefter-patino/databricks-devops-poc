# ====================================================================
# main.tf — All infrastructure for the Databricks DevOps POC
#
# Two providers work together in this file:
#   - azurerm     -> creates resources in AZURE (resource group + storage)
#   - databricks  -> creates resources INSIDE the Databricks workspace (the job)
#
# This multi-provider pattern is exactly what the JD means by
# "Terraform for automated infrastructure provisioning".
# ====================================================================

terraform {
  # Minimum Terraform version this code is tested with
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0" # any 4.x version (latest major as of June 2026)
    }
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.0" # any 1.x version
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0" # used to make the storage account name unique
    }
  }
}

# --------------------------------------------------------------------
# Provider configuration
# --------------------------------------------------------------------

# Azure provider: authenticates through your "az login" session.
# In azurerm 4.x the subscription_id is required, so we pass it as a variable.
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

# Databricks provider: NO settings needed here on purpose.
# It automatically reads two environment variables from your terminal:
#   DATABRICKS_HOST  -> your workspace URL
#   DATABRICKS_TOKEN -> your personal access token
# Keeping secrets OUT of code files is the whole point of this pattern.
provider "databricks" {}

# --------------------------------------------------------------------
# Shared values (tags applied to every Azure resource)
# --------------------------------------------------------------------

locals {
  common_tags = {
    owner       = var.prefix
    environment = var.env
    project     = "databricks-devops-poc"
    managed_by  = "terraform"
  }
}

# ====================================================================
# AZURE SIDE — resource group + storage account
# ====================================================================

# Every Azure resource lives inside a resource group (a logical folder).
resource "azurerm_resource_group" "poc" {
  name     = "rg-${var.prefix}-dbxpoc-${var.env}"
  location = var.location
  tags     = local.common_tags
}

# Storage account names must be GLOBALLY unique across all of Azure,
# so we generate a small random suffix instead of hardcoding a name.
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

# Landing zone for raw data files.
# (Storage account names: lowercase letters/numbers only, no dashes, max 24 chars)
resource "azurerm_storage_account" "raw" {
  name                     = "st${var.prefix}raw${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.poc.name
  location                 = azurerm_resource_group.poc.location
  account_tier             = "Standard" # cheapest tier
  account_replication_type = "LRS"      # locally redundant = cheapest replication
  tags                     = local.common_tags
}

# A container is like a folder inside the storage account.
resource "azurerm_storage_container" "raw_data" {
  name                  = "raw-data"
  storage_account_id    = azurerm_storage_account.raw.id
  container_access_type = "private"
}

# ====================================================================
# DATABRICKS SIDE — the job that runs our notebook
# ====================================================================

# Instead of hardcoding a Spark version, we ASK the workspace:
# "what is your latest Long Term Support runtime?"
data "databricks_spark_version" "lts" {
  long_term_support = true
}

# Same idea for the VM size: ask the workspace for the smallest
# (= cheapest) node type available in this region.
data "databricks_node_type" "smallest" {
  local_disk = true
}

# The Databricks JOB. A job = "run this notebook on this cluster".
# The cluster below is a JOB cluster: it is created when the job starts
# and destroyed when the job finishes, so you only pay for run minutes.
resource "databricks_job" "sales" {
  name = "${var.prefix}-sales-job-${var.env}"

  task {
    task_key = "process_sales_data"

    # Which notebook to run (uploaded by the Azure DevOps pipeline)
    notebook_task {
      notebook_path = var.notebook_path
    }

    # The temporary cluster the job runs on
    new_cluster {
      num_workers   = 0 # 0 workers = single-node (driver does everything)
      spark_version = data.databricks_spark_version.lts.id
      node_type_id  = data.databricks_node_type.smallest.id

      # These settings are REQUIRED to make a single-node cluster work
      spark_conf = {
        "spark.databricks.cluster.profile" = "singleNode"
        "spark.master"                     = "local[*]"
      }
      custom_tags = {
        "ResourceClass" = "SingleNode"
        "owner"         = var.prefix
      }
    }
  }
}
