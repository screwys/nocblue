#!/usr/bin/env bash
set -euo pipefail

# titanoboa sets up livesys for the first session file it lists and knows only
# stock desktops, so GNOME is the live system's only session.
find /usr/share/wayland-sessions -maxdepth 1 -name '*.desktop' ! -name gnome.desktop -delete
test -f /usr/share/wayland-sessions/gnome.desktop

# secureblue blocks squashfs, which holds the live root.
sed -i '/^install squashfs /d' /usr/lib/modprobe.d/secureblue.conf

# titanoboa embeds the image with podman inside a chroot whose /var/tmp is a
# RAM tmpfs, too small to stage the image's layers; stage them on disk.
mkdir -p /etc/containers/containers.conf.d /var/lib/containers/storage/tmp
cat >/etc/containers/containers.conf.d/50-image-copy-tmp.conf <<'CONF'
[engine]
image_copy_tmp_dir = "storage"
CONF
