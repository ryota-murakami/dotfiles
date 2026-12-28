#!/bin/bash
# Runs inside the VM: opens one clean Terminal.app window of COLS x ROWS and writes its id and tty to /tmp/rtv/win.
# Usage: setup.sh COLS ROWS FONT_SIZE TITLE DARK(true|false). Exit 3: a permission dialog is waiting.
COLS=$1 ROWS=$2 SIZE=$3 TITLE=$4 DARK=$5
cd /tmp/rtv || exit 1

# Run AppleScript; a call that hangs means macOS is asking for permission. Leave it running so the dialog stays.
ask() {
  osascript -e "$1" >ask.out 2>&1 & local p=$!
  for _ in $(seq 40); do kill -0 $p 2>/dev/null || { wait $p || { cat ask.out; exit 1; }; return; }; sleep 0.25; done
  exit 3
}

# Ask for all three permissions now. macOS shows the dialogs one after another.
osascript -e 'tell application "Terminal" to count windows' >/dev/null 2>&1 &
screencapture -x probe.png >/dev/null 2>&1 &
ask 'tell application "System Events" to count processes'
ask 'tell application "Terminal" to count windows'

# Retina mode; it lasts only while hidpi runs.
pkill -x hidpi; chmod +x hidpi; nohup ./hidpi >hidpi.log 2>&1 & sleep 2
ask "tell application \"System Events\" to tell appearance preferences to set dark mode to $DARK"
ask "tell application \"Terminal\"
  set p to settings set \"Pro\"
  set font name of p to \"Menlo-Regular\"
  set font size of p to $SIZE
  set background color of p to {0, 0, 0}
  set normal text color of p to {55884, 55884, 55884}
  set number of columns of p to $COLS
  set number of rows of p to $ROWS
  set default settings to p
end tell"

# The title bar and scroll bar settings have no AppleScript name, so write them while Terminal is closed.
osascript -e 'tell application "Terminal" to quit saving no'; sleep 1; pkill -9 -x Terminal
defaults write -g AppleShowScrollBars WhenScrolling
defaults export com.apple.Terminal t.plist
TITLE="$TITLE" /usr/bin/python3 - <<'P'
import os, plistlib
p = plistlib.load(open('t.plist', 'rb')); s = p['Window Settings']['Pro']
for k in ('RepresentedURL', 'RepresentedURLPath', 'ActiveProcess', 'ActiveProcessArguments', 'CommandKey', 'Dimensions',
          'ShellCommand', 'TTYName', 'WindowSettingsName'): s[f'Show{k}InTitle'] = False
s['ShowComponentsWhenTitleIsCustom'] = False; s['WindowTitle'] = os.environ['TITLE']
p['Default Window Settings'] = p['Startup Window Settings'] = 'Pro'
plistlib.dump(p, open('t.plist', 'wb'))
P
defaults import com.apple.Terminal t.plist; sleep 1
ask 'tell application "Terminal"
  activate
  close every window
  do script "clear; stty raw -echo; exec sleep 7200"
  delay 1
  set position of front window to {20, 40}
  set t to selected tab of front window
  return (id of front window as text) & " " & (tty of t) & " " & (number of columns of t) & " " & (number of rows of t)
end tell'
read -r ID TTY C R <ask.out
[ "$C $R" = "$COLS $ROWS" ] || { echo "window is ${C}x${R}, not ${COLS}x${ROWS}: lower --font-size or record fewer columns"; exit 1; }
echo "$ID $TTY" >win
rm -f probe.png; screencapture -x -o "-l$ID" probe.png; [ -s probe.png ] || exit 3
echo "window ${C}x${R}, $(sips -g pixelWidth probe.png | awk '/pixelWidth/{print $2}') px wide"
