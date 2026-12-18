#!/bin/sh
# Show Owntone FIFO path and I/O format.
wget -qO /tmp/ir-player.json http://127.0.0.1:3689/api/player 2>/dev/null
item=$(/usr/bin/jsonfilter -i /tmp/ir-player.json -e '@.item_id' 2>/dev/null)
rate=""
if [ -n "$item" ] && [ "$item" != "0" ]; then
	wget -qO /tmp/ir-queue.json http://127.0.0.1:3689/api/queue 2>/dev/null
	track=$(/usr/bin/jsonfilter -i /tmp/ir-queue.json -e "@.items[@.id=$item].track_id" 2>/dev/null)
	if [ -n "$track" ]; then
		wget -qO /tmp/ir-track.json "http://127.0.0.1:3689/api/library/tracks/$track" 2>/dev/null
		rate=$(/usr/bin/jsonfilter -i /tmp/ir-track.json -e '@.samplerate' 2>/dev/null)
	fi
fi

fifo=$(cat /etc/owntone_fifo_format 2>/dev/null)
case "$fifo" in
	''|*[!0-9]*) fifo_rate="$rate"; fifo_label="raw" ;;
	*) fifo_rate="$fifo"; fifo_label="$fifo" ;;
esac

conf=/var/etc/owntone.conf
[ -f "$conf" ] || conf=/etc/owntone.conf
fifo_path=""
fifo_name=""
if [ -f "$conf" ]; then
	fifo_path=$(sed -n '/^fifo[[:space:]]*{/,/^}/ s/^[[:space:]]*path[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$conf" | head -n 1)
	fifo_name=$(sed -n '/^fifo[[:space:]]*{/,/^}/ s/^[[:space:]]*nickname[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$conf" | head -n 1)
fi
[ -n "$fifo_path" ] || fifo_path="/tmp/snapfifo"
[ -n "$fifo_name" ] || fifo_name="snapcast"

G='<span style="color:#008000;font-weight:bold;">'
E='</span>'

fifo_usage=""
if [ -x /usr/bin/fifo-usage ]; then
	set -- $(/usr/bin/fifo-usage "$fifo_path" 2>/dev/null)
	if [ -n "$2" ] && [ "$2" -gt 0 ] 2>/dev/null; then
		pct=$(( $1 * 100 / $2 ))
		fifo_usage=$(printf '<br>FIFO 缓冲：%s%s%s / %s%s%s 字节（%s%d%%%s）' "$G" "$1" "$E" "$G" "$2" "$E" "$G" "$pct" "$E")
	fi
fi

if [ -z "$rate" ]; then
	printf 'FIFO 路径：%s%s%s<br>源曲目 %s未播放%s' \
		"$G" "$fifo_path" "$E" "$G" "$E"
	printf '%s' "$fifo_usage"
	exit 0
fi

printf 'FIFO 路径：%s%s%s<br>' \
	"$G" "$fifo_path" "$E"
printf '源曲目 %s%s%s Hz ｜ FIFO 输出 %s%s%s Hz / %s16%s bit / %s2%s ch（%s%s%s）' \
	"$G" "$rate" "$E" "$G" "${fifo_rate:-?}" "$E" "$G" "$E" "$G" "$E" "$G" "${fifo_label:-raw}" "$E"
printf '%s' "$fifo_usage"
