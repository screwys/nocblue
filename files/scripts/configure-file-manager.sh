#!/usr/bin/env bash
set -euo pipefail

# Luciole is the default file manager. Nautilus's activation file claims the
# same org.freedesktop.FileManager1 name and would race Luciole's.
test -f /usr/share/dbus-1/services/dev.noctalia.luciole.FileManager1.service
rm -f /usr/share/dbus-1/services/org.freedesktop.FileManager1.service
