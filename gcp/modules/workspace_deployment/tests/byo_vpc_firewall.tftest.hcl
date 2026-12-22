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
  harden_network                    = true
}

run "byo_vpc_creates_no_firewalls" {
  command = plan
  variables {
    use_existing_vpc     = true
    existing_vpc_name    = "vpc"
    existing_subnet_name = "subnet"
  }
  assert {
    condition = alltrue([
      length(google_compute_firewall.deny_egress) == 0,
      length(google_compute_firewall.from_gcp_healthcheck) == 0,
      length(google_compute_firewall.to_gcp_healthcheck) == 0,
      length(google_compute_firewall.egress_intra_subnet) == 0,
      length(google_compute_firewall.to_databricks_control_plane) == 0,
      length(google_compute_firewall.to_google_apis) == 0,
      length(google_compute_firewall.to_gcp_psc) == 0,
    ])
    error_message = "BYO VPC must not get module-managed (deny-all egress) firewall rules"
  }
}

run "managed_vpc_keeps_hardening" {
  command = plan
  variables {
    use_existing_vpc = false
  }
  assert {
    condition     = length(google_compute_firewall.deny_egress) == 1 && length(google_compute_firewall.to_google_apis) == 1
    error_message = "hardening rules must still be created for a module-managed VPC"
  }
}
