#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Install Universal Blue's pre-signed NVIDIA open kernel module and the exact
# NVIDIA userspace it was built with, for the Fedora kernel installed by
# install-fedora-openrazer-compat.sh. Mirrors the nvidia-install.sh that ships
# in the same akmods image, without its Universal Blue repo changes.

set -euo pipefail

readonly NVIDIA_RPM_ROOT="${NVIDIA_RPM_ROOT:-/tmp/akmods-nvidia-rpms}"
ARCH="$(rpm -E %_arch)"
readonly ARCH
kver="$(</usr/lib/nocblue/fedora-openrazer-kernel-release)"

# shellcheck source=/dev/null
source "${NVIDIA_RPM_ROOT}/kmods/nvidia-vars"
[[ "${KERNEL_VERSION}" == "${kver}" ]] || {
    printf 'NVIDIA kmod is built for %s, image kernel is %s\n' "${KERNEL_VERSION}" "${kver}" >&2
    exit 1
}

dnf install -y --disablerepo='*' "${NVIDIA_RPM_ROOT}"/ublue-os/ublue-os-nvidia-addons-*.rpm

# The driver packages come from the mounted image. Repositories supply their
# ordinary dependencies, the container toolkit, and negativo17's
# version-independent nvidia-driver-selinux, which nvidia-kmod-common requires.
dnf install -y \
    --setopt=install_weak_deps=False \
    --enablerepo=fedora-nvidia \
    --enablerepo=nvidia-container-toolkit \
    --disablerepo=fedora-multimedia \
    --exclude=kernel,kernel-core,kernel-modules,kernel-modules-core,kernel-modules-extra,'kernel-uki*' \
    "${NVIDIA_RPM_ROOT}"/nvidia/*."${ARCH}".rpm \
    "${NVIDIA_RPM_ROOT}"/nvidia/*.noarch.rpm \
    "${NVIDIA_RPM_ROOT}/kmods/kmod-nvidia-${KERNEL_VERSION}-${NVIDIA_AKMOD_VERSION}.${DIST_ARCH}.rpm" \
    nvidia-container-toolkit \
    egl-wayland \
    libva-nvidia-driver

systemctl enable nvidia-cdi-refresh.service nvidia-cdi-refresh.path nvidia-persistenced.service
semodule --verbose --install /usr/share/selinux/packages/nvidia-container.pp

# Load the driver from the initramfs so the first modeset is NVIDIA's, and
# load integrated GPUs first so browsers keep hardware acceleration on them.
sed -i -e 's@omit_drivers@force_drivers@g' -e 's@ nvidia @ i915 amdgpu nvidia @g' \
    /usr/lib/dracut/dracut.conf.d/99-nvidia.conf

depmod -a "${kver}"
