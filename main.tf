locals {
  from_template = var.create_repository && var.template_repository != null
}

# Adopt an existing repository instead of creating one.
import {
  for_each = var.create_repository ? toset([]) : toset([var.repository_name])
  to       = github_repository.this
  id       = each.value
}

resource "github_repository" "this" {
  name         = var.repository_name
  description  = var.description
  homepage_url = var.homepage_url
  topics       = var.topics
  visibility   = var.visibility
  is_template  = var.is_template

  # Features
  has_issues      = var.has_issues
  has_projects    = var.has_projects
  has_wiki        = var.has_wiki
  has_discussions = var.has_discussions

  # Pull requests: squash merge only, using PR title + body
  allow_squash_merge          = true
  allow_merge_commit          = false
  allow_rebase_merge          = false
  squash_merge_commit_title   = "PR_TITLE"
  squash_merge_commit_message = "PR_BODY"
  allow_auto_merge            = var.allow_auto_merge
  allow_update_branch         = var.allow_update_branch
  delete_branch_on_merge      = true
  web_commit_signoff_required = var.web_commit_signoff_required

  security_and_analysis {
    secret_scanning {
      status = var.enable_secret_scanning ? "enabled" : "disabled"
    }
    secret_scanning_push_protection {
      status = var.enable_secret_scanning ? "enabled" : "disabled"
    }
    secret_scanning_non_provider_patterns {
      status = var.enable_secret_scanning && var.secret_scanning_non_provider_patterns ? "enabled" : "disabled"
    }
  }

  # Creation-only settings
  auto_init        = var.create_repository && !local.from_template
  license_template = var.create_repository && !local.from_template ? var.license_template : null

  dynamic "template" {
    for_each = local.from_template ? [var.template_repository] : []
    content {
      owner      = template.value.owner
      repository = template.value.repository
    }
  }

  archive_on_destroy = var.archive_on_destroy

  lifecycle {
    # Only meaningful at creation time; never force a diff on adopted repos.
    ignore_changes = [auto_init, license_template, template]

    # Each repository has its own workspace (and so its own state). Stops a
    # repo's tfvars being planned against another repo's state.
    precondition {
      condition     = terraform.workspace == var.repository_name
      error_message = "Workspace \"${terraform.workspace}\" does not match repository_name \"${var.repository_name}\". Run: terraform workspace select ${var.repository_name}"
    }
  }
}
