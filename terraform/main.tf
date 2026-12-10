terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.66"
    }
  }
}

variable "pm_token"       { 
  type      = string
  sensitive = true 
}
variable "ssh_public_key" { type = string }
variable "app_name"       { default = "flask-demo" }
variable "framework"      { default = "flask" }
variable "repo_url"       { default = "https://github.com/Mariem-277/flask-demo" }
variable "branch"         { default = "main" }
variable "ip"             { default = "192.168.234.10" }

provider "proxmox" {
  endpoint  = "https://192.168.234.132:8006/"
  api_token = var.pm_token
  insecure  = true
}

resource "proxmox_virtual_environment_container" "app" {
  node_name    = "pve"
  unprivileged = true

  initialization {
    hostname = var.app_name
    ip_config {
      ipv4 {
        address = "${var.ip}/24"
        gateway = "192.168.234.2"
      }
    }
    dns {
      servers = ["192.168.234.2"]
    }
    user_account {
      keys = [var.ssh_public_key]
    }
  }

  cpu {
    cores = 1
  }

  memory {
    dedicated = 512
  }

  disk {
    datastore_id = "local-lvm"
    size         = 4
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr0"
  }

  operating_system {
    template_file_id = "local:vztmpl/ubuntu-24.04-standard_24.04-2_amd64.tar.zst"
    type             = "ubuntu"
  }

  features {
    nesting = true
  }

  started = true
}

resource "terraform_data" "deploy" {
  depends_on = [proxmox_virtual_environment_container.app]

  connection {
    type        = "ssh"
    user        = "root"
    host        = var.ip
    private_key = file("~/.ssh/id_ed25519")
    timeout     = "3m"
  }

  provisioner "file" {
    source      = "${path.module}/scripts/install_framework.sh"
    destination = "/root/install_framework.sh"
  }

  provisioner "file" {
    source      = "${path.module}/scripts/deploy_app.sh"
    destination = "/root/deploy_app.sh"
  }

  provisioner "remote-exec" {
    inline = [
      "sed -i 's/\\r$//' /root/install_framework.sh /root/deploy_app.sh",
      "chmod +x /root/install_framework.sh /root/deploy_app.sh",
      "/root/install_framework.sh ${var.framework}",
      "/root/deploy_app.sh ${var.framework} ${var.repo_url} ${var.branch} ${var.app_name}",
    ]
  }
}

output "url" {
  value = "http://${var.ip}"
}
