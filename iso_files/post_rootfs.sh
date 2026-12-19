#!/usr/bin/env bash
set -euo pipefail

# The ISO installs the image it was built from: nocblue or nocblue-nvidia.
. /usr/lib/os-release
image_id="${IMAGE_ID}"
fedora_version="${VERSION_ID}"
install_image="ghcr.io/screwys/${image_id}"

# liveinst re-runs itself through pkexec, which secureblue removes.
dnf reinstall -y polkit
test -u /usr/bin/pkexec

dnf install -y --allowerasing \
    anaconda-live \
    firefox \
    libblockdev-btrfs \
    libblockdev-dm \
    libblockdev-lvm \
    btrfs-progs \
    gparted \
    rsync

# Only the image embed needed it; see pre_initramfs.sh.
rm /etc/containers/containers.conf.d/50-image-copy-tmp.conf
rmdir /var/lib/containers/storage/tmp

mkdir -p \
    /etc/anaconda/conf.d \
    /etc/skel/.config/autostart \
    /usr/share/glib-2.0/schemas

# The image's root /mnt is an ostree symlink into /var, which breaks
# systemd-tmpfiles in the live system.
rm /mnt
mkdir -m 0755 /mnt

set_os_release_key() {
    local key="$1"
    local value="$2"

    if grep -q "^${key}=" /usr/lib/os-release; then
        sed -i "s|^${key}=.*|${key}=${value}|" /usr/lib/os-release
    else
        printf '%s=%s\n' "${key}" "${value}" >>/usr/lib/os-release
    fi
}

set_os_release_key NAME '"nocblue"'
set_os_release_key PRETTY_NAME '"nocblue"'
set_os_release_key CPE_NAME "\"cpe:/o:nocblue:nocblue:${fedora_version}\""
set_os_release_key DEFAULT_HOSTNAME '"desktop"'
set_os_release_key HOME_URL '"https://github.com/screwys/nocblue"'
set_os_release_key DOCUMENTATION_URL '"https://github.com/screwys/nocblue"'
set_os_release_key SUPPORT_URL '"https://github.com/screwys/nocblue/issues"'
set_os_release_key BUG_REPORT_URL '"https://github.com/screwys/nocblue/issues"'
set_os_release_key VARIANT '"nocblue"'
set_os_release_key VARIANT_ID 'nocblue'

printf 'desktop\n' >/etc/hostname
printf 'PRETTY_HOSTNAME=desktop\n' >/etc/machine-info

python3 - "${fedora_version}" <<'PY'
import configparser
import sys
from pathlib import Path

path = Path("/.buildstamp")
config = configparser.ConfigParser()
config.optionxform = str
config.read(path)
if not config.has_section("Main"):
    config.add_section("Main")
config.set("Main", "Product", "nocblue")
config.set("Main", "Version", sys.argv[1])
if not config.has_option("Main", "IsFinal"):
    config.set("Main", "IsFinal", "False")
with path.open("w", encoding="utf-8") as handle:
    config.write(handle)
PY

# Install the embedded copy only if it carries the image's signature: use the
# key the image's own registry policy names for it.
key_path="$(jq -er --arg image "${install_image}" \
    '.transports.docker[$image][0].keyPath' /etc/containers/policy.json)"
test -f "${key_path}"
jq --arg image "${install_image}" --arg key "${key_path}" \
    '.transports["containers-storage"][""] = [{
        "type": "sigstoreSigned",
        "keyPath": $key,
        "signedIdentity": {"type": "exactRepository", "dockerRepository": $image}
    }]' /etc/containers/policy.json >/etc/containers/policy.json.new
mv /etc/containers/policy.json.new /etc/containers/policy.json

cat >/usr/share/anaconda/interactive-defaults.ks <<EOF
ostreecontainer --url=${install_image}:latest --transport=containers-storage

%post --erroronfail --log=/tmp/bootc-origin.log
bootc switch --mutate-in-place --enforce-container-sigpolicy --transport registry ${install_image}:latest
%end

# Anaconda writes its own chrony.conf; keep secureblue's.
%post --erroronfail --log=/tmp/restore-chrony.log
cp /usr/share/secureblue/etc/chrony.conf /etc/chrony.conf
%end

# Queue the key that signs the image's kernel modules; the first boot asks for 'universalblue'.
%post --nochroot --log=/tmp/secure-boot-key.log
if [ -d /sys/firmware/efi ]; then
    mokutil --timeout -1 || :
    printf 'universalblue\nuniversalblue\n' | mokutil --import /usr/share/pki/akmods/certs/akmods-ublue.der || :
