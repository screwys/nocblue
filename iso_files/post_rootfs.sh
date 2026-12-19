#!/usr/bin/env bash
set -euo pipefail

# The ISO installs the image it was built from: nocblue or nocblue-nvidia.
. /usr/lib/os-release
install_image="ghcr.io/screwys/${IMAGE_ID}"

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

# titanoboa always embeds an image; the install pulls from the registry, so drop
# the placeholder the workflow gives it.
rm -rf /var/lib/containers/storage

mkdir -p \
    /etc/anaconda/conf.d \
    /etc/skel/.config/autostart \
    /usr/share/glib-2.0/schemas

# The image's root /mnt is an ostree symlink into /var, which breaks
# systemd-tmpfiles in the live system.
rm /mnt
mkdir -m 0755 /mnt

# Anaconda finds no profile for the image's os-release ID; use Silverblue's
# btrfs layout.
cat >/etc/anaconda/profile.d/nocblue.conf <<'EOF'
[Profile]
profile_id = nocblue
base_profile = fedora-silverblue

[Profile Detection]
os_id = nocblue
EOF

# Anaconda shows a pre-release badge unless the build stamp marks it final.
python3 - "${VERSION_ID}" <<'PY'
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
config.set("Main", "IsFinal", "True")
with path.open("w", encoding="utf-8") as handle:
    config.write(handle)
PY

cat >/usr/share/anaconda/interactive-defaults.ks <<EOF
ostreecontainer --url=${install_image}:latest

# The install does not apply the signature policy; make updates require it.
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
    brew-update.timer \
    brew-upgrade.timer \
    nix.mount \
    nocblue-flatpak-overrides.service \
    nocblue-hardened-malloc-flatpaks.service

systemctl --global disable \
    podman-auto-update.timer \
    secureblue-flatpak-setup.timer \
    secureblue-bazaar-setup.timer \
    secureblue-check-system-flatpak.timer \
    secureblue-firmware-check.timer \
    secureblue-key-enrollment-verification.timer \
    secureblue-update-verification.timer \
    nocblue-flatpak-setup.timer \
    nocblue-adwsteamgtk.timer \
    game-shortcuts-sync.path \
    nocblue-icon-theme-sync.timer \
    nocblue-nix-gc.timer \
    nocblue-flatpak-icon-fixes.service
