#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ "$(uname -s)" != Darwin || "$EUID" == 0 ]]; then
    echo "Run this script as the logged-in macOS administrator, without sudo." >&2
    exit 1
fi

source "$project_dir/scripts/admin.sh"

uid="$(id -u)"
user_target="gui/$uid"
agent_label="com.local.macoskeepawake.menu"
app_path="$HOME/Applications/Mac Keep Awake.app"
agent_path="$HOME/Library/LaunchAgents/$agent_label.plist"

# Remove only this installation and restore normal system sleep.
admin_script="$(/bin/cat <<'ROOT'
set -euo pipefail
owner_uid="$1"
service_dir="/Library/Application Support/Mac Keep Awake"
daemon_label="com.local.macoskeepawake.helper"
settings_path="$service_dir/settings.json"
if [[ -e "$settings_path" ]] && [[ "$(/usr/bin/stat -f %u "$settings_path")" != "$owner_uid" ]]; then
    echo "Mac Keep Awake is installed for another user." >&2
    exit 1
fi
if /bin/launchctl print "system/$daemon_label" >/dev/null 2>&1; then
    /bin/launchctl bootout "system/$daemon_label"
fi
if [[ -e "/Library/LaunchDaemons/$daemon_label.plist" || -e "$settings_path" ]]; then
    /usr/bin/pmset -a disablesleep 0
fi
/bin/rm -f "/Library/LaunchDaemons/$daemon_label.plist" "$service_dir/KeepAwakeHelper" "$settings_path" "$service_dir/status.json"
if [[ -d "$service_dir" ]]; then /bin/rmdir "$service_dir" 2>/dev/null || true; fi
ROOT
)"
run_admin "$admin_script" "$uid"

if /bin/launchctl print "$user_target/$agent_label" >/dev/null 2>&1; then
    /bin/launchctl bootout "$user_target/$agent_label"
fi
while IFS= read -r pid; do
    [[ -n "$pid" ]] && /bin/kill -TERM "$pid" 2>/dev/null || true
done < <(/bin/ps -U "$uid" -o pid=,comm= | /usr/bin/awk -v app="$app_path/Contents/MacOS/MacKeepAwake" '{pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0==app) print pid}')

/bin/rm -f "$agent_path"
if [[ -d "$app_path" ]] && [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app_path/Contents/Info.plist" 2>/dev/null || true)" == "$agent_label" ]]; then
    /bin/rm -rf "$app_path"
fi

echo "Mac Keep Awake uninstalled."
