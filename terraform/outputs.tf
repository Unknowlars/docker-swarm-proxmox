output "proxmox_api_url" {
  description = "Proxmox API URL used by the provider"
  value       = local.proxmox_api_url
}

output "manager_ip" {
  description = "Manager node IP"
  value       = one([for _, node in var.swarm_nodes : node.ip if node.role == "manager"])
}

output "worker_ips" {
  description = "Worker node IPs"
  value       = [for _, node in var.swarm_nodes : node.ip if node.role == "worker"]
}

output "swarm_nodes" {
  description = "Swarm node map"
  value = {
    for hostname, node in var.swarm_nodes : hostname => {
      vmid      = node.vmid
      ip        = node.ip
      role      = node.role
      cores     = coalesce(node.cores, var.vm_cores)
      memory_mb = coalesce(node.memory_mb, var.vm_memory_mb)
      disk_size = coalesce(node.disk_size, var.vm_disk_size)
    }
  }
}

output "ansible_inventory_path" {
  description = "Generated Ansible inventory path"
  value       = local_file.ansible_inventory.filename
}
