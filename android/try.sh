#!/bin/bash
# Installs the app on a virtual phone, takes a photo and a video, and checks that both files are good.
P=app.frame.camera
shot() { adb exec-out screencap -p > "$1.png"; convert "$1.png" -resize 760x760\> -quality 70 "$1.jpg" 2>/dev/null; echo "SHOT $1 $(base64 -w0 "$1.jpg")"; }
finish() { adb logcat -d | grep -E "FRAME|AndroidRuntime|chromium.*(CONSOLE|rror)" | tail -60; exit "$1"; }
command -v convert >/dev/null || sudo apt-get install -yq imagemagick >/dev/null
adb shell settings put global hide_error_dialogs 1; adb shell settings put secure anr_show_background 0; sleep 40
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null; adb shell am force-stop com.google.android.apps.nexuslauncher
adb install -r FRAME.apk || exit 1
adb logcat -c
adb shell am start -W -n $P/.MainActivity; sleep 12; shot welcome
adb shell pm grant $P android.permission.CAMERA; adb shell pm grant $P android.permission.RECORD_AUDIO
adb shell am force-stop $P; sleep 3; adb shell am start -W -a $P.PHOTO -n $P/.MainActivity; sleep 15; shot photo
adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 8; shot taken
adb shell am start -a $P.VIDEO -n $P/.MainActivity; sleep 8
adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 7; shot recording
adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 6; shot saved
# Sky filter and ND: the saved files must be darker where they should be.
tap() { adb shell input tap "$1" "$2"; sleep 2; }
adb shell am start -a $P.PHOTO -n $P/.MainActivity; sleep 6
tap 263 2220; tap 766 1730; sleep 2; shot sky
adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 7
adb shell am start -a $P.VIDEO -n $P/.MainActivity; sleep 8
adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 6; shot skyvideo; adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 6
adb shell am start -a $P.PHOTO -n $P/.MainActivity; sleep 6
tap 352 1730; tap 990 1549; sleep 3; shot nd
adb shell input keyevent KEYCODE_VOLUME_DOWN; sleep 7
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 7; shot sideways
adb shell pidof $P || { echo "The app closed by itself"; finish 1; }
mkdir -p got; adb pull /sdcard/Pictures/FRAME got/photo; adb pull /sdcard/Movies/FRAME got/video
identify got/photo/*.jpg || finish 1
command -v ffprobe >/dev/null || sudo apt-get install -yq ffmpeg >/dev/null
for v in got/video/*.mp4; do ffprobe -v error -show_entries stream=codec_name,width,height,nb_frames:format=duration -of csv "$v" || finish 1; done
n=0; for f in got/photo/*.jpg; do n=$((n+1)); convert "$f" -auto-orient "saved$n.png"; done
for f in got/video/*.mp4; do n=$((n+1)); ffmpeg -v error -y -ss 2 -i "$f" -frames:v 1 "saved$n.png"; done
for f in saved*.png; do echo "got/$f $(identify -format '%wx%h' $f) top $(convert $f -gravity north -crop 100%x8%+0+0 -format '%[fx:mean]' info:) bottom $(convert $f -gravity south -crop 100%x8%+0+0 -format '%[fx:mean]' info:)"; convert $f -resize 300x300 -quality 60 t.jpg; echo "SHOT ${f%.png} $(base64 -w0 t.jpg)"; done
finish 0
