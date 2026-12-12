#!/usr/bin/env bash
set -euo pipefail

python3 - <<'PY'
from pathlib import Path

changes = {
    # Keep secureblue's enrollment flow, using the key that signs our OpenRazer modules.
    "/usr/libexec/secureblue/enroll_secure_boot_keys.py": {
        'AKMODS_DER_PATH = "/usr/share/pki/akmods/certs/akmods-secureblue.der"':
            'AKMODS_DER_PATH = "/usr/share/pki/akmods/certs/akmods-ublue.der"',
        '"The secureblue MOK is already enrolled."':
            '"The Universal Blue MOK is already enrolled."',
        'password="secureblue"': 'password="universalblue"',
        '"The secureblue MOK has been queued for enrollment.':
            '"The Universal Blue MOK has been queued for enrollment.',
        "password 'secureblue'": "password 'universalblue'",
    },
    # secureblue's provenance check only accepts ghcr.io/secureblue images, so its
    # update paths go through njust update, which keeps the signed-image policy.
    "/usr/share/bluebuild/justfiles/common/wrappers.just": {
        "alias enroll-secureblue-secure-boot-key := enroll-secure-boot-keys":
            "alias enroll-secure-boot-key := enroll-secure-boot-keys",
        "    exec /usr/bin/python3 -Es /usr/libexec/secureblue/update_system.py\n":
            "    exec /usr/bin/njust update\n",
    },
    "/usr/share/bluebuild/justfiles/desktop/desktop.just": {
        "\n# Enable, disable, or check status of always-upgrade-on-boot\n"
        "[positional-arguments]\n"
        "@set-always-upgrade-on-boot *args:\n"
        '    exec /usr/bin/python3 -Es /usr/libexec/secureblue/set_always_upgrade_on_boot.py "$@"\n':
            "",
    },
    "/usr/libexec/secureblue/secureblueoutofdatenotify": {
        "Run <i>ujust update-system</i>": "Run <i>njust update</i>",
    },
    "/usr/libexec/secureblue/securebluesecurebootnotify": {
        "Secure Boot key is not enrolled!": "Universal Blue Secure Boot key is not enrolled!",
        "https://secureblue.dev/faq#new-key":
            "https://docs.bazzite.gg/General/Installation_Guide/secure_boot/",
    },
}
for filename, replacements in changes.items():
    path = Path(filename)
    source = path.read_text()
    for old, new in replacements.items():
        if source.count(old) != 1:
            raise SystemExit(f"Expected one {old!r} in {filename}")
        source = source.replace(old, new)
    path.write_text(source)
PY
