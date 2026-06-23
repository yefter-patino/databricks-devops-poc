# ====================================================================
# outputs.tf — Values Terraform prints after "terraform apply".
# The most important one is databricks_job_id: you copy it into
# the Azure DevOps pipeline variable DATABRICKS_JOB_ID.
# ====================================================================

output "resource_group_name" {
  description = "Resource group created on the Azure side"
  value       = azurerm_resource_group.poc.name
}

output "storage_account_name" {
  description = "Storage account for raw data (includes the random suffix)"
  value       = azurerm_storage_account.raw.name
}

output "databricks_job_id" {
  description = "Copy this number into the DATABRICKS_JOB_ID variable in Azure DevOps"
  value       = databricks_job.sales.id
}

output "databricks_job_url" {
  description = "Open this link to watch the job in the Databricks UI"
  value       = databricks_job.sales.url
}
