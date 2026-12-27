#!/bin/bash
APP="$1"; mkdir -p images; rm -f /tmp/essai.log
ui() { perl -e "alarm 20; exec @ARGV" osascript -e "tell application \"System Events\" to $1" 2>&1; }
W='tell process "ELIMU One" to'
photo() { screencapture -x "images/$1.png"; }
start() { echo "$1" > /tmp/etape; echo "== $1" >> /tmp/essai.log; open "$APP"; for _ in $(seq 60); do tail -3 /tmp/essai.log | grep -q chargee && break; sleep 0.5; done; sleep "${2:-5}"; ui "$W set position of window 1 to {0, 40}" >/dev/null; }
stop() { pkill -x "ELIMU One"; for _ in $(seq 20); do tail -1 /tmp/essai.log | grep -q arrete && break; sleep 0.5; done; }
start ouverture 3
ui "$W get {name, position, size} of window 1"; ui "$W get subrole of buttons of window 1"; ui "$W get name of menu bar items of menu bar 1"
sleep 1; photo ouverture; T=$((40+28+32))
cliclick c:300,$((T+375)) w:500 t:bonjour w:500 kd:cmd t:a t:c ku:cmd; sleep 1; echo "copie: $(pbpaste)"
cliclick c:60,$((T+75)); sleep 2; photo choix-fichier; ui 'keystroke "g" using {command down, shift down}'; sleep 1; ui 'keystroke "/tmp/photo.png"'; sleep 1; ui 'key code 36'; sleep 1; ui 'key code 36'; sleep 2; photo fichier-choisi
stop
for step in confirm recu page telechargement nouvelle camera; do start $step; photo $step
  if [ $step = confirm ]; then ui 'key code 36'; sleep 1; fi
  if [ $step = nouvelle ]; then cliclick c:80,$((T-16)); sleep 2; photo page-fermee; fi
  stop; done
start boutons 3
ui "$W click (first button of window 1 whose subrole is \"AXFullScreenButton\")"; sleep 4; photo plein-ecran; ui 'keystroke "f" using {command down, control down}'; sleep 4
ui "$W click (first button of window 1 whose subrole is \"AXMinimizeButton\")"; sleep 2; photo reduite; open "$APP"; sleep 3; photo revenue
ui "$W click (first button of window 1 whose subrole is \"AXCloseButton\")"; sleep 4; pgrep -x "ELIMU One" && echo "ENCORE OUVERTE"
cat /tmp/essai.log; ls -l ~/Downloads
