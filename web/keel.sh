#!/QOpenSys/usr/bin/sh
# Start, stop or look at Keel's web server on IBM i.
#   sh keel.sh start | stop | status

cd "$(dirname "$0")" || exit 1
PATH=/QOpenSys/pkgs/bin:$PATH
export PATH
umask 077
# Settings, such as KEEL_LIB=MYLIB
[ -f keel.env ] && { set -a; . ./keel.env; set +a; }
pidfile=keel.pid

running() {
  [ -f "$pidfile" ] && ps -p "$(cat "$pidfile")" -o args= 2>/dev/null | grep -q 'server\.js'
}

case "$1" in
  start)
    if running; then echo "Keel is already running."; exit 0; fi
    nohup node server.js >> keel.log 2>&1 < /dev/null &
    echo $! > "$pidfile"
    sleep 3
    tail -1 keel.log
    running || { rm -f "$pidfile"; exit 1; }
    ;;
  stop)
    if running; then kill "$(cat "$pidfile")" && echo "Stopped."; else echo "Keel isn't running."; fi
    rm -f "$pidfile"
    ;;
  status)
    if running; then echo "Running."; tail -1 keel.log; else echo "Keel isn't running."; fi
    ;;
  *) echo "Use: sh keel.sh start | stop | status"; exit 1 ;;
esac
