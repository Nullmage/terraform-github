# These rulesets also cover repositories that aren't managed here, so they don't
# require status checks, CodeQL results or signed commits.
resource "github_organization_ruleset" "default_branches" {
  count = var.protect_default_branches ? 1 : 0

  name        = "Protect default branches"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
    repository_name {
      include = ["~ALL"]
      exclude = var.protect_default_branches_except
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true

    pull_request {
      required_approving_review_count   = var.required_approving_review_count
      dismiss_stale_reviews_on_push     = var.dismiss_stale_reviews_on_push
      required_review_thread_resolution = var.required_review_thread_resolution
    }
  }

  lifecycle {
    precondition {
      condition     = local.plan != "free"
      error_message = "${local.login}: protect_default_branches needs GitHub Team or Enterprise."
    }
  }
}

# Release tags can be created but never deleted or moved.
resource "github_organization_ruleset" "release_tags" {
  count = var.protect_release_tags ? 1 : 0

  name        = "Protect release tags"
  target      = "tag"
  enforcement = "active"

  conditions {
    ref_name {
      include = var.release_tag_patterns
      exclude = []
    }
    repository_name {
      include = ["~ALL"]
      exclude = []
    }
  }

  rules {
    deletion         = true
    update           = true
    non_fast_forward = true
  }

  lifecycle {
    precondition {
      condition     = local.plan != "free"
      error_message = "${local.login}: protect_release_tags needs GitHub Team or Enterprise."
    }
  }
}
