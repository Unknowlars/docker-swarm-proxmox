# Stacks

Each stack lives in its own directory: `stacks/<stack-name>/`

## Directory convention

```
stacks/
  <stack-name>/
    stack.yml.j2     Docker Swarm Compose template         (required)
    vars.yml         Non-secret Ansible variables           (optional)
    config/          Config files copied to GlusterFS       (optional)
```

## Deploying a stack

```bash
make deploy-stack STACK=<stack-name>

# Or with a secret:
GLANCE_BESZEL_TOKEN=xxx make deploy-stack STACK=glance
```

Via Ansible directly:
```bash
ansible-playbook -i ansible/inventory/hosts.yml \
  ansible/playbooks/deploy-stack.yml \
  -e stack_name=glance \
  -e "glance_beszel_token=$GLANCE_BESZEL_TOKEN"
```

## Adding a new stack

1. Create `stacks/<n>/stack.yml.j2` — use `{{ glusterfs_mount_point }}/docker-data/<n>/` for data dirs
2. Optionally add `stacks/<n>/vars.yml` for non-secret defaults
3. Optionally add `stacks/<n>/config/` with any config files to pre-populate
4. Run `make deploy-stack STACK=<n>`

## GlusterFS volume pattern

All stack volumes use bind-mounts into GlusterFS:

```yaml
volumes:
  my-data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: "{{ glusterfs_mount_point }}/docker-data/{{ stack_name }}/data"
```

The `deploy-stack.yml` playbook automatically creates `docker-data/<stack-name>/` on GlusterFS.
Subdirs within it (like `data/`, `config/`) must be created by your stack's vars.yml or template.
