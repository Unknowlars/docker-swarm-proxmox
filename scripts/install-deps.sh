#!/usr/bin/env bash
set -euo pipefail

log() {
  printf '[info] %s\n' "$*"
}

warn() {
  printf '[warn] %s\n' "$*" >&2
}

fail() {
  printf '[error] %s\n' "$*" >&2
  exit 1
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
  SUDO=""
else
  if have_cmd sudo; then
    SUDO="sudo"
  else
    fail "sudo is required to install missing packages"
  fi
fi

detect_package_manager() {
  if have_cmd apt-get; then
    echo "apt"
    return
  fi

  if have_cmd dnf; then
    echo "dnf"
    return
  fi

  if have_cmd yum; then
    echo "yum"
    return
  fi

  if have_cmd pacman; then
    echo "pacman"
    return
  fi

  if have_cmd zypper; then
    echo "zypper"
    return
  fi

  fail "Unsupported package manager. Install dependencies manually."
}

PKG_MGR="$(detect_package_manager)"
APT_UPDATED=0

apt_update_if_needed() {
  if [[ "$PKG_MGR" == "apt" && "$APT_UPDATED" -eq 0 ]]; then
    log "Running apt-get update"
    $SUDO apt-get update
    APT_UPDATED=1
  fi
}

install_packages() {
  local packages=("$@")

  if [[ "${#packages[@]}" -eq 0 ]]; then
    return 0
  fi

  case "$PKG_MGR" in
    apt)
      apt_update_if_needed
      $SUDO apt-get install -y "${packages[@]}"
      ;;
    dnf)
      $SUDO dnf install -y "${packages[@]}"
      ;;
    yum)
      $SUDO yum install -y "${packages[@]}"
      ;;
    pacman)
      $SUDO pacman -S --needed --noconfirm "${packages[@]}"
      ;;
    zypper)
      $SUDO zypper --non-interactive install "${packages[@]}"
      ;;
  esac
}

install_packages_optional() {
  local packages=("$@")

  if [[ "${#packages[@]}" -eq 0 ]]; then
    return 0
  fi

  case "$PKG_MGR" in
    apt)
      apt_update_if_needed
      if $SUDO apt-get install -y "${packages[@]}"; then
        return 0
      fi
      ;;
    dnf)
      if $SUDO dnf install -y "${packages[@]}"; then
        return 0
      fi
      ;;
    yum)
      if $SUDO yum install -y "${packages[@]}"; then
        return 0
      fi
      ;;
    pacman)
      if $SUDO pacman -S --needed --noconfirm "${packages[@]}"; then
        return 0
      fi
      ;;
    zypper)
      if $SUDO zypper --non-interactive install "${packages[@]}"; then
        return 0
      fi
      ;;
  esac

  return 1
}

map_pkg_name() {
  local tool="$1"

  case "$PKG_MGR" in
    apt)
      case "$tool" in
        make) echo "make" ;;
        curl) echo "curl" ;;
        tar) echo "tar" ;;
        unzip) echo "unzip" ;;
        ssh) echo "openssh-client" ;;
        ansible-playbook) echo "ansible" ;;
      esac
      ;;
    dnf|yum)
      case "$tool" in
        make) echo "make" ;;
        curl) echo "curl" ;;
        tar) echo "tar" ;;
        unzip) echo "unzip" ;;
        ssh) echo "openssh-clients" ;;
        ansible-playbook) echo "ansible" ;;
      esac
      ;;
    pacman)
      case "$tool" in
        make) echo "make" ;;
        curl) echo "curl" ;;
        tar) echo "tar" ;;
        unzip) echo "unzip" ;;
        ssh) echo "openssh" ;;
        ansible-playbook) echo "ansible" ;;
      esac
      ;;
    zypper)
      case "$tool" in
        make) echo "make" ;;
        curl) echo "curl" ;;
        tar) echo "tar" ;;
        unzip) echo "unzip" ;;
        ssh) echo "openssh" ;;
        ansible-playbook) echo "ansible" ;;
      esac
      ;;
  esac
}

dedupe_packages() {
  local input=("$@")
  local output=()
  local pkg
  declare -A seen=()

  for pkg in "${input[@]}"; do
    if [[ -z "$pkg" ]]; then
      continue
    fi

    if [[ -z "${seen[$pkg]:-}" ]]; then
      output+=("$pkg")
      seen["$pkg"]=1
    fi
  done

  if [[ "${#output[@]}" -gt 0 ]]; then
    printf '%s\n' "${output[@]}"
  fi
}

cpu_arch_to_tofu_arch() {
  local raw_arch="$1"

  case "$raw_arch" in
    x86_64|amd64) echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    armv7l|armv6l|armhf) echo "arm" ;;
    *) return 1 ;;
  esac
}

fetch_latest_tofu_version() {
  local version

  version="$(
    curl -fsSL "https://api.github.com/repos/opentofu/opentofu/releases/latest" |
      sed -n 's/.*"tag_name": "v\([0-9][^"]*\)".*/\1/p' |
      head -n1
  )"

  if [[ -z "$version" ]]; then
    return 1
  fi

  echo "$version"
}

