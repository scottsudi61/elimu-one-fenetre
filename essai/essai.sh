#!/bin/bash
# Uses the window like a person would, with screenshots.
APP="$1"; mkdir -p images; rm -f /tmp/essai.log; N=0
photo() { N=$((N+1)); screencapture -x "images/$(printf %02d $N)-$1.png"; }
ui() { osascript -e "tell application \"System Events\" to $1" 2>&1; }
clic() { cliclick "c:$1,$2"; sleep "${3:-2}"; }
open "$APP"; for i in $(seq 40); do grep -q chargee /tmp/essai.log 2>/dev/null && break; sleep 1; done; sleep 2
photo ouverture
ui 'tell process "ELIMU One" to set position of window 1 to {0, 40}'; ui 'tell process "ELIMU One" to get {position, size, name} of window 1'
ui 'tell process "ELIMU One" to get subrole of buttons of window 1'; ui 'tell process "ELIMU One" to get name of menu bar items of menu bar 1'
sleep 1; T=$((40+28+32+25))
clic 300 $T; photo confirm; ui 'key code 36'; sleep 1
clic 100 $((T+50)); photo choix-fichier; ui 'keystroke "g" using {command down, shift down}'; sleep 1; ui 'keystroke "/tmp/photo.png"'; sleep 1; ui 'key code 36'; sleep 1; ui 'key code 36'; sleep 2; photo fichier-choisi
clic 300 $((T+100)) 4; photo impression-recu; ui 'key code 53'; sleep 2
clic 300 $((T+150)) 4; photo impression-page; ui 'key code 53'; sleep 2
clic 300 $((T+300)) 3; photo camera; ui 'key code 53'; sleep 1
clic 300 $((T+350)) 1; ui 'keystroke "bonjour"'; sleep 1; ui 'keystroke "a" using command down'; ui 'keystroke "c" using command down'; sleep 1; echo "copie: $(pbpaste)"
clic 300 $((T+200)) 3; photo telechargement; ls -l ~/Downloads; ui 'tell process "ELIMU One" to set frontmost to true'; sleep 1
clic 300 $((T+250)) 3; photo nouvelle-page; clic 80 $((T-41)); photo page-fermee
ui 'tell process "ELIMU One" to click (first button of window 1 whose subrole is "AXFullScreenButton")'; sleep 3; photo plein-ecran; ui 'keystroke "f" using {command down, control down}'; sleep 3
ui 'tell process "ELIMU One" to click (first button of window 1 whose subrole is "AXMinimizeButton")'; sleep 2; photo reduite; open "$APP"; sleep 2
ui 'tell process "ELIMU One" to click (first button of window 1 whose subrole is "AXCloseButton")'; sleep 4
pgrep -fl "ELIMU One" && echo "ENCORE OUVERTE"; cat /tmp/essai.log
