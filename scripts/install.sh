#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ "$(uname -s)" != Darwin || "$EUID" == 0 ]]; then
    echo "Run this script as the logged-in macOS administrator, without sudo." >&2
    exit 1
fi

source "$project_dir/scripts/admin.sh"

uid="$(id -u)"
gid="$(id -g)"
user_target="gui/$uid"
agent_label="com.local.macoskeepawake.menu"
app_path="$HOME/Applications/Mac Keep Awake.app"
agent_path="$HOME/Library/LaunchAgents/$agent_label.plist"

if ! /bin/launchctl print "$user_target" >/dev/null 2>&1; then
    echo "Log in to your macOS desktop before installing." >&2
    exit 1
fi
if [[ -e "$app_path" ]] && [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app_path/Contents/Info.plist" 2>/dev/null || true)" != "$agent_label" ]]; then
    echo "A different application already exists at $app_path." >&2
    exit 1
fi

"$project_dir/scripts/build.sh"

# The authorization process can be denied access to protected locations such as
# Documents. Stage only the two installation artifacts in a private directory.
stage="$(/usr/bin/mktemp -d /tmp/macos-keep-awake.XXXXXXXX)"
agent_temp=""
cleanup() {
    /bin/rm -f "$stage/KeepAwakeHelper" "$stage/helper.plist"
    /bin/rmdir "$stage"
    if [[ -n "$agent_temp" ]]; then /bin/rm -f "$agent_temp"; fi
}
trap cleanup EXIT
/bin/cp "$project_dir/build/KeepAwakeHelper" "$stage/KeepAwakeHelper"
/bin/cp "$project_dir/Resources/helper.plist" "$stage/helper.plist"

# The privileged helper only manages a power-management flag. The user-owned
# settings file is data; its contents are never executed as shell commands.
admin_script="$(/bin/cat <<'ROOT'
set -euo pipefail
owner_uid="$1"
owner_gid="$2"
helper_source="$3"
plist_source="$4"
service_dir="/Library/Application Support/Mac Keep Awake"
daemon_label="com.local.macoskeepawake.helper"
daemon_path="/Library/LaunchDaemons/$daemon_label.plist"
settings_path="$service_dir/settings.json"
helper_path="$service_dir/KeepAwakeHelper"

if [[ -e "$settings_path" ]] && [[ "$(/usr/bin/stat -f %u "$settings_path")" != "$owner_uid" ]]; then
    echo "Mac Keep Awake is already installed for another user." >&2
    exit 1
fi

umask 022
/usr/bin/install -d -o root -g wheel -m 0755 "$service_dir"
if [[ ! -e "$settings_path" ]]; then
    /usr/bin/printf '{"enabled":false,"session":"%s","timerMinutes":0,"thermalLimit":2}' "$(/usr/bin/uuidgen)" > "$settings_path"
fi
/usr/sbin/chown "$owner_uid:$owner_gid" "$settings_path"
/bin/chmod 0600 "$settings_path"

/usr/bin/install -o root -g wheel -m 0755 "$helper_source" "$helper_path.new"
/usr/bin/install -o root -g wheel -m 0644 "$plist_source" "$daemon_path.new"
/usr/bin/plutil -lint "$daemon_path.new"

if /bin/launchctl print "system/$daemon_label" >/dev/null 2>&1; then
    /bin/launchctl bootout "system/$daemon_label"
fi
/bin/mv -f "$helper_path.new" "$helper_path"
/bin/mv -f "$daemon_path.new" "$daemon_path"
/bin/launchctl enable "system/$daemon_label"
/bin/launchctl bootstrap system "$daemon_path"
/bin/launchctl kickstart "system/$daemon_label"
ROOT
)"
run_admin "$admin_script" "$uid" "$gid" "$stage/KeepAwakeHelper" "$stage/helper.plist"

# Replace only this project's app, and retain the settings during an upgrade.
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
if /bin/launchctl print "$user_target/$agent_label" >/dev/null 2>&1; then
    /bin/launchctl bootout "$user_target/$agent_label"
fi
while IFS= read -r pid; do
    [[ -n "$pid" ]] && /bin/kill -TERM "$pid" 2>/dev/null || true
done < <(/bin/ps -U "$uid" -o pid=,comm= | /usr/bin/awk -v app="$app_path/Contents/MacOS/MacKeepAwake" '{pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0==app) print pid}')

if [[ -d "$app_path" ]]; then
    /bin/rm -rf "$app_path"
fi
/usr/bin/ditto "$project_dir/build/Mac Keep Awake.app" "$app_path"

# plutil encodes the app path safely even if the user's home contains spaces.
agent_temp="$(/usr/bin/mktemp "$HOME/Library/LaunchAgents/.macoskeepawake.XXXXXXXX")"
/usr/bin/plutil -create xml1 "$agent_temp"
/usr/bin/plutil -insert Label -string "$agent_label" "$agent_temp"
/usr/bin/plutil -insert ProgramArguments -json '["/usr/bin/open","-a"]' "$agent_temp"
/usr/bin/plutil -insert ProgramArguments.2 -string "$app_path" "$agent_temp"
/usr/bin/plutil -insert RunAtLoad -bool YES "$agent_temp"
/usr/bin/plutil -lint "$agent_temp"
/bin/chmod 0644 "$agent_temp"
/bin/mv -f "$agent_temp" "$agent_path"
/bin/launchctl enable "$user_target/$agent_label"
/bin/launchctl bootstrap "$user_target" "$agent_path"
/usr/bin/open "$app_path"

echo "Installed. Open the 合盖 menu in the macOS menu bar."
