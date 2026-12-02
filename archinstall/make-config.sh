#!/usr/bin/env bash
# Writes archinstall/user_configuration.json from packages/required.txt and
# packages/optional.txt, so the archinstall config and install.sh install the same packages.
# Also adds this machine's NetworkManager settings from archinstall/nm-conf.d/*.conf.
# Run it after editing any of those files. Requires jq and base64.
#
# The config leaves out the disk, locale, timezone, hostname and user settings: archinstall
# asks for those, so nothing is chosen for you. Wi-Fi networks and passwords are not in the
# config, and never should be: connect to Wi-Fi after the first boot with nmcli or the shell.
# Pass the file with:
#   archinstall --config archinstall/user_configuration.json
set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
OUT="$REPO/archinstall/user_configuration.json"
NM_SRC="$REPO/archinstall/nm-conf.d"
NM_DST=/etc/NetworkManager/conf.d

package_list() {
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "$1" | awk '{print $1}'
}

packages=$({
  package_list "$REPO/packages/required.txt"
  package_list "$REPO/packages/optional.txt"
} | jq -R . | jq -s .)

# One custom command per drop-in. archinstall runs each as a bash script inside the new system.
# The file goes in as base64, so its quotes and newlines cannot break the command.
commands=$(jq -n '[]')
for src in "$NM_SRC"/*.conf; do
  name=$(basename "$src")
  cmd="mkdir -p $NM_DST
printf '%s' '$(base64 -w0 "$src")' | base64 -d > $NM_DST/$name
chmod 644 $NM_DST/$name"
  commands=$(jq --arg c "$cmd" '. + [$c]' <<<"$commands")
done

jq -n --argjson packages "$packages" --argjson commands "$commands" '{
  "audio_config": { "audio": "pipewire" },
  "network_config": { "type": "nm" },
  "services": ["NetworkManager", "bluetooth", "upower", "power-profiles-daemon"],
  "packages": $packages,
  "custom_commands": $commands
}' >"$OUT"

echo "wrote $OUT ($(jq '.packages | length' "$OUT") packages, $(jq '.custom_commands | length' "$OUT") custom commands)"