fi
%end
EOF

cat >/etc/anaconda/conf.d/90-nocblue.conf <<'EOF'
# Keep Anaconda interactive enough for live USB installs.
[Anaconda]
kickstart_modules =
    org.fedoraproject.Anaconda.Modules.Storage
    org.fedoraproject.Anaconda.Modules.Runtime
    org.fedoraproject.Anaconda.Modules.Network
    org.fedoraproject.Anaconda.Modules.Security
    org.fedoraproject.Anaconda.Modules.Services
    org.fedoraproject.Anaconda.Modules.Users
    org.fedoraproject.Anaconda.Modules.Timezone
forbidden_modules =
    org.fedoraproject.Anaconda.Modules.Subscription

[Network]
default_on_boot = FIRST_WIRED_WITH_LINK

[User Interface]
hidden_spokes =
hidden_webui_pages =
can_change_users = True
EOF

cat >/usr/bin/liveinst-once <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

stamp="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/liveinst-started"
[[ -e "${stamp}" ]] && exit 0
touch "${stamp}"
sleep 2
exec liveinst
EOF
chmod 0755 /usr/bin/liveinst-once

cat >/etc/skel/.config/autostart/liveinst.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Install nocblue
Exec=/usr/bin/liveinst-once
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF

cat >/usr/lib64/firefox/distribution/policies.json <<'EOF'
{
  "policies": {
    "DisableFirefoxStudies": true,
    "DisablePocket": true,
    "DisableTelemetry": true,
    "DontCheckDefaultBrowser": true,
    "FirefoxHome": {
      "Highlights": false,
      "Locked": false,
      "Pocket": false,
      "Snippets": false,
      "SponsoredPocket": false,
      "SponsoredStories": false,
      "SponsoredTopSites": false,
      "Stories": false
    },
    "Homepage": {
      "Locked": false,
      "StartPage": "none",
      "URL": "about:blank"
    },
    "FirefoxSuggest": {
      "ImproveSuggest": false,
      "Locked": false,
      "SponsoredSuggestions": false,
      "WebSuggestions": false
    },
    "ManualAppUpdateOnly": true,
    "NoDefaultBookmarks": true,
    "OfferToSaveLoginsDefault": false,
    "OverrideFirstRunPage": "",
    "OverridePostUpdatePage": "",
    "SearchEngines": {
      "Default": "DuckDuckGo",
      "PreventInstalls": true
    },
    "SearchSuggestEnabled": false,
    "SkipTermsOfUse": true,
    "UserMessaging": {
      "ExtensionRecommendations": false,
      "FeatureRecommendations": false,
      "FirefoxLabs": false,
      "Locked": false,
      "MoreFromMozilla": false,
      "SkipOnboarding": true,
      "UrlbarInterventions": false
    }
  }
}
EOF

cat >/usr/share/glib-2.0/schemas/zz2-live.gschema.override <<'EOF'
[org.gnome.shell]
favorite-apps = ['anaconda.desktop', 'org.mozilla.firefox.desktop', 'org.gnome.Nautilus.desktop']

[org.gnome.settings-daemon.plugins.power]
sleep-inactive-ac-type='nothing'
sleep-inactive-battery-type='nothing'
sleep-inactive-ac-timeout=0
sleep-inactive-battery-timeout=0

[org.gnome.desktop.session]
idle-delay=uint32 0
EOF
glib-compile-schemas /usr/share/glib-2.0/schemas

sed -i 's@^\[Desktop Entry\]$@[Desktop Entry]\nHidden=true@' \
    /usr/share/anaconda/gnome/org.fedoraproject.welcome-screen.desktop

# livesys logs in through GDM; the image starts greetd and niri.
systemctl disable greetd.service nocblue-session-defaults.service
systemctl enable gdm.service

systemctl disable \
    bootc-fetch-apply-updates.timer \
    rpm-ostreed-automatic.timer \
    bootloader-update.service \
    nix.mount \
    nocblue-flatpak-overrides.service \
    nocblue-hardened-malloc-flatpaks.service

systemctl --global disable \
    podman-auto-update.timer \
    secureblue-flatpak-setup.timer \
    secureblue-bazaar-setup.timer \
    nocblue-flatpak-setup.timer \
    nocblue-adwsteamgtk.timer \
    game-shortcuts-sync.path \
    nocblue-icon-theme-sync.timer \
    nocblue-nix-gc.timer \
    nocblue-flatpak-icon-fixes.service
