#!/usr/bin/env bash
set -euo pipefail

if command -v tofu >/dev/null 2>&1; then
  iac_bin="tofu"
elif command -v terraform >/dev/null 2>&1; then
  iac_bin="terraform"
else
  echo "[error] Neither tofu nor terraform is installed"
  echo "        Run: ./scripts/install-deps.sh"
  exit 1
fi

for cmd in ansible-playbook ssh make; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[error] Missing required command: $cmd"
    echo "        Run: ./scripts/install-deps.sh"
    exit 1
  fi
done

echo "[ok] IaC binary: $iac_bin"
echo "[ok] ansible-playbook available"
echo "[ok] ssh available"
echo "[ok] make available"

if [ ! -f "terraform/terraform.tfvars" ]; then
  echo "[warn] terraform/terraform.tfvars not found"
  echo "       Copy terraform/terraform.tfvars.example first"
else
  echo "[ok] terraform/terraform.tfvars found"

  ssh_key_path=""
  ssh_key_regex='^[[:space:]]*ssh_public_key_path[[:space:]]*=[[:space:]]*"([^"]+)"'
  while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*# ]]; then
      continue
    fi

    if [[ "$line" =~ $ssh_key_regex ]]; then
      ssh_key_path="${BASH_REMATCH[1]}"
      break
    fi
  done < "terraform/terraform.tfvars"

  if [ -n "$ssh_key_path" ]; then
    if [ -f "$ssh_key_path" ]; then
      echo "[ok] ssh public key found: $ssh_key_path"
    else
      echo "[error] ssh_public_key_path does not exist: $ssh_key_path"
      echo "        Update terraform/terraform.tfvars with an existing .pub key path"
      exit 1
    fi
  else
    echo "[warn] ssh_public_key_path not set in terraform/terraform.tfvars"
  fi

  for key_var in bootstrap_ssh_private_key_path ansible_public_key_path ansible_private_key_path; do
    key_path=""
    key_regex="^[[:space:]]*${key_var}[[:space:]]*=[[:space:]]*\"([^\"]+)\""

    while IFS= read -r line; do
      if [[ "$line" =~ ^[[:space:]]*# ]]; then
        continue
      fi

      if [[ "$line" =~ $key_regex ]]; then
        key_path="${BASH_REMATCH[1]}"
        break
      fi
    done < "terraform/terraform.tfvars"

    if [ -n "$key_path" ]; then
      if [ -f "$key_path" ]; then
        echo "[ok] ${key_var} found: $key_path"
      else
        echo "[error] ${key_var} does not exist: $key_path"
        echo "        Update terraform/terraform.tfvars with an existing file path"
        exit 1
      fi
    else
      echo "[warn] ${key_var} not set in terraform/terraform.tfvars"
    fi
  done

  python - <<'PY'
import json
import re
import ssl
import sys
import urllib.error
import urllib.request
from pathlib import Path

cfg = Path("terraform/terraform.tfvars").read_text()


def get_str(name: str):
    m = re.search(rf"^\s*{name}\s*=\s*\"([^\"]*)\"", cfg, re.M)
    return m.group(1) if m else None


def get_int(name: str):
    m = re.search(rf"^\s*{name}\s*=\s*([0-9]+)", cfg, re.M)
    return int(m.group(1)) if m else None


endpoint = get_str("proxmox_endpoint")
token_id = get_str("proxmox_api_token_id")
token_secret = get_str("proxmox_api_token_secret")
node = get_str("proxmox_node_name")
template_name = get_str("template_name")
template_vmid = get_int("template_vmid")

if not all([endpoint, token_id, token_secret, node]):
    print("[warn] Skipping template check: missing Proxmox endpoint/token/node values")
    raise SystemExit(0)

base = endpoint.rstrip("/")
if not base.endswith("/api2/json"):
    base = base + "/api2/json"

url = f"{base}/nodes/{node}/qemu"
req = urllib.request.Request(
    url,
    headers={"Authorization": f"PVEAPIToken={token_id}={token_secret}"},
)

try:
    with urllib.request.urlopen(req, context=ssl._create_unverified_context(), timeout=15) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
except urllib.error.URLError as exc:
    print(f"[warn] Skipping template check: unable to query Proxmox API ({exc})")
    raise SystemExit(0)

items = payload.get("data", [])
name_map = {item.get("name"): item for item in items if item.get("name")}
vmid_map = {int(item.get("vmid")): item for item in items if item.get("vmid") is not None}

template_name_set = template_name is not None and template_name.strip() != ""
template_vmid_set = template_vmid is not None

if template_name_set == template_vmid_set:
    print("[error] Set exactly one of template_name or template_vmid in terraform.tfvars")
    raise SystemExit(1)

if template_name_set:
    item = name_map.get(template_name)
    if item is None:
        names = sorted(name_map.keys())
        preview = ", ".join(names[:10]) if names else "<none>"
        print(f"[error] Clone source name not found on node '{node}': {template_name}")
        print(f"[info] Available VM/template names on node '{node}': {preview}")
        raise SystemExit(1)

    if int(item.get("template", 0)) != 1:
        print(f"[error] '{template_name}' exists but is not marked as a template")
        print("[info] Convert it with 'qm template <vmid>' or choose a real template source")
        raise SystemExit(1)
    else:
        print(f"[ok] clone template found by name: {template_name} (vmid {item.get('vmid')})")

if template_vmid_set:
    item = vmid_map.get(template_vmid)
    if item is None:
        vmids = sorted(vmid_map.keys())
        preview = ", ".join(str(v) for v in vmids[:10]) if vmids else "<none>"
        print(f"[error] Clone source vmid not found on node '{node}': {template_vmid}")
        print(f"[info] Available VM/template VMIDs on node '{node}': {preview}")
        raise SystemExit(1)

    if int(item.get("template", 0)) != 1:
        print(f"[error] VMID {template_vmid} exists but is not marked as a template")
        print("[info] Convert it with 'qm template <vmid>' or choose a real template source")
        raise SystemExit(1)
    else:
        print(f"[ok] clone template found by vmid: {template_vmid} (name {item.get('name')})")
PY
fi