install_opentofu_release_package() {
  local version arch package_ext asset_url tmp_file

  if [[ -n "${OPEN_TOFU_VERSION:-}" ]]; then
    version="$OPEN_TOFU_VERSION"
  else
    version="$(fetch_latest_tofu_version)" || return 1
  fi

  arch="$(cpu_arch_to_tofu_arch "$(uname -m)")" || return 1

  case "$PKG_MGR" in
    apt)
      package_ext="deb"
      ;;
    dnf|yum|zypper)
      package_ext="rpm"
      ;;
    *)
      return 1
      ;;
  esac

  asset_url="https://github.com/opentofu/opentofu/releases/download/v${version}/tofu_${version}_${arch}.${package_ext}"
  tmp_file="$(mktemp "/tmp/tofu_${version}_${arch}.XXXX.${package_ext}")"

  log "Downloading OpenTofu ${version} (${arch})"
  curl -fL "$asset_url" -o "$tmp_file"

  case "$PKG_MGR" in
    apt)
      apt_update_if_needed
      $SUDO apt-get install -y "$tmp_file"
      ;;
    dnf)
      $SUDO dnf install -y "$tmp_file"
      ;;
    yum)
      $SUDO yum install -y "$tmp_file"
      ;;
    zypper)
      $SUDO zypper --non-interactive install "$tmp_file"
      ;;
  esac

  rm -f "$tmp_file"
}

install_opentofu_release_archive() {
  local version arch asset_url tmp_dir tmp_tar install_dir

  if [[ -n "${OPEN_TOFU_VERSION:-}" ]]; then
    version="$OPEN_TOFU_VERSION"
  else
    version="$(fetch_latest_tofu_version)" || return 1
  fi

  arch="$(cpu_arch_to_tofu_arch "$(uname -m)")" || return 1
  asset_url="https://github.com/opentofu/opentofu/releases/download/v${version}/tofu_${version}_linux_${arch}.tar.gz"

  tmp_dir="$(mktemp -d "/tmp/tofu_${version}_${arch}.XXXX")"
  tmp_tar="${tmp_dir}/tofu.tar.gz"

  log "Downloading OpenTofu ${version} archive (${arch})"
  curl -fL "$asset_url" -o "$tmp_tar"
  tar -xzf "$tmp_tar" -C "$tmp_dir"

  if [[ ! -f "${tmp_dir}/tofu" ]]; then
    rm -rf "$tmp_dir"
    return 1
  fi

  install_dir="${OPEN_TOFU_INSTALL_DIR:-/usr/local/bin}"
  $SUDO mkdir -p "$install_dir"
  $SUDO install -m 0755 "${tmp_dir}/tofu" "${install_dir}/tofu"

  rm -rf "$tmp_dir"
}

install_iac_binary() {
  if have_cmd tofu || have_cmd terraform; then
    return 0
  fi

  log "No IaC binary found (tofu/terraform). Installing OpenTofu"

  if install_packages_optional opentofu; then
    return 0
  fi

  if install_opentofu_release_package; then
    return 0
  fi

  if install_opentofu_release_archive; then
    return 0
  fi

  warn "OpenTofu automatic install failed, trying Terraform package"
  if install_packages_optional terraform; then
    return 0
  fi

  fail "Could not install OpenTofu automatically. Install OpenTofu or Terraform manually."
}

check_and_install_base_dependencies() {
  local required_tools=(make curl tar unzip ssh ansible-playbook)
  local missing_packages=()
  local tool package

  for tool in "${required_tools[@]}"; do
    if ! have_cmd "$tool"; then
      package="$(map_pkg_name "$tool")"
      missing_packages+=("$package")
    fi
  done

  mapfile -t missing_packages < <(dedupe_packages "${missing_packages[@]}")

  if [[ "${#missing_packages[@]}" -gt 0 ]]; then
    log "Installing missing base packages: ${missing_packages[*]}"
    install_packages "${missing_packages[@]}"
  else
    log "Base dependencies already installed"
  fi
}

print_versions() {
  log "Dependency summary:"

  if have_cmd tofu; then
    printf '  - %s\n' "$(tofu version | head -n1)"
  elif have_cmd terraform; then
    printf '  - %s\n' "$(terraform version | head -n1)"
  fi

  printf '  - %s\n' "$(ansible-playbook --version | head -n1)"
  printf '  - %s\n' "$(ssh -V 2>&1 | head -n1)"
  printf '  - %s\n' "$(make --version | head -n1)"
}

main() {
  log "Using package manager: $PKG_MGR"
  check_and_install_base_dependencies
  install_iac_binary

  if ! have_cmd ansible-playbook; then
    fail "ansible-playbook is still missing after installation"
  fi

  if ! have_cmd ssh; then
    fail "ssh is still missing after installation"
  fi

  if ! have_cmd make; then
    fail "make is still missing after installation"
  fi

  if ! have_cmd tofu && ! have_cmd terraform; then
    fail "Neither tofu nor terraform is installed after setup"
  fi

  install_ansible_collections
  print_versions
  log "All required dependencies are available"
}

install_ansible_collections() {
  log "Installing required Ansible Galaxy collections"
  ansible-galaxy collection install grafana.grafana --ignore-errors || true
}

main "$@"
