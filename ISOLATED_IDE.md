<!-- File: ISOLATED_IDE.md -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
<!-- Copyright 2026 reeloc10 -->

# Isolated IDE & Language Playground (Bubblewrap + Sysroot)

- A lightweight, minimal-privilege development and experimentation environment built from first principles using Bubblewrap (`bwrap`) namespaces and raw RPM sysroots—avoiding background daemons, Docker overhead, and host pollution.

- Built and tested on Fedora 45

## 1. Initializing a Dedicated Sysroot Playground

Create a clean directory structure for a new language runtime, compiler toolchain, or experimental project:

```bash
mkdir -p /var/tmp/isolation/playgrounds/lang_name/sysroot
mkdir -p /var/tmp/isolation/playgrounds/lang_name/workspace
```

## 2. Extracting Target Packages Without Global Installation

- See [fedora-setup](https://github.com/reeloc10/fedora-setup) for review and demonstration of isolated clangd environment for `llama.cpp` isolated build from source.
- Specifically, [PACKAGES.md](https://github.com/reeloc10/fedora-setup/blob/main/PACKAGES.md).
- It should include details of:
1. `dnf download`
1. `rpm --checksig`
1. `rpm2cpio "$F" | cpio -idmv -D`

> [!CAUTION]
> It is recommended to run `rpm --checksig *.rpm` after every download, and verify that dnf is configured to perform signature check on rpm content.

 For example:
```bash
dnf --dump-main-config | grep gpg
# Expected:
# gpgcheck = 1
# gpgcheck_policy = all
# gpgkey_dns_verification = 0
# localpkg_gpgcheck = 1
# pkg_gpgcheck = 1
# repo_gpgcheck = 1
```
```bash
rpm --checksig *.rpm
# Expected: <package>.fc45.x86_64.rpm: digests signatures OK
```

## 3. Running the Sandbox via `bwrap`

Launch Neovim, a custom compiler, or an interactive language shell inside the isolated namespace:

```bash
# Only `/var/tmp/isolation/playgrounds/lang_name/workspace` can be modified.
bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --ro-bind /var/tmp/isolation/playgrounds/lang_name/sysroot /sysroot \
  --ro-bind /var/tmp/isolation/playgrounds/lang_name/workspace /workspace \
  --bind /var/tmp/isolation/playgrounds/scratchpad /muteable \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin:/bin:/workspace \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64 \
  --chdir /workspace \
  /sysroot/usr/bin/bash  # or any other application by its mounted path, usually ro binded.
```

- Network is blocked, and so are most writes to files.

---

## Sysroot Isolation vs. Traditional Containers

| Feature / Dimension | Sysroot + Bubblewrap (`bwrap`) | Traditional Containers (Docker / Podman / LXC) |
| :--- | :--- | :--- |
| **Daemon & Privilege** | **Minimal-privilege.** Runs entirely via standard user namespaces (`unshare --user`) without requiring a background daemon (like `dockerd`). | Requires a background service daemon running as root (or rootless container runtime daemon) to manage namespaces and network bridges. |
| **Storage & Image Layers** | **Manual RPM extraction.** Built incrementally using `dnf download` and `rpm2cpio` directly into a flat directory tree (`/sysroot`), avoiding layered storage overhead. | **OCI Image Layers.** Uses union filesystems (OverlayFS) and layered tarballs downloaded from container registries. |
| **Kernel & OS Boundary** | **Shared Host Kernel.** Directly shares the host Linux kernel while strictly isolating filesystems, mount points, PIDs, and networks via kernel namespaces. | **Shared Host Kernel.** Also shares the host Linux kernel (unlike full virtual machines), but wraps rootfs in a standardized container image format. |
| **Overhead & Footprint** | **Minimalist.** Only contains the exact binaries and RPMs you manually unpack, keeping storage footprint tiny and boot/startup instantaneous. | **Moderate to Heavy.** Often includes pre-packaged base images, package managers, and init systems unless explicitly built from scratch (e.g., `scratch`). |
| **Readonly Libraries In memory** | **Same** libraries code allows serving multiple applications | **Redundant** libraries and core versions means reloading different versions to memory. |
| **Bill Of Material** | **Reduced** Using the same libraries versions. | **Engorged** Multiple versions of same library means more versions to audit. |
| **Portability & Distribution** | **Script-driven.** Recreated deterministically via shell scripts, `dnf download`, and local `bwrap` command flags. | **Container Images (`Dockerfile`, OCI tarballs).** Designed for easy publishing, pushing to registries, and multi-node orchestration (Kubernetes/Podman). |

### Under the Hood: Reaching Container-Level Guarantees from First Principles

- Does a manual `bwrap` command truly match the security and isolation level of a container runtime?
- Architecturally, **yes**—at the kernel boundary, both approaches rely on similar primitives.

When Docker or Podman start a container, they issue kernel system calls (`clone()` or `unshare()`) to configure identical namespaces:
* **`CLONE_NEWNS`** (Mount namespace: isolating `/sysroot` and filesystem bindings)
* **`CLONE_NEWPID`** (Process namespace: PID 1 isolation inside the sandbox)
* **`CLONE_NEWNET`** (Network namespace: loopback or isolated routing)
* **`CLONE_NEWUSER`** (User namespace: mapping host UIDs safely)

Your `bwrap` invocation invokes similar kernel flags directly. From the kernel's perspective, a process isolated inside a Bubblewrap namespace has the similar security boundaries, filesystem visibility restrictions, and PID isolation as a container.

Instead of simulating a container, this approach bypasses the container engine daemon entirely—giving you direct access to the underlying kernel subsystems for a lightning-fast, zero-daemon development playground.

In addition, you continue to enjoy Fedora's native dnf package menagement tools, to some constraint.

> [!CAUTION]
> User is extracting rpms manually into the sysroot, and is responsible to download dependencies manually.

> [!TIP]
> This flow allows you to test partial rpms dnf closure without polluting your main system folder, using an isolated sysroot.
