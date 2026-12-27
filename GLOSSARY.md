# terraform-github

Applies secure, consistent settings to GitHub repositories, whether they are new
or already exist, and optionally to the **organization** they belong to.

## Language

**Owner**:
The GitHub user or **organization** that repositories belong to. Each owner has its
own state.
_Avoid_: Account, namespace

**Organization**:
An **owner** with **members** and teams. It always exists already, so it is
**adopted**, never created.
_Avoid_: Org, company

**Member**:
A person who belongs to an **organization**, with the role admin or member. An
admin is also called an organization owner on GitHub.
_Avoid_: User, collaborator

**Environment**:
A deployment target of one repository, such as production, with rules for who and what may
deploy to it, and its own secrets and variables.
_Avoid_: Stage, deployment

**Reviewer**:
A user or team that can approve a deployment to an **environment**. Not someone who reviews
a pull request.
_Avoid_: Approver

**Adopt**:
To bring something that already exists on GitHub, such as a repository, an
**environment**, an **organization** or a team, under management.
_Avoid_: Import, take over

**Descriptive setting**:
A setting that describes one repository (its description, homepage or topics) or
**organization** (its profile and billing email) and is left alone unless stated.
_Avoid_: Metadata, identity setting

**Hardened default**:
A setting applied to every managed repository and **organization**, including one
that is **adopted**, unless its settings opt out. Some don't apply to private
repositories or on GitHub Free, which don't have the feature.
_Avoid_: Baseline, best practice

**Risk level**:
How carefully a pull request to this repository must be checked: green, yellow or red. A
green one can merge by itself.
_Avoid_: Severity, priority
