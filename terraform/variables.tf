# ====================================================================
# variables.tf — Every value the code needs, with NO hardcoding.
# Change behavior here (or in terraform.tfvars), never in main.tf.
# ====================================================================

variable "subscription_id" {
  description = "Azure subscription where the resource group is created. Find yours with: az account show --query id -o tsv"
  type        = string
  # No default on purpose: Terraform will ask for it (or read terraform.tfvars).
}

variable "prefix" {
  description = "Short owner name used in every resource name and tag"
  type        = string
  default     = "yefter"
}

variable "env" {
  description = "Environment name (dev, test, prod)"
  type        = string
  default     = "dev"
}

variable "location" {
  description = "Azure region for the resource group and storage account"
  type        = string
  default     = "eastus"
}

variable "notebook_path" {
  description = "Workspace path where the pipeline uploads the notebook. MUST match notebookWorkspacePath in pipelines/azure-pipelines.yml"
  type        = string
  default     = "/Users/yefter.patino@techconsulting.tech/yefter-databricks-poc/sales_data_processing"
}
