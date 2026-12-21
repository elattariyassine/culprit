#!/bin/sh
# Makes a real network load for probe to judge. usage: jam.sh up | trickle | down   (at most 40 MB, 40 s)
send() { head -c 5000000 /dev/zero | curl -s -o /dev/null -m 40 "$@" -X POST -H "Content-Type: application/octet-stream" --data-binary @- "https://speed.cloudflare.com/__up"; }
case "$1" in
  up)      for i in 1 2 3 4; do send & done ;;
  trickle) for i in $(seq 1 24); do head -c 40000 /dev/zero; sleep 0.5; done |   # paced at the source: curl's own limit bursts
             curl -s -o /dev/null -m 25 -X POST -T - "https://speed.cloudflare.com/__up" & ;;
  down)    for i in 1 2 3 4; do curl -s -o /dev/null -m 25 "https://speed.cloudflare.com/__down?bytes=10000000" & done ;;
esac
wait
