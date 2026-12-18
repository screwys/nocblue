#!/usr/bin/env bash
set -euo pipefail

workdir="$(mktemp -d /tmp/claude-desktop.XXXXXX)"
trap 'rm -rf "$workdir"' EXIT

# Build dewzor's Fedora RPM from Anthropic's signed Linux package.
# Keep the packaging script fixed while following official app updates.
revision=4e724b2685ca19ece1fb480a074fd288cc9c99d3
curl -fsSL --retry 3 -o "${workdir}/build-official.sh" \
    "https://raw.githubusercontent.com/dewzor/claude-desktop-fedora/${revision}/build-official.sh"
printf '%s  %s\n' \
    0289ff4e44089d02a7492c385cf2f8fc514591f74d0b69588b576786c257036c \
    "${workdir}/build-official.sh" | sha256sum -c -

# Anthropic's repo serves an InRelease whose signature does not verify, while
# its Release + Release.gpg pair does. Verify that pair against the same
# pinned key; the script's status and Valid-Until checks still apply.
grep -Fxq '    if [ "$http" = 200 ]; then' "${workdir}/build-official.sh"
grep -Fxq '    elif [ "$http" = 404 ]; then' "${workdir}/build-official.sh"
sed -i -e 's|^    if \[ "\$http" = 200 \]; then$|    if false; then|' \
    -e 's|^    elif \[ "\$http" = 404 \]; then$|    elif [ "$http" = 200 ] \|\| [ "$http" = 404 ]; then|' \
    "${workdir}/build-official.sh"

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
