#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Build-time checks that the NVIDIA driver loads under Secure Boot: every
# module matches the image kernel, is signed by the akmods key the installer
# enrolls, matches the userspace driver, and is in the initramfs.

set -euo pipefail

readonly ENROLLED_CERT=/usr/share/pki/akmods/certs/akmods-ublue.der

fatal() {
    printf 'nvidia validation failed: %s\n' "$*" >&2
    exit 1
}

kver="$(</usr/lib/nocblue/fedora-openrazer-kernel-release)"

kmod_version="$(rpm -q --qf '%{VERSION}' kmod-nvidia)"
driver_version="$(rpm -q --qf '%{VERSION}' nvidia-driver)"
[[ "${kmod_version}" == "${driver_version}" ]] || \
    fatal "kmod-nvidia ${kmod_version} does not match nvidia-driver ${driver_version}"
rpm -q nvidia-container-toolkit libva-nvidia-driver >/dev/null
! rpm -q akmod-nvidia >/dev/null 2>&1 || fatal 'akmod-nvidia would rebuild modules unsigned'

[[ -s "${ENROLLED_CERT}" ]] || fatal "missing ${ENROLLED_CERT}"
cert_serial="$(openssl x509 -inform der -in "${ENROLLED_CERT}" -noout -serial)"
cert_serial="${cert_serial#serial=}"

for module_name in nvidia nvidia_modeset nvidia_drm nvidia_uvm nvidia_peermem; do
    module_path="$(realpath "$(modinfo -k "${kver}" -n "${module_name}")")"
    [[ "${module_path}" == "/usr/lib/modules/${kver}/extra/nvidia/"* ]] || \
        fatal "${module_name} resolves to ${module_path}"

    vermagic="$(modinfo -k "${kver}" -F vermagic "${module_name}")"
    [[ "${vermagic}" == "${kver} "* ]] || \
        fatal "${module_name} vermagic '${vermagic}' does not match ${kver}"

    sig_key="$(modinfo -k "${kver}" -F sig_key "${module_name}")"
    [[ "${sig_key//:/}" == "${cert_serial}" ]] || \
        fatal "${module_name} is signed by '${sig_key}', not ${ENROLLED_CERT} (${cert_serial})"
    printf '%-16s signer=%s\n' "${module_name}" "$(modinfo -k "${kver}" -F signer "${module_name}")"
done

initramfs="/usr/lib/modules/${kver}/initramfs.img"
listing="$(lsinitrd "${initramfs}")"
for module_name in nvidia nvidia-modeset nvidia-drm; do
    grep -Eq "/extra/nvidia/${module_name}\.ko" <<<"${listing}" || \
        fatal "${module_name} is absent from ${initramfs}"
done
lsinitrd -f /usr/lib/modprobe.d/nvidia.conf "${initramfs}" | grep -qx 'blacklist nouveau' || \
    fatal "initramfs does not blacklist nouveau"

printf 'Validated NVIDIA %s modules for %s, signed by %s\n' "${kmod_version}" "${kver}" "${ENROLLED_CERT}"
