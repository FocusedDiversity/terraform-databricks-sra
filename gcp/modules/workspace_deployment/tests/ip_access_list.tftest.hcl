# Plan-only tests with mocked providers; no real infrastructure is touched.
mock_provider "google" {}
mock_provider "random" {}
mock_provider "time" {}
mock_provider "databricks" {
  alias = "accounts"
}
mock_provider "databricks" {
  alias = "workspace"
}

variables {
  databricks_account_id             = "00000000-0000-0000-0000-000000000000"
  databricks_google_service_account = "sa@example.iam.gserviceaccount.com"
  google_project                    = "proj"
  google_region                     = "us-central1"
  account_console_url               = "https://accounts.gcp.databricks.com"
  workspace_name                    = "ws"
}

run "allow_list_created_before_enforcement" {
  command = plan
  variables {
    ip_addresses = ["203.0.113.0/24"]
  }
  assert {
    condition     = length(databricks_ip_access_list.allowed_list) == 1
    error_message = "ALLOW list must exist when ip_addresses is non-empty"
  }
  assert {
    condition     = databricks_workspace_conf.this[0].custom_config["enableIpAccessLists"] == "true"
    error_message = "enforcement should be on when an ALLOW list exists"
  }
}

run "no_enforcement_without_list" {
  command = plan
  variables {
    ip_addresses = []
  }
  assert {
    condition     = length(databricks_ip_access_list.allowed_list) == 0
    error_message = "no list expected when ip_addresses is empty"
  }
  assert {
    condition     = databricks_workspace_conf.this[0].custom_config["enableIpAccessLists"] == "false"
    error_message = "enforcement must stay off without an ALLOW list (would lock out the workspace)"
  }
}
