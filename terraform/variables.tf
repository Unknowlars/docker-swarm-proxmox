variable "proxmox_endpoint" {
  description = "Proxmox UI endpoint. /api2/json is added automatically when needed."
  type        = string
  default     = "https://192.168.0.215:8006"
}

variable "proxmox_api_token_id" {
  description = "Proxmox API token ID in format user@realm!tokenid"
  type        = string
  sensitive   = true
}

variable "proxmox_api_token_secret" {
  description = "Proxmox API token secret"
  type        = string
  sensitive   = true
}

variable "proxmox_tls_insecure" {
  description = "Set true if Proxmox uses a self-signed certificate"
  type        = bool
  default     = true
}

variable "proxmox_node_name" {
  description = "Proxmox node name where VMs are created"
  type        = string
}

variable "template_name" {
  description = "Name of the cloud-init VM template to clone (set this OR template_vmid)"
  type        = string
  default     = null
  nullable    = true
}

variable "template_vmid" {
  description = "VMID of the cloud-init VM template to clone (set this OR template_name)"
  type        = number
  default     = null
  nullable    = true
}

variable "storage_pool" {
  description = "Proxmox storage for VM disks"
  type        = string
  default     = "local-lvm"
}

variable "network_bridge" {
  description = "Proxmox bridge for VM networking"
  type        = string
  default     = "vmbr0"
}

variable "network_cidr" {
  description = "CIDR prefix length for the swarm node subnet"
  type        = number
  default     = 24
}

variable "network_gateway" {
  description = "Default gateway for swarm nodes"
  type        = string
}

variable "dns_server" {
  description = "Primary DNS server for swarm nodes"
  type        = string
}

variable "search_domain" {
  description = "Search domain passed to cloud-init"
  type        = string
  default     = "lan"
}

variable "cloud_init_user" {
  description = "Default SSH user on cloud-init VMs"
  type        = string
  default     = "ubuntu"
}

variable "ssh_public_key_path" {
  description = "Absolute path to the public SSH key used for VM access"
  type        = string

  validation {
    condition     = fileexists(var.ssh_public_key_path)
    error_message = "ssh_public_key_path must point to an existing local public key file."
  }
}

variable "bootstrap_ssh_private_key_path" {
  description = "Absolute path to the private SSH key used for initial bootstrap access (cloud_init_user)"
  type        = string

  validation {
    condition     = fileexists(var.bootstrap_ssh_private_key_path)
    error_message = "bootstrap_ssh_private_key_path must point to an existing local private key file."
  }
}

variable "ansible_account_username" {
  description = "Username Ansible uses for normal operations after bootstrap"
  type        = string
  default     = "ansible"

  validation {
    condition     = trimspace(var.ansible_account_username) != ""
    error_message = "ansible_account_username must not be empty."
  }
}

variable "ansible_public_key_path" {
  description = "Absolute path to the public SSH key installed for ansible_account_username"
  type        = string

  validation {
    condition     = fileexists(var.ansible_public_key_path)
    error_message = "ansible_public_key_path must point to an existing local public key file."
  }
}

variable "ansible_private_key_path" {
  description = "Absolute path to the private SSH key used by Ansible after bootstrap"
  type        = string

  validation {
    condition     = fileexists(var.ansible_private_key_path)
    error_message = "ansible_private_key_path must point to an existing local private key file."
  }
}

variable "ansible_python_interpreter" {
  description = "Python interpreter path used by Ansible on target nodes"
  type        = string
  default     = "/usr/bin/python3"
}

variable "ansible_ssh_common_args" {
  description = "Common SSH options for normal Ansible connections"
  type        = string
  default     = "-o IdentitiesOnly=yes"
}

variable "bootstrap_ssh_common_args" {
  description = "Common SSH options for bootstrap Ansible connections"
  type        = string
  default     = "-o IdentitiesOnly=yes"
}

variable "ansible_managed_sudo_nopasswd" {
  description = "Whether to grant passwordless sudo to ansible_account_username"
  type        = bool
  default     = true
}

variable "vm_cores" {
  description = "vCPU cores per swarm node"
  type        = number
  default     = 2
}

variable "vm_memory_mb" {
  description = "Memory in MB per swarm node"
  type        = number
  default     = 4096
}

variable "vm_disk_size" {
  description = "Disk size for each node in Proxmox format (for example 32G)"
  type        = string
  default     = "32G"
}

variable "swarm_nodes" {
  description = "Static node definitions for the swarm cluster"
  type = map(object({
    vmid      = number
    ip        = string
    role      = string
    cores     = optional(number)
    memory_mb = optional(number)
    disk_size           = optional(string)
    glusterfs_disk_size = optional(string)
  }))

  default = {
    swarm-mgr-1 = {
      vmid = 9101
      ip   = "192.168.0.241"
      role = "manager"
    }
    swarm-wrk-1 = {
      vmid = 9102
      ip   = "192.168.0.242"
      role = "worker"
    }
    swarm-wrk-2 = {
      vmid = 9103
      ip   = "192.168.0.243"
      role = "worker"
    }
  }

  validation {
    condition     = length([for _, node in var.swarm_nodes : node if node.role == "manager"]) == 1
    error_message = "swarm_nodes must include exactly one node with role=manager."
  }

  validation {
    condition     = length([for _, node in var.swarm_nodes : node if node.role == "worker"]) == 2
    error_message = "swarm_nodes must include exactly two nodes with role=worker."
  }

  validation {
    condition     = length([for _, node in var.swarm_nodes : node if contains(["manager", "worker"], node.role)]) == length(var.swarm_nodes)
    error_message = "Each swarm_nodes role must be either manager or worker."
  }

  validation {
    condition     = alltrue([for _, node in var.swarm_nodes : coalesce(node.cores, var.vm_cores) >= 1])
    error_message = "Each node must have at least 1 vCPU core."
  }

  validation {
    condition     = alltrue([for _, node in var.swarm_nodes : coalesce(node.memory_mb, var.vm_memory_mb) >= 512])
    error_message = "Each node must have at least 512 MB memory."
  }

  validation {
    condition     = length(distinct([for _, node in var.swarm_nodes : node.vmid])) == length(var.swarm_nodes)
    error_message = "Each node VMID must be unique."
  }

  validation {
    condition     = length(distinct([for _, node in var.swarm_nodes : node.ip])) == length(var.swarm_nodes)
    error_message = "Each node IP address must be unique."
  }
}

# ── GlusterFS brick disk ───────────────────────────────────────────────────────

variable "glusterfs_disk_size" {
  description = "Size of the dedicated GlusterFS brick disk added to each node (Proxmox format, e.g. 50G)"
  type        = string
  default     = "50G"
}

variable "glusterfs_storage_pool" {
  description = "Proxmox storage pool for the GlusterFS brick disk. Falls back to storage_pool if null."
  type        = string
  default     = null
  nullable    = true
}
