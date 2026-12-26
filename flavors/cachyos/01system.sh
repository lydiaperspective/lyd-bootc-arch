#!/bin/bash
set -ouex pipefail

# CachyOS on an Intel Kaby Lake Core i5-7600 / i7-7700-class CPU and an NVIDIA GTX 1060.
#
# The image targets x86-64-v3 (including AVX2) rather than v4. Do not enable the v4 or
# Zen-specific repositories: the target CPU must remain compatible with x86-64-v3.
# GPU: the GTX 1060 (Pascal) is supported by NVIDIA's 580xx legacy driver series.

bash /ctx/apps/cachyos-repo.sh

# Use the generic LTS kernel and build the 580xx legacy module with DKMS.
# CachyOS currently updates the 580xx user-space driver independently of its prebuilt
# LTS kernel module; the prebuilt module can therefore require an older exact utils
# version than the repository currently publishes. DKMS avoids that split-package
# version lock while keeping the LTS kernel.
pacman -S --noconfirm \
    dkms \
    linux-cachyos-lts \
    linux-cachyos-lts-headers \
    nvidia-580xx-dkms \
    nvidia-580xx-utils \
    fuse2 \
    lib32-nvidia-580xx-utils \
    nvidia-580xx-settings \
    nvidia-container-toolkit \
    opencl-nvidia-580xx \
    libva-nvidia-driver \
    egl-wayland
pacman -Rn --noconfirm linux

# The initramfs step expects exactly one kernel in /usr/lib/modules
for dir in /usr/lib/modules/*/; do
    [[ -e "$dir/vmlinuz" ]] || rm -rf "$dir"
done
# Stop the build here if DKMS did not produce a module for the installed kernel.
modinfo -k "$(ls /usr/lib/modules)" nvidia >/dev/null

# Suspend and resume with the NVIDIA driver
systemctl enable nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service

# CUDA needs unified memory even when an AppImage bundles its own runtime.
modinfo -k "$(ls /usr/lib/modules)" nvidia_uvm >/dev/null
install -d /usr/lib/modules-load.d
echo nvidia_uvm > /usr/lib/modules-load.d/cachyos-cuda.conf
test -r /usr/lib/libcuda.so.1
test -r /usr/lib/libfuse.so.2

# CUDA 12.9 is the last toolkit series targeting Pascal. Install only the
# shared runtime from NVIDIA's redistrib_12.9.1.json, never the driver stub.
archive=cuda_cudart-linux-x86_64-12.9.79-archive
tmp=$(mktemp -d)
curl -fLsS --retry 3 "https://developer.download.nvidia.com/compute/cuda/redist/cuda_cudart/linux-x86_64/$archive.tar.xz" -o "$tmp/runtime.tar.xz"
echo "1f6ad42d4f530b24bfa35894ccf6b7209d2354f59101fd62ec4a6192a184ce99  $tmp/runtime.tar.xz" | sha256sum -c -
tar -xJf "$tmp/runtime.tar.xz" -C "$tmp" "$archive/lib/libcudart.so.12.9.79" "$archive/LICENSE"
install -Dm644 "$tmp/$archive/lib/libcudart.so.12.9.79" /usr/lib/libcudart.so.12.9.79
ln -s libcudart.so.12.9.79 /usr/lib/libcudart.so.12
install -Dm644 "$tmp/$archive/LICENSE" /usr/share/licenses/cuda-cudart/LICENSE
rm -rf "$tmp"

# Autochart's Linux ONNX Runtime provider needs CUDA 12 and cuDNN 9.
# NVIDIA's wheels contain redistributable shared objects without static archives.
# Keep the Pascal-compatible versions and hashes together in cuda-libs.lock.
while read -r digest url; do
    tmp=$(mktemp -d)
    curl -fsSL --retry 3 "$url" -o "$tmp/lib.whl"
    echo "$digest  $tmp/lib.whl" | sha256sum -c -
    unzip -qj "$tmp/lib.whl" 'nvidia/*/lib/*.so.*' '*.dist-info/*License.txt' -d "$tmp"
    name=${url##*/}
    install -Dm644 "$tmp/License.txt" "/usr/share/licenses/${name%%-*}/License.txt"
    install -m644 "$tmp"/*.so.* /usr/lib/
    rm -rf "$tmp"
done < /ctx/flavor/cuda-libs.lock

for lib in libcublas.so.12 libcublasLt.so.12 libcufft.so.11 libcurand.so.10 \
    libnvrtc.so.12 libnvJitLink.so.12 libcudnn.so.9 libcudnn_ops.so.9; do
    test -r "/usr/lib/$lib"
done
