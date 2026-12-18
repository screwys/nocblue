#!/usr/bin/env bash
set -euo pipefail

# The ISO installs the image it was built from: nocblue or nocblue-nvidia.
image_id="$(. /usr/lib/os-release && printf '%s' "${IMAGE_ID}")"
install_image="ghcr.io/screwys/${image_id}:latest"
dnf_cmd="$(command -v dnf5 || command -v dnf)"

"${dnf_cmd}" install -y --allowerasing \
    anaconda-live \
    firefox \
    libblockdev-btrfs \
    libblockdev-dm \
    libblockdev-lvm \
    btrfs-progs \
    gparted \
    rsync

mkdir -p \
    /etc/anaconda/conf.d \
    /etc/skel/.config/autostart \
    /etc/skel/.config/niri \
    /usr/lib64/firefox/distribution \
    /usr/share/anaconda/post-scripts \
    /usr/share/glib-2.0/schemas \
    /var/lib/livesys/livesys-session-extra.d \
    /var/lib/rpm-state \
    /var/tmp
chmod 1777 /var/tmp

if [[ -f /etc/sysconfig/livesys ]]; then
    sed -i 's/^livesys_session=.*/livesys_session=gnome/' /etc/sysconfig/livesys
fi

set_os_release_key() {
    local file="$1"
    local key="$2"
    local value="$3"

    if grep -q "^${key}=" "${file}"; then
        sed -i "s|^${key}=.*|${key}=${value}|" "${file}"
    else
        printf '%s=%s\n' "${key}" "${value}" >>"${file}"
    fi
}

for os_release in /usr/lib/os-release /usr/etc/os-release /etc/os-release; do
    [[ -f "${os_release}" && ! -L "${os_release}" ]] || continue
    set_os_release_key "${os_release}" NAME '"nocblue"'
    set_os_release_key "${os_release}" PRETTY_NAME '"nocblue"'
    set_os_release_key "${os_release}" CPE_NAME '"cpe:/o:nocblue:nocblue:44"'
    set_os_release_key "${os_release}" DEFAULT_HOSTNAME '"desktop"'
    set_os_release_key "${os_release}" HOME_URL '"https://github.com/screwys/nocblue"'
    set_os_release_key "${os_release}" DOCUMENTATION_URL '"https://github.com/screwys/nocblue"'
    set_os_release_key "${os_release}" SUPPORT_URL '"https://github.com/screwys/nocblue/issues"'
    set_os_release_key "${os_release}" BUG_REPORT_URL '"https://github.com/screwys/nocblue/issues"'
    set_os_release_key "${os_release}" VARIANT '"nocblue"'
    set_os_release_key "${os_release}" VARIANT_ID 'nocblue'
    set_os_release_key "${os_release}" IMAGE_ID "\"${image_id}\""
done

printf 'desktop\n' >/etc/hostname
if [[ -f /etc/machine-info ]]; then
    if grep -q '^PRETTY_HOSTNAME=' /etc/machine-info; then
        sed -i 's|^PRETTY_HOSTNAME=.*|PRETTY_HOSTNAME=desktop|' /etc/machine-info
    else
        printf 'PRETTY_HOSTNAME=desktop\n' >>/etc/machine-info
    fi
else
    printf 'PRETTY_HOSTNAME=desktop\n' >/etc/machine-info
fi

python3 - <<'PY'
import configparser
from pathlib import Path

path = Path("/.buildstamp")
config = configparser.ConfigParser()
config.optionxform = str
config.read(path)
if not config.has_section("Main"):
    config.add_section("Main")
config.set("Main", "Product", "nocblue")
config.set("Main", "Version", "44")
if not config.has_option("Main", "IsFinal"):
    config.set("Main", "IsFinal", "False")
with path.open("w", encoding="utf-8") as handle:
    config.write(handle)
PY

cat >/usr/share/anaconda/interactive-defaults.ks <<EOF
ostreecontainer --url=${install_image} --transport=containers-storage --no-signature-verification

%post --log=/tmp/nocblue-bootc-origin.log
bootc switch --mutate-in-place --transport registry ${install_image} || :
%end

# Queue the key that signs the image's kernel modules; the first boot asks for 'universalblue'.
%post --nochroot --log=/tmp/nocblue-secure-boot-key.log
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

cat >/usr/bin/nocblue-liveinst-once <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
stamp="${runtime_dir}/nocblue-liveinst-started"
mkdir -p "${runtime_dir}"

if [[ -e "${stamp}" ]]; then
    exit 0
fi

touch "${stamp}"
sleep 2
exec liveinst
EOF
chmod 0755 /usr/bin/nocblue-liveinst-once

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

cat >/var/lib/livesys/livesys-session-extra.d/10-nocblue-live-user <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if id liveuser >/dev/null 2>&1; then
    usermod -c "Live User" liveuser || :
    usermod -aG wheel liveuser || :
    passwd -d liveuser || :
fi
EOF
chmod 0755 /var/lib/livesys/livesys-session-extra.d/10-nocblue-live-user

install -D -m 0644 /etc/xdg/niri/config.kdl /etc/skel/.config/niri/config.kdl

cat >>/etc/skel/.config/niri/config.kdl <<'EOF'

window-rule {
    match app-id=r"^(org\.fedoraproject\.Anaconda|anaconda|liveinst)$"
    match title=r"(?i).*installation.*"
    open-maximized true
}
EOF

cat >>/etc/xdg/niri/config.kdl <<'EOF'

window-rule {
    match app-id=r"^(org\.fedoraproject\.Anaconda|anaconda|liveinst)$"
    match title=r"(?i).*installation.*"
    open-maximized true
}
EOF

cat >/etc/skel/.config/autostart/nocblue-liveinst.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Install nocblue
Exec=/usr/bin/nocblue-liveinst-once
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF

cat >/usr/share/glib-2.0/schemas/zz2-nocblue-live.gschema.override <<'EOF'
[org.gnome.shell]
favorite-apps = ['anaconda.desktop', 'firefox.desktop', 'org.gnome.Nautilus.desktop']
EOF
glib-compile-schemas /usr/share/glib-2.0/schemas || :

sed -i 's@^\[Desktop Entry\]$@[Desktop Entry]\nHidden=true@' \
    /usr/share/anaconda/gnome/org.fedoraproject.welcome-screen.desktop 2>/dev/null || :

system_units=(
    bootc-fetch-apply-updates.timer
    flatpak-system-update.timer
    input-remapper.service
    nocblue-flatpak-overrides.service
    nocblue-hardened-malloc-flatpaks.service
    nocblue-session-defaults.service
)

for unit in "${system_units[@]}"; do
    systemctl disable "${unit}" >/dev/null 2>&1 || :
done

user_units=(
    nocblue-adwsteamgtk.timer
    nocblue-flatpak-icon-fixes.service
    nocblue-icon-theme-sync.timer
    nocblue-user-defaults.service
)

for unit in "${user_units[@]}"; do
    systemctl --global disable "${unit}" >/dev/null 2>&1 || :
done

rm -f /etc/xdg/autostart/nocblue-user-defaults.desktop
