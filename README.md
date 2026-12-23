# CopperAlma10

## Purpose
The Copper image converts a vendor-provided AlmaLinux ISO into a Proxmox
template for booting guests. It's meant to be as bare-bones as possible:
the absolute minimum of packages is installed in the Copper image to save
time and resources on bare metal. However, it requires the full DVD ISO
since certain packages may not be available during an air-gapped build.

## Prerequisites

* **Packer** >= 1.8 with the `proxmox` builder plugin (`packer init`
  installs it from the template).
* **mkisofs** (`genisoimage` / `xorriso` package) to build the kickstart CDROM.
* **OpenSSL** for password hash generation (`openssl passwd -6`).
* A Proxmox VE 8.x host with an API token that can create VMs and upload
  ISOs to the `local` storage on node `ugli`.
* The **AlmaLinux 10.3 DVD ISO** on the NFS share
  `192.168.137.3:/volume1/ProxmoxISOs`.

Pinned ISO checksum (AlmaLinux 10.3 x86_64 DVD):

```
f74ae9c4a8e7e3e70147534856ea276f71649d16c70b7d3ec80d0905a7b93982
```

This is baked into `packer/proxmox.pkr.hcl` as `iso_checksum`. Packer
refuses to boot the ISO if it doesn't match, so if the template ever
rejects the ISO, verify the share contents before re-pinning.

## NFS mount requirement

The Packer proxmox builder cannot fetch directly from an NFS share, so the
build host must mount the share locally:

```shell
mount -t nfs 192.168.137.3:/volume1/ProxmoxISOs /mnt
```

The template defaults `iso_url` to `file:///mnt/AlmaLinux-10.3-x86_64-dvd.iso`.
Set the `ISO_URL` environment variable to override it (e.g. a different
path or an https mirror) without editing the template.

## Build Instructions
```shell
cd packer
export PACKER_USERNAME="user@pve!tokenid"
export PACKER_TOKEN="yourpackertoken"
./build.sh
```

`build.sh` generates a random password, hashes it, injects the hash into
the kickstart file, builds the kickstart CDROM, runs Packer, and restores
the placeholder — including on failure (a `trap` guarantees cleanup).
A successful build leaves a new template named
`copper-almalinux10-<epoch>` in Proxmox.

### Jenkins
The `Jenkinsfile` runs the same build inside the `voight/packer-terraform:1.1`
container on the Kubernetes agent. It expects a `proxmox_token`
username/password credential whose username is the `user@pve!tokenid` form
and whose password is the token secret. The PVE API token is passed to
curl through the shell environment, not through Groovy strings.

## What happens at each stage of the build

#### build.sh
1. Generate a random password
2. SHA512 hash the password with `openssl passwd -6`
3. Inject the SHA512 hash into `http/ks.cfg` (restored on exit via trap)
4. `mkisofs` the `http/` directory into a kickstart CDROM
5. Run Packer with the template
6. Remove the local kickstart CDROM

#### packer/proxmox.pkr.hcl
1. Establish variables (ISO URL/checksum, kickstart ISO name/checksum,
   template name, node, storage)
2. Establish builder
    1. proxmox builder against `https://192.168.137.7:8006`
    2. Resources: 8 GB RAM, 2 cores, 48 GB disk, q35 machine, OVMF BIOS
    3. Boot command sends keys to the anaconda installer with
       `text ks=cdrom:` to consume the kickstart
    4. Attaches the kickstart CDROM on sata0
3. Establish provisioners
    1. sudoers — defines who is allowed to sudo
    2. cloud.cfg — establishes data for cloud-init
    3. voight-ca.pem — internal CA bundle
    4. ansible.sh — store DNA, copy files, install ansible
    5. init.yaml — dracut rebuild, SKEL permissions, package updates
    6. cleanup.sh — remove unnecessary files and shrink filesystems

#### http/ks.cfg (Kickstart)
1. Install from CDROM
2. Define locale to en_US.UTF-8
3. Declare US keyboard
4. Declare boot networking
5. Lock root account
6. Enable the `copper` user (wheel group)
7. Enable firewalld
8. Enforce SELinux
9. Declare timeout for bootloader
10. Format virtual disk / declare partitions (STIG layout)
11. Enable SSH
12. Reboot

### Packages installed
* @Core
* OpenSCAP scanner
* OpenSCAP default security guides
* Dracut-FIPS (verify availability on EL10 — see below)
* AIDE
* PAM PKCS11 (verify availability on EL10 — see below)
* NetworkManager and dependencies
* Wget
* Unzip
* Cloud-init and dependencies (installed in %post)
* Python3-pip (installed in %post)
* qemu-guest-agent (installed in %post)

## Known EL9/EL10 kickstart changes
* `GeoIP` was removed from EL9+ repositories — it is commented out in
  `ks.cfg`.
* `authconfig` and `services --enabled=` kickstart commands are deprecated
  in EL9+; both are commented out. NetworkManager and sshd are enabled by
  default, and authselect (the default) already uses shadow passwords with
  sha512.
* `dracut-fips` and `pam_pkcs11` are still requested — confirm they exist
  for AlmaLinux 10 before the first build; if not, drop them from the
  `%packages` section. Note that `dracut -f` alone does **not** enable FIPS;
  that requires the `fips=1` kernel argument or `fips-mode-setup --enable`.