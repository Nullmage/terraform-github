# Look the repository up: if it exists it is adopted (imported), otherwise
# created. A missing repository yields null attributes, not an error. Once the
# repository is in state, the import below is a no-op.
data "github_repository" "existing" {
  full_name = "${var.owner}/${var.repository_name}"
}

locals {
  create_repository = data.github_repository.existing.repo_id == null
  from_template     = local.create_repository && var.template_repository != null

  # Descriptive settings: unset keeps whatever GitHub has.
  description  = var.description != null ? var.description : data.github_repository.existing.description
  homepage_url = var.homepage_url != null ? var.homepage_url : data.github_repository.existing.homepage_url
  topics       = var.topics != null ? var.topics : data.github_repository.existing.topics
}

import {
  for_each = local.create_repository ? toset([]) : toset([var.repository_name])
  to       = github_repository.this
  id       = each.value
}

resource "github_repository" "this" {
  name         = var.repository_name
  description  = local.description
  homepage_url = local.homepage_url
  topics       = local.topics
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
    # Only sent when set: GitHub doesn't report it where it isn't available,
    # which would show up as a change in every plan.
    dynamic "secret_scanning_non_provider_patterns" {
      for_each = var.secret_scanning_non_provider_patterns[*]
      content {
        status = var.enable_secret_scanning && secret_scanning_non_provider_patterns.value ? "enabled" : "disabled"
      }
    }
  }

  # Creation-only settings
  auto_init        = local.create_repository && !local.from_template
  license_template = local.create_repository && !local.from_template ? var.license_template : null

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
  }
}

# A warning, not an error: publishing a repository can be intentional.
check "not_made_public" {
  assert {
    condition     = local.create_repository || var.visibility != "public" || data.github_repository.existing.visibility == "public"
    error_message = "This makes ${var.repository_name} PUBLIC. Anyone will be able to see its code and history. If that is not intended, change visibility before applying."
  }
}
