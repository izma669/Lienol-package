#!/bin/sh
# OwnTone outputs ONLY to Local Audio Output (owntone_vol on Loopback bus).
# Downstream audiomix-tee feeds both /tmp/snapfifo (Snapserver) and the hot-plug USB DAC.
API=http://127.0.0.1:3689/api
OUT=$(curl -s --max-time 3 "$API/outputs") || exit 1
LID=$(printf '%s' "$OUT" | tr '}' '\n' | grep '"name": "Local Audio Output"' | grep -o '"id": "[0-9]*"' | head -n1 | grep -o '[0-9]*')
[ -z "$LID" ] && exit 1
for ID in $(printf '%s' "$OUT" | tr '}' '\n' | grep -o '"id": "[0-9]*"' | grep -o '[0-9]*'); do
	[ "$ID" = "$LID" ] && continue
	curl -s --max-time 3 -X PUT -H 'Content-Type: application/json' -d '{"selected":false}' "$API/outputs/$ID" >/dev/null 2>&1
done
curl -s --max-time 3 -X PUT -H 'Content-Type: application/json' -d '{"selected":true}' "$API/outputs/$LID" >/dev/null 2>&1
exit 0
