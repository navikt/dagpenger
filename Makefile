SHELL := bash
.ONESHELL:
.SHELLFLAGS := -eu -o pipefail -c
.DELETE_ON_ERROR:
MAKEFLAGS += --warn-undefined-variables
MAKEFLAGS += --no-builtin-rules

root_dir := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))

# Dynamically generate phony targets from target names found in Makefile
.PHONY: $(shell sed -n -e '/^$$/ { n ; /^[^ .\#][^ ]*:/ { s/:.*$$// ; p ; } ; }' $(MAKEFILE_LIST))

help:
	@echo "$$(grep -hE '^\S+:.*##' $(MAKEFILE_LIST) | sed -e 's/:.*##\s*/:/' -e 's/^\(.\+\):\(.*\)/\\x1b[36m\1\\x1b[m:\2/' | column -c2 -t -s :)"

sync: ## Update all repositories
	@brew install jq gh gitkb/tap/meta-cli -q
	@meta git update

refresh-repos: ## Add missing team-repos
	@brew install jq gh gitkb/tap/meta-cli -q
	@meta git update
	@gh api orgs/navikt/teams/teamdagpenger/repos --paginate | jq -r '[.[] | select(.archived == false and .name != "dagpenger" and (.name | endswith("-iac") | not))] | sort_by(.name) | "projects:", (.[] | "  \(.name): \(.ssh_url)")' > .meta.yaml
	@$(MAKE) clean-gitignore
	@./bin/update_settings_gradle.sh
	@git diff --exit-code || (echo "Please commit changes " && exit 1)

pull: ## Run git pull --all --rebase --autostash on all repos
	@meta --exclude . --parallel exec -- "$(root_dir)bin/pull_from_repo.sh"

mainline: ## Switch all repos to mainline (main/master)
	@meta --exclude . --parallel exec -- "$(root_dir)bin/switch_to_mainline.sh"

enforce_branch_protection: ## Set up standard branch protection for all repos
	@meta --exclude . exec -- "$(root_dir)bin/enforce_branch_protection.sh"

build: ## Run ./gradlew build
	@meta --exclude . --parallel exec -- "$(root_dir)bin/build.sh"

gw: ## Run ./gradlew <target> - (e.g run using make gw clean build)
	@meta --exclude . --parallel exec -- "$(root_dir)bin/gw.sh" $(filter-out $@,$(MAKECMDGOALS))

upgrade-gradle: ## Upgrade gradle in all projects - usage GRADLEW_VERSION=x.x.x make upgrade-gradle
	@meta --exclude . exec -- "$(root_dir)bin/upgrade_gradle.sh"
	script/upgrade_gradle.sh

check-if-up-to-date: ## check if all changes are commited and pushed - and that we are on the mainline with all changes pulled
	@meta --exclude . exec -- "$(root_dir)bin/check_if_up_to_date.sh" # --parallel seemed to skip some projects(?!)

list-local-commits: ## shows local, unpushed, commits
	@meta --exclude . exec -- sh -c 'git log --oneline origin/HEAD..HEAD | cat'

prepush-review: ## let's you look at local commits across all projects and decide if you want to push
	@meta --exclude . exec -- sh -c 'output=$$(git log --oneline origin/HEAD..HEAD) ; [ -n "$$output" ] && (git show --oneline origin/HEAD..HEAD | cat && echo "Pushe? (y/N)" && read a && [ "$$a" = "y" ] && git push) || true'

clean-gitignore: ## Remove duplicates from .gitignore
	@awk '!seen[$$0]++' .gitignore > .gitignore.tmp && mv .gitignore.tmp .gitignore

list-local-changes: ## shows local, uncommited changes
	@meta --exclude . exec -- git status --porcelain

distribute-template: ## Distribute template to all repositories
	@meta --exclude . --exclude "dp-service-template" exec -- "$(root_dir)bin/distribute-template.sh" $(filter-out $@,$(MAKECMDGOALS))

# Files to be kept in sync with template
SYNC_FILES := CODEOWNERS LICENSE.md buildSrc/build.gradle.kts .github/dependabot.yaml .github/workflows/dependabot-build.yaml
REPOSITORIES := $(filter-out dp-service-template/,$(wildcard */))

sync-templates: ## Sync files with template for each repository
	@for repo in $(REPOSITORIES); do \
		if [ ! -d "$$repo/.git" ]; then \
		 	continue; \
		fi; \
		for file in $(SYNC_FILES); do \
			src="dp-service-template/$$file"; \
			dest="$$repo$$file"; \
			if [ -e "$$dest" ]; then \
				cp "$$src" "$$dest"; \
			else \
				echo "File $$dest does not exist"; \
			fi; \
		done; \
	done

BUILDS.md: .meta.yaml ## Update build dashboard
	echo "# Build dashboard" > $@
	echo "| Repository | Status |" >> $@
	echo "| --- | --- |" >> $@
	meta --json project list | jq -r '.results[].data.name | select(. != ".")' | sort | while read repo; do \
	  if [ -f "$$repo/.github/workflows/deploy.yaml" ]; then \
	    echo "| [$$repo](https://github.com/navikt/$$repo/actions) | ![$$repo](https://github.com/navikt/$$repo/actions/workflows/deploy.yaml/badge.svg) |"; \
	  fi \
	done >> $@
