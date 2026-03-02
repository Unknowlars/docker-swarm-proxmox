locals {
  template_name_provided = var.template_name != null && trimspace(var.template_name) != ""
  template_vmid_provided = var.template_vmid != null

  # Resolve glusterfs storage pool — fall back to OS pool if not set
  glusterfs_pool = coalesce(var.glusterfs_storage_pool, var.storage_pool)
}

resource "proxmox_vm_qemu" "swarm_nodes" {
  for_each = var.swarm_nodes

  name        = each.key
  target_node = var.proxmox_node_name
  vmid        = each.value.vmid

  clone      = local.template_name_provided ? var.template_name : null
  clone_id   = local.template_vmid_provided ? var.template_vmid : null
  full_clone = true
  os_type    = "cloud-init"

  lifecycle {
    precondition {
      condition     = local.template_name_provided != local.template_vmid_provided
      error_message = "Set exactly one clone source: template_name or template_vmid."
    }
  }

  start_at_node_boot = true
  vm_state           = "running"
  agent              = 1
  memory             = coalesce(each.value.memory_mb, var.vm_memory_mb)
  scsihw             = "virtio-scsi-single"
  boot               = "order=scsi0"
  bootdisk           = "scsi0"

  cpu {
    cores   = coalesce(each.value.cores, var.vm_cores)
    sockets = 1
    type    = "host"
  }

  disks {
    scsi {
      # scsi0 — OS disk
      scsi0 {
        disk {
          storage  = var.storage_pool
          size     = coalesce(each.value.disk_size, var.vm_disk_size)
          iothread = true
        }
      }

      # scsi1 — dedicated GlusterFS brick disk
      # Ansible will partition, format (XFS), and mount this as the GlusterFS brick.
      scsi1 {
        disk {
          storage  = local.glusterfs_pool
          size     = coalesce(each.value.glusterfs_disk_size, var.glusterfs_disk_size)
          iothread = true
        }
      }
    }

    ide {
      ide2 {
        cloudinit {
          storage = var.storage_pool
        }
      }
    }
  }

  network {
    id     = 0
    bridge = var.network_bridge
    model  = "virtio"
  }

  serial {
    id   = 0
    type = "socket"
  }

  ciuser       = var.cloud_init_user
  nameserver   = var.dns_server
  searchdomain = var.search_domain
  ipconfig0    = "ip=${each.value.ip}/${var.network_cidr},gw=${var.network_gateway}"
  sshkeys      = trimspace(file(var.ssh_public_key_path))
}

resource "local_file" "ansible_inventory" {
  depends_on = [proxmox_vm_qemu.swarm_nodes]

  filename = "${path.module}/../ansible/inventory/hosts.yml"
  content = templatefile("${path.module}/templates/ansible_inventory.tftpl", {
    ansible_connection_user             = var.ansible_account_username
    ansible_connection_private_key_path = var.ansible_private_key_path
    ansible_ssh_common_args             = var.ansible_ssh_common_args
    ansible_python_interpreter          = var.ansible_python_interpreter
    bootstrap_user                      = var.cloud_init_user
    bootstrap_ssh_private_key_path      = var.bootstrap_ssh_private_key_path
    bootstrap_ssh_common_args           = var.bootstrap_ssh_common_args
    ansible_managed_user                = var.ansible_account_username
    ansible_managed_public_key          = trimspace(file(var.ansible_public_key_path))
    ansible_managed_sudo_nopasswd       = var.ansible_managed_sudo_nopasswd
    manager_hosts = {
      for hostname, node in var.swarm_nodes : hostname => node
      if node.role == "manager"
    }
    worker_hosts = {
      for hostname, node in var.swarm_nodes : hostname => node
      if node.role == "worker"
    }
  })
  file_permission = "0644"
}
