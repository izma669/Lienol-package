#!/bin/sh
# Show Owntone FIFO path, I/O format and Snapserver target format.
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

# Read FIFO output path/nickname from the generated owntone config.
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

snap=$(sed -n 's/.*sampleformat=\([0-9][0-9]*\):16:2.*/\1/p' /etc/snapserver.conf | head -n 1)

if [ -z "$rate" ]; then
	printf 'FIFO 路径：<b>%s</b> ｜ 输出名：%s<br>源曲目 <b>未播放</b>' "$fifo_path" "$fifo_name"
	exit 0
fi

printf 'FIFO 路径：<b>%s</b> ｜ 输出名：%s<br>' "$fifo_path" "$fifo_name"
printf '源曲目 %s Hz ｜ FIFO 输出 %s Hz / 16 bit / 2 ch（%s）' \
	"$rate" "${fifo_rate:-?}" "$fifo_label"
if [ -n "$snap" ]; then
	printf '<br>Snapserver 当前 PCM 格式：%s Hz' "$snap"
fi
printf '<br>Snapserver 源路径填 <code>%s</code>，PCM 格式填 <code>%s:16:2</code>' \
	"$fifo_path" "${fifo_rate:-?}"
