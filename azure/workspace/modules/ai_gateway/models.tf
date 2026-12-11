# =============================================================================
# Built-in catalog of Databricks-hosted models and stable aliases.
#
# Used when var.hosted_models / var.alias_chains are null. Every entry
# becomes a governed service <catalog>.<gateway schema>.<key> routing to the
# Databricks pay-per-token model; the key drops the "databricks-" prefix.
#
# Source: Azure Databricks supported-models + foundation-model region table,
#, checked against the live system.ai of an eastus2 and a
# centralus metastore (claude-sonnet-5-5 added, present
# in both). Region matters: not every model is in every region's system.ai (e.g. qwen35-122b-a10b is eastus2-only, and a
# centralus metastore carried none of the open-weight models or two of the
# three embeddings). Exclude what yours lacks with var.exclude_hosted_models.
#
# Availability flags (account eligibility plus workspace settings):
#   adi       needs "Integration with ADI Services" on in each workspace
#   cross_geo needs "Enforce data processing within workspace Geography" off
#             on the calling workspace
# Entries with a flag are skipped unless var.enable_adi_models /
# var.enable_cross_geo_models is on.
#
# uc_model: routing resolves the REGISTERED MODEL name in system.ai, which is
# not always the serving-endpoint name (databricks-gte-large-en is an
# endpoint; the registered model is gte_large_en_v1_5). Most models are
# registered as databricks-<key>; the rest carry an explicit uc_model.
# Before adding a model, check its name — a wrong one fails only at apply:
#   databricks registered-models list --catalog-name system --schema-name ai
#
# Omitted on purpose: claude-sonnet-4 and inkling (deprecated; inkling has
# returned 400 "deprecated" since, gemini-2-5-* (retiring
#, openjev-qwen35-4b (unknown).: added gpt-6-1-sol, gpt-6-luna,
# claude-haiku-5-5, gemini-3-7/3-8-flash and gemini-4-argon (listed in
# system.ai, not probed); dropped models superseded in their family: claude-opus-4-1/
# 4-5/4-6/4-7, claude-sonnet-4-5/4-6, gpt-5/5-1/5-2/5-4/5-5-pro/5-mini/5-nano, gemini-3-flash,
# gemini-3-1-flash-lite. Dropping a key destroys its service, so any caller naming it
# gets a 404.
# Catalog policy, checked: omit superseded models when a newer
# same-family model has equal or lower input/output/cache rates. See
# README.md for the price comparison and exceptions.
# Keep GPT-5.6 Terra for verified chat/tool compatibility;
# keep Codex, image models, embeddings and cheaper/different-size variants.
# =============================================================================

locals {
  builtin_hosted_models = {
    # --- Anthropic Claude (in-geo, no ADI) ----------------------------------
    "claude-opus-5-5"   = { tier = "frontier" }
    "claude-sonnet-5-5" = { tier = "standard" }
    "claude-haiku-5-5"  = { tier = "small" }

    # --- Anthropic Claude Fable (cross_geo; prompts retained 30 days) --------
    "claude-fable-5-1" = { tier = "frontier", cross_geo = true }

    # --- OpenAI GPT (adi) ----------------------------------------------------
    "gpt-6-1-sol"   = { tier = "frontier", adi = true }
    "gpt-6-astra"   = { tier = "frontier", adi = true }
    "gpt-6-luna"    = { tier = "small", adi = true }
    "gpt-5-6-terra" = { tier = "standard", adi = true }
    "gpt-5-3-codex" = { tier = "standard", adi = true }

    # --- Google Gemini (adi and cross_geo) ---------------
    "gemini-4-argon"         = { tier = "frontier", adi = true, cross_geo = true }
    "gemini-3-8-flash"       = { tier = "standard", adi = true, cross_geo = true }
    "gemini-3-5-flash-lite"  = { tier = "small", adi = true, cross_geo = true }
    "gemini-3-1-pro"         = { tier = "frontier", adi = true, cross_geo = true }
    "gemini-3-1-flash-image" = { tier = "standard", adi = true, cross_geo = true }
    "gemini-3-pro-image"     = { tier = "frontier", adi = true, cross_geo = true }

    # --- Other ADI partner models (adi) --------------------------------------
    "glm-5-3"             = { tier = "standard", adi = true }
    "glm-5-3-flash"       = { tier = "small", adi = true }
    "kimi-k3"             = { tier = "standard", adi = true }
    "deepseek-v4-1-flash" = { tier = "small", adi = true }

    # --- Open-weight models (in-geo, no ADI; registered names vary) ----------
    "gpt-oss-120b"                = { tier = "small", uc_model = "gpt-oss-120b" }
    "gpt-oss-20b"                 = { tier = "small", uc_model = "gpt-oss-20b" }
    "gemma-3-12b"                 = { tier = "small", uc_model = "gemma-3-12b-it" }
    "qwen3-next-80b-a3b-instruct" = { tier = "small", uc_model = "qwen3-next-80b-a3b-instruct" }
    "qwen35-122b-a10b"            = { tier = "small" }
    "llama-4-maverick"            = { tier = "small", uc_model = "llama-4-maverick" }
    "meta-llama-3-1-8b-instruct"  = { tier = "small", uc_model = "meta_llama_v3_1_8b_instruct" }

    # --- Embeddings ----------------------------------------------------------
    "qwen3-embedding-0-6b" = { tier = "embeddings", uc_model = "qwen3-embedding-0-6b" }
    "gte-large-en"         = { tier = "embeddings", uc_model = "gte_large_en_v1_5" }
    "bge-large-en"         = { tier = "embeddings", uc_model = "bge_large_en_v1_5" }
  }

  # Point coding agents and apps at these, not at dated model keys: retarget
  # an alias here when a model is upgraded and client configs don't change.
  # Chains work with no provider account: members that aren't services
  # (azure-* without var.azure_openai, excluded or flagged-off hosted models)
  # drop out. Our own Azure OpenAI account goes first: our quota, billing and
  # tenant.
  builtin_alias_chains = {
    "claude-opus"   = { fallback = ["claude-opus-5-5"] }
    "claude-sonnet" = { fallback = ["claude-sonnet-5-5"] }
    "claude-fable"  = { fallback = ["claude-fable-5-1"] }
    "claude-haiku"  = { fallback = ["claude-haiku-5-5"] }
    "gpt"           = { fallback = ["azure-gpt-6-astra", "azure-gpt-6-sol", "gpt-6-1-sol", "gpt-6-astra"] }
    "gpt-codex"     = { fallback = ["azure-gpt-5-3-codex", "gpt-5-3-codex"] }
    "gemini-pro"    = { fallback = ["gemini-4-argon", "gemini-3-1-pro"] }
    "gemini-flash"  = { fallback = ["gemini-3-8-flash"] }
    "glm"           = { fallback = ["glm-5-3"] }
    "oss"           = { fallback = ["gpt-oss-120b", "llama-4-maverick"] }
    "embeddings"    = { fallback = ["gte-large-en"] }
  }
}
