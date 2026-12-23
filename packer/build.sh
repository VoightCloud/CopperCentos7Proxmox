#!/bin/bash
# Build an AlmaLinux 10.3 Proxmox template.
#
# Requires the NFS share 192.168.137.3:/volume1/ProxmoxISOs to be mounted at
# /mnt on the build host (or set ISO_URL to override).
set -euo pipefail
cd "$(dirname "$0")"

restore_ks() {
    sed -i -E "s|\-\-password=(.*)|--password=randpass|g" http/ks.cfg
}
trap restore_ks EXIT

password=$(openssl rand -base64 9)
epoch=$(date +%s)
export ksisoname="ks-proxmox-${epoch}.iso"
export templateName="copper-almalinux10-${epoch}"
hash=$(openssl passwd -6 "$password")

sed -i -E "s|\-\-password=(.*)|--password=$hash|g" http/ks.cfg
mkisofs -o "${ksisoname}" http
export ksisochecksum="sha256:$(sha256sum "${ksisoname}" | awk '{print $1}')"

packer init proxmox.pkr.hcl
packer build --force proxmox.pkr.hcl

rm -f "${ksisoname}"