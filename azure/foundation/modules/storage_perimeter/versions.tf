terraform {
  required_version = ">= 1.10"

  # Minimums only: the calling root pins exact versions. No backend block.
  required_providers {
    # >= 4.71.0: the azurerm_network_security_perimeter_* resources this was
    # verified against.
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.71.0"
    }
  }
}
