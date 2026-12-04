#!/usr/bin/env bash
set -euo pipefail

workdir="$(mktemp -d /tmp/claude-desktop.XXXXXX)"
trap 'rm -rf "$workdir"' EXIT

# Build dewzor's Fedora RPM from Anthropic's signed Linux package.
# Keep the packaging script fixed while following official app updates.
# Pinned to dewzor/claude-desktop-fedora#14, which reads Release + Release.gpg
# now that Anthropic's repo no longer serves InRelease; return to dewzor once merged.
revision=2b1391ee4234f51e4e5932cfa74de566206cab6b
curl -fsSL --retry 3 -o "${workdir}/build-official.sh" \
    "https://raw.githubusercontent.com/vivekiist/claude-desktop-fedora/${revision}/build-official.sh"
printf '%s  %s\n' \
    0289ff4e44089d02a7492c385cf2f8fc514591f74d0b69588b576786c257036c \
    "${workdir}/build-official.sh" | sha256sum -c -

# Use Chromium's namespace sandbox without installing a setuid-root helper.
grep -Fxq '%attr(4755,root,root) %{_prefix}/lib/claude-desktop/chrome-sandbox' \
    "${workdir}/build-official.sh"
sed -i 's|^%attr(4755,root,root) %{_prefix}/lib/claude-desktop/chrome-sandbox$|%attr(0755,root,root) %{_prefix}/lib/claude-desktop/chrome-sandbox|' \
    "${workdir}/build-official.sh"

dnf -y install --setopt=install_weak_deps=False \
    rpm-build binutils file gnupg2 xz \
    alsa-lib ca-certificates openssh-clients pipewire-libs gjs

bash "${workdir}/build-official.sh" --outdir "${workdir}/rpm"
dnf -y install --setopt=install_weak_deps=False "${workdir}"/rpm/claude-desktop-*.rpm

mv /usr/lib/claude-desktop/claude-desktop /usr/lib/claude-desktop/claude-desktop.bin
install -m 0755 /usr/share/nocblue/launchers/claude-desktop \
    /usr/lib/claude-desktop/claude-desktop

rpm -q claude-desktop
test -x /usr/bin/claude-desktop
test ! -u /usr/lib/claude-desktop/chrome-sandbox
test ! -g /usr/lib/claude-desktop/chrome-sandbox
ldd /usr/lib/claude-desktop/claude-desktop.bin >"${workdir}/libraries"
if grep -F 'not found' "${workdir}/libraries"; then
    printf 'Claude Desktop has missing shared libraries\n' >&2
    exit 1
fi
