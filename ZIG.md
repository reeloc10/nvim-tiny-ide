# Zig playground

## Installing Zig into a sysroot folder (keeping production system clean)

- No need for root permissions.

### Review dependencies without installing
```bash
dnf --setopt install_weak_deps=0 install --downloadonly zig
#Expected:
#Updating and loading repositories:
#...
#Package                                                          Arch           Version                                                          Repository                                Size
#Installing:
# zig                                                             x86_64         0:0.16.0-2.fc45                                                  fedora                                24.8 MiB
#Installing dependencies:
# clang21-libs                                                    x86_64         0:21.1.8-10.fc45                                                 fedora                               114.8 MiB
# clang21-resource-filesystem                                     x86_64         0:21.1.8-10.fc45                                                 fedora                                14.8 KiB
# lld21-libs                                                      x86_64         0:21.1.8-10.fc45                                                 fedora                                 6.5 MiB
# llvm21-filesystem                                               x86_64         0:21.1.8-10.fc45                                                 fedora                                 0.0   B
# llvm21-libs                                                     x86_64         0:21.1.8-10.fc45                                                 fedora                               138.6 MiB
# zig-libs                                                        noarch         0:0.16.0-2.fc45                                                  fedora                               172.6 MiB

#Transaction Summary:
# Installing:         7 packages

#Total size of inbound packages is 97 MiB. Need to download 97 MiB.
#After this operation, 457 MiB extra will be used (install 457 MiB, remove 0 B).
```

