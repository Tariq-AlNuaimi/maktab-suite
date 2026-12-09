#!/usr/bin/with-contenv sh
# shellcheck shell=sh
# Maktab names on the meeting welcome page (runs at every start, after the image's
# own 10-config). Jitsi keeps its title in the language files, not in settings.
L=/usr/share/jitsi-meet/lang
sed -i -e 's/"headerTitle": "[^"]*"/"headerTitle": "اجتماعات مكتب"/' \
  -e 's/"headerSubtitle": "[^"]*"/"headerSubtitle": "اجتماعات آمنة وعالية الجودة"/' "$L/main-ar.json" || true
sed -i -e 's/"headerTitle": "[^"]*"/"headerTitle": "Maktab Meet"/' \
  -e 's/"headerSubtitle": "[^"]*"/"headerSubtitle": "Secure, high-quality meetings"/' "$L/main.json" || true
