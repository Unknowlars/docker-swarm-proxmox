SHELL := /bin/bash

TOFU             ?= tofu
ANSIBLE_PLAYBOOK ?= ansible-playbook

TF_DIR    := terraform
ANS_DIR   := ansible
INVENTORY := $(ANS_DIR)/inventory/hosts.yml
TFVARS    ?= terraform.tfvars

STACK ?=

.PHONY: install-deps preflight init init-upgrade fmt validate plan apply \
        clean-known-hosts bootstrap-access configure-docker configure-glusterfs configure-network \
        configure configure-alloy verify deploy-stack remove-stack smoke-clean destroy

# ── Local setup ────────────────────────────────────────────────────────────────

install-deps:
	./scripts/install-deps.sh

preflight:
	./scripts/preflight.sh

# ── Terraform / OpenTofu ───────────────────────────────────────────────────────

init:
	$(TOFU) -chdir=$(TF_DIR) init

init-upgrade:
	$(TOFU) -chdir=$(TF_DIR) init -upgrade

fmt:
	$(TOFU) -chdir=$(TF_DIR) fmt -recursive

validate:
	$(TOFU) -chdir=$(TF_DIR) validate

plan: preflight
	$(TOFU) -chdir=$(TF_DIR) plan -var-file=$(TFVARS)

apply: preflight
	$(TOFU) -chdir=$(TF_DIR) apply -auto-approve -var-file=$(TFVARS)

destroy:
	$(TOFU) -chdir=$(TF_DIR) destroy -auto-approve -var-file=$(TFVARS)

# ── Ansible ────────────────────────────────────────────────────────────────────

clean-known-hosts:
	@for ip in $(shell grep 'ansible_host' $(INVENTORY) | awk '{print $$2}'); do \
		ssh-keygen -R $$ip 2>/dev/null || true; \
	done
	@echo "[ok] Cleared known_hosts entries for all swarm nodes"

bootstrap-access:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/bootstrap-access.yml

configure-docker:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/configure-docker.yml

configure-glusterfs:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/configure-glusterfs.yml

configure-network:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/configure-swarm-network.yml

configure-alloy:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/configure-alloy.yml

# Full configure: bootstrap → docker → swarm → glusterfs → overlay network
configure: bootstrap-access
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/site.yml

verify:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/verify.yml

# ── Stack management ───────────────────────────────────────────────────────────
# Usage:
#   make deploy-stack STACK=glance
#   GLANCE_BESZEL_TOKEN=xxx make deploy-stack STACK=glance
#
#   LOKI_S3_ACCESS_KEY_ID=xx \
#   LOKI_S3_SECRET_ACCESS_KEY=yy \
#   GRAFANA_ADMIN_PASSWORD=zz \
#   make deploy-stack STACK=monitoring

deploy-stack:
	@test -n "$(STACK)" || (echo "ERROR: STACK is not set. Usage: make deploy-stack STACK=<n>" && exit 1)
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/deploy-stack.yml \
		-e stack_name=$(STACK) \
		$(if $(GLANCE_BESZEL_TOKEN),-e "glance_beszel_token=$(GLANCE_BESZEL_TOKEN)") \
		$(if $(LOKI_S3_ACCESS_KEY_ID),-e "loki_s3_access_key_id=$(LOKI_S3_ACCESS_KEY_ID)") \
		$(if $(LOKI_S3_SECRET_ACCESS_KEY),-e "loki_s3_secret_access_key=$(LOKI_S3_SECRET_ACCESS_KEY)") \
		$(if $(GRAFANA_ADMIN_PASSWORD),-e "grafana_admin_password=$(GRAFANA_ADMIN_PASSWORD)")

remove-stack:
	@test -n "$(STACK)" || (echo "ERROR: STACK is not set. Usage: make remove-stack STACK=<n>" && exit 1)
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/remove-stack.yml \
		-e stack_name=$(STACK)

smoke-clean:
	test -f "$(INVENTORY)"
	$(ANSIBLE_PLAYBOOK) -i $(INVENTORY) $(ANS_DIR)/playbooks/cleanup-smoke.yml