### Download to a local folder (on disk) and extract to sysroot
> [!CAUTION]
> For full background, consider reviewing [ISOLATED_IDE.md](https://github.com/reeloc10/nvim-tiny-ide/blob/main/ISOLATED_IDE.md), verify your dnf configuration are adjusted for downloaded files queries.

1. Reviewing repositories urls:
   ```bash
   dnf --dump-repo-config="fedora updates" | grep metalink
   #metalink = https://mirrors.fedoraproject.org/metalink?repo=updates-released-f45&arch=x86_64
   #metalink = https://mirrors.fedoraproject.org/metalink?repo=fedora-45&arch=x86_64
   ```
1. Downloading dependencies
   ```bash
   dnf --setopt fedora.metalink='https://mirrors.fedoraproject.org/metalink?repo=fedora-$releasever&arch=$basearch&protocol=https' --setopt updates.metalink='https://mirrors.fedoraproject.org/metalink?repo=updates-released-f$releasever&arch=$basearch&protocol=https' download --arch x86_64 zig clang21-libs clang21-resource-filesystem lld21-libs llvm21-filesystem llvm21-libs zig-libs
   #No package "zig-libs" available; You might want to use --skip-unavailable option.
   dnf --setopt fedora.metalink='https://mirrors.fedoraproject.org/metalink?repo=fedora-$releasever&arch=$basearch&protocol=https' --setopt updates.metalink='https://mirrors.fedoraproject.org/metalink?repo=updates-released-f$releasever&arch=$basearch&protocol=https' download zig-libs
   #Downloading Packages:
   # zig-libs-0:0.16.0-2.fc45.noarch
   dnf --setopt fedora.metalink='https://mirrors.fedoraproject.org/metalink?repo=fedora-$releasever&arch=$basearch&protocol=https' --setopt updates.metalink='https://mirrors.fedoraproject.org/metalink?repo=updates-released-f$releasever&arch=$basearch&protocol=https' download --arch x86_64 zig clang21-libs clang21-resource-filesystem lld21-libs llvm21-filesystem llvm21-libs
   #Downloading Packages:
   # clang21-resource-filesystem-0:21.1.8-10.fc45.x86_64
   # llvm21-filesystem-0:21.1.8-10.fc45.x86_64
   # lld21-libs-0:21.1.8-10.fc45.x86_64
   # zig-0:0.16.0-2.fc45.x86_64
   # clang21-libs-0:21.1.8-10.fc45.x86_64
   # llvm21-libs-0:21.1.8-10.fc45.x86_64
   ```

1. Checking signatures:
   ```bash
   rpm --checksig *.rpm
   #clang21-libs-21.1.8-10.fc45.x86_64.rpm: digests signatures OK
   #clang21-resource-filesystem-21.1.8-10.fc45.x86_64.rpm: digests signatures OK
   #lld21-libs-21.1.8-10.fc45.x86_64.rpm: digests signatures OK
   #llvm21-filesystem-21.1.8-10.fc45.x86_64.rpm: digests signatures OK
   #llvm21-libs-21.1.8-10.fc45.x86_64.rpm: digests signatures OK
   #zig-0.16.0-2.fc45.x86_64.rpm: digests signatures OK
   #zig-libs-0.16.0-2.fc45.noarch.rpm: digests signatures OK
   ```

1. Extracting to sysroot:
   ```bash
   for F in *.rpm ; do echo $F ; rpm2cpio $F | cpio -idmv -D /var/tmp/isolation/sysroot ; done
   ```

### bwrap zig compiler
1. Compiling
   ```bash
   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --tmpfs /cache \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     --setenv HOME /cache \
     --setenv XDG_CACHE_HOME /cache \
     /sysroot/usr/bin/zig cc \
       -target x86_64-linux-gnu \
       --sysroot=/sysroot \
       /origin/sysroot_main.c \
       -o /zig_output/test_bin
   ```
> [!CAUTION]
> Omiting `-target x86_64-linux-gnu` may prevent output run.

2. Running
   ```bash
   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --tmpfs /cache \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --ro-bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     --setenv HOME /cache \
     --setenv XDG_CACHE_HOME /cache \
     /sysroot/usr/bin/readelf -l /zig_output/test_bin | grep interpreter
   #      [Requesting program interpreter: /lib64/ld-linux-x86-64.so.2]

   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --ro-bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     /zig_output/test_bin
   # Hello from isolated sysroot!
   ```

3. Compiling and running zig file:
   ```bash
   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --tmpfs /cache \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     --setenv HOME /cache \
     --setenv XDG_CACHE_HOME /cache \
     /sysroot/usr/bin/zig build-exe \
       -target x86_64-linux-gnu \
       --sysroot /sysroot \
       /origin/sysroot_main.zig \
       --cache-dir /cache \
       --global-cache-dir /cache \
       -femit-bin=/zig_output/test_bin_zig

   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --ro-bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     /zig_output/test_bin_zig
   # Hello from isolated sysroot (Zig)!
   ```

4. Pedantic C example
> [!NOTE]
> If sanitizers throw a missing runtime library error (e.g., `libclang_rt.asan`), ensure `compiler-rt` (matching LLVM 21) is also extracted into your sysroot.
   ```bash
   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --tmpfs /cache \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     --setenv HOME /cache \
     --setenv XDG_CACHE_HOME /cache \
     /sysroot/usr/bin/zig cc \
       -target x86_64-linux-gnu \
       --sysroot=/sysroot \
       -Wall -Wextra -Werror -Wpedantic -Wshadow -Wcast-align \
       -Wstrict-prototypes -Wold-style-definition -Wconversion \
       -Wsign-conversion -Wformat=2 -Wundef -Wunreachable-code \
       -fstack-clash-protection -fstack-protector-strong \
       -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=3 -O1 -fno-omit-frame-pointer \
       -fsanitize=address,undefined,leak \
       -fno-sanitize-recover=all \
       /origin/sysroot_main.c \
       -o /zig_output/test_bin_paranoid

   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --ro-bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     /zig_output/test_bin_paranoid
   #Hello from isolated sysroot!
   ```

5. Pedantic zig example
   Some details:
   - Overflow & Underflow Traps: Arithmetic operations (+, -, *) automatically panic and dump a stack trace on overflow rather than wrapping silently.
   - Bounds & Slice Checks: Any out-of-bounds array access or invalid slice indexing immediately triggers a hard panic.
   - Unreachable & Safety Traps: unreachable statements insert explicit trap instructions (ud2 on x86) so undefined behavior halts execution instantly.
   - Frame Pointer Retention (-fno-omit-frame-pointer): Ensures pristine stack unwinding for post-mortem analysis or perf/gdb tracking inside the sandbox.
   - Deep Reference Tracing (-freference-trace=10): Forces the compiler to output comprehensive instantiation and reference chains if any type error or safety violation surfaces.
   ```bash
   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --tmpfs /cache \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     --setenv HOME /cache \
     --setenv XDG_CACHE_HOME /cache \
     /sysroot/usr/bin/zig build-exe \
       -target x86_64-linux-gnu \
       --sysroot /sysroot \
       -O Debug \
       -fno-omit-frame-pointer \
       -freference-trace=10 \
       /origin/sysroot_main.zig \
       --cache-dir /cache \
       --global-cache-dir /cache \
       -femit-bin=/zig_output/test_bin_zig_ultra_paranoid

   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --ro-bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     /zig_output/test_bin_zig_ultra_paranoid
   #Hello from isolated sysroot (Zig)!
   ```
6. C++ support
   Inheritted standards from LLVM:
   - C++98 / C++03
   - C++11 / C++14
   - C++17 / C++20
   - C++23 (with robust feature support matching the bundled LLVM version)
   - Example:
   ```bash
   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --tmpfs /cache \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     --setenv HOME /cache \
     --setenv XDG_CACHE_HOME /cache \
     /sysroot/usr/bin/zig c++ \
       -target x86_64-linux-gnu \
       --sysroot=/sysroot \
       -std=c++20 \
       -Wall -Wextra -Wpedantic \
       /origin/sysroot_main.cpp \
       -o /zig_output/test_cpp

   bwrap \
     --unshare-all \
     --dev /dev \
     --proc /proc \
     --tmpfs /tmp \
     --ro-bind /var/tmp/isolation/sysroot /sysroot \
     --ro-bind /var/tmp/isolation/packages/zig_output /zig_output \
     --ro-bind /dev/shm/clones/nvim-tiny-ide /origin \
     --ro-bind /usr/lib64 /usr/lib64 \
     --ro-bind /lib64 /lib64 \
     --clearenv \
     --setenv PATH /sysroot/usr/bin \
     --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
     /zig_output/test_cpp
   # Hello from isolated sysroot (C++)!
   ```
### C++ Compilation and Toolchain Quirks

* **Driver Diagnostics Suppression:** When compiling C++ files via `zig c++`, standard library headers (`libc++`) bundled inside the Zig toolchain may trigger upstream nullability warnings (`-Wnullability-completeness`).
* **Upstream Driver Behavior:** Driver-level (`-w`) and frontend-level (`-Xclang -w`) suppression flags are bypassed by the internal Zig compiler wrapper during specific template instantiations of string literal operators (e.g., `operator""s` for `char16_t` and `char32_t`).
* **Workaround:** Since these warnings are strictly cosmetic and originate from bundled system headers rather than user code, compilation and binary execution remain fully functional. Build scripts or automation pipelines may filter them out via `grep -v` if needed.
