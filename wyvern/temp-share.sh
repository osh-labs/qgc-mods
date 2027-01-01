#!/bin/sh
# Shares the Wyvern Link's temperatures with the flight display panel.
# This runs ON the Wyvern Link, as root. From the ground station:
#
#   ssh root@10.5.0.10 'cat > /tmp/t.sh && sh /tmp/t.sh' < wyvern/temp-share.sh
#   ssh root@10.5.0.10 'cat > /tmp/t.sh && sh /tmp/t.sh undo' < wyvern/temp-share.sh
#
# It adds a read-only page at http://10.5.0.10:8077/cgi-bin/temp, on the WFB-ng tunnel address.

ADDR=10.5.0.10
PORT=8077
DIR=/etc/vtx-temp
START=$DIR/start.sh
RC=/etc/rc.local

stop_server() {
    for p in $(ps w 2>/dev/null | grep "httpd -p $ADDR:$PORT" | grep -v grep | awk '{print $1}'); do
        kill "$p"
    done
}

if [ "$1" = undo ]; then
    stop_server
    [ -f $RC ] && sed -i "\|^$START|d" $RC
    echo "Turned off, and removed from startup. The two small files in $DIR are no longer used."
    exit 0
fi

# Check everything first, so a unit that cannot run this is left unchanged
fail() { echo "STOPPED, nothing was changed: $1"; exit 1; }
[ -f $RC ] || fail "$RC not found."
grep -q '^exit 0' $RC || fail "$RC has no 'exit 0' line."
busybox httpd --help 2>&1 | grep -q -- '-p' || fail "this firmware has no web server (busybox httpd)."
ls /sys/devices/virtual/mstar/msys/TEMP_R /proc/net/*/*/thermal_state 2>/dev/null | grep -q . || fail "no temperature sensors found."

stop_server
mkdir -p $DIR/cgi-bin || fail "could not write to $DIR."

cat > $DIR/cgi-bin/temp <<'EOF'
#!/bin/sh
# Processor temperature, and the hottest radio path. null when a sensor cannot be read.
soc=$(awk '/Temperature/ { print $2 + 0; exit }' /sys/devices/virtual/mstar/msys/TEMP_R 2>/dev/null)
radio=$(cat /proc/net/*/*/thermal_state 2>/dev/null |
    awk -F'temperature: ' 'NF > 1 { t = $2 + 0; if (!n++ || t > max) max = t } END { if (n) print max }')
printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'
printf '{"soc":%s,"radio":%s}\n' "${soc:-null}" "${radio:-null}"
EOF

cat > $START <<EOF
#!/bin/sh
# The tunnel address appears a few seconds after boot, so keep trying until the server can use it
while ! busybox httpd -p $ADDR:$PORT -h $DIR 2>/dev/null; do sleep 2; done
EOF
chmod +x $DIR/cgi-bin/temp $START

grep -q "^$START" $RC || sed -i "s|^exit 0|$START \&\nexit 0|" $RC

$START >/dev/null 2>&1 </dev/null &
sleep 3
if page=$(wget -q -O - http://$ADDR:$PORT/cgi-bin/temp 2>/dev/null); then
    echo "Working: $page"
else
    echo "Installed, but the page does not answer yet. Is the tunnel up? It keeps trying in the background."
fi
echo "Startup file ($RC) now ends with:"
tail -n 4 $RC
