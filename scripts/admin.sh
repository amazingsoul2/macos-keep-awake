#!/bin/bash

# Pass a fixed installer script and its data arguments to the system's
# administrator authorization dialog. The password is handled by macOS.
run_admin() {
    /usr/bin/osascript - "$@" <<'APPLESCRIPT'
on run argv
    set commandText to "/bin/bash -c " & quoted form of (item 1 of argv) & " --"
    repeat with index from 2 to count of argv
        set commandText to commandText & " " & quoted form of (item index of argv)
    end repeat
    return do shell script commandText with administrator privileges
end run
APPLESCRIPT
}
