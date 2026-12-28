# Review instructions

What the automated reviewer looks for when it reviews a pull request
([pull-request.yml](.github/workflows/pull-request.yml)). Improve this file when a review
misses something or reports something that isn't a problem.

This is a generic Terraform configuration that applies secure settings to other people's
GitHub repositories and organizations. Failure here means that somebody's repository is
destroyed, exposed or less protected, or that a setting doesn't do what it says.

## Tags

- **Important**: a real problem that this PR introduces. Fix it before merging.
- **Nit**: worth knowing, but not worth blocking for.
- **Pre-existing**: a real problem that was there before this PR.

Every finding needs a file and line, and a concrete case in which it goes wrong.

## Important here

- A repository, environment or ruleset is unexpectedly destroyed, replaced, archived or made
  public, also when an existing one is adopted.
- A hardened default, ruleset or permission becomes weaker without the PR saying so.
- A setting is ignored without an error, or a wrong value isn't caught by the plan.
- Defaults, `repository_overrides` and a repository's own settings combine in the wrong order.
- Something fails on a GitHub plan or visibility that doesn't have the feature.
- Configuration for a specific owner or repository. Examples use placeholder names.
- Changed behaviour without a test in `tests/`.
- The README, `docs/` or a variable's description is now wrong.
- In workflows: untrusted text in a `run:` script, more permissions than needed, or an action
  that isn't pinned to a full-length SHA.

## Don't report

- Style, formatting and naming, unless a name contradicts [GLOSSARY.md](GLOSSARY.md).
- Anything that `terraform fmt`, `terraform validate`, tflint or the other
  [pre-commit hooks](.pre-commit-config.yaml) report.
- Praise, or a description of what the PR does.
