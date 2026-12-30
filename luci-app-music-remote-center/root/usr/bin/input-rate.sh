#!/bin/sh
# Show Owntone FIFO path and I/O format.
wget -T 2 -t 1 -qO /tmp/ir-player.json http://127.0.0.1:3689/api/player 2>/dev/null
item=$(/usr/bin/jsonfilter -i /tmp/ir-player.json -e '@.item_id' 2>/dev/null)
rate=""
if [ -n "$item" ] && [ "$item" != "0" ]; then
	wget -T 2 -t 1 -qO /tmp/ir-queue.json http://127.0.0.1:3689/api/queue 2>/dev/null
	track=$(/usr/bin/jsonfilter -i /tmp/ir-queue.json -e "@.items[@.id=$item].track_id" 2>/dev/null)
	if [ -n "$track" ]; then
		wget -T 2 -t 1 -qO /tmp/ir-track.json "http://127.0.0.1:3689/api/library/tracks/$track" 2>/dev/null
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

fifo_buffer="—"
if [ -x /usr/bin/fifo-usage ]; then
	set -- $(/usr/bin/fifo-usage "$fifo_path" 2>/dev/null)
	if [ -n "$2" ] && [ "$2" -gt 0 ] 2>/dev/null; then
		pct=$(( $1 * 100 / $2 ))
		fifo_buffer=$(printf '<span style="color:#008000;font-weight:bold;">%s</span> / <span style="color:#008000;font-weight:bold;">%s</span> 字节（<span style="color:#008000;font-weight:bold;">%d%%</span>）' "$1" "$2" "$pct")
	fi
fi
fifo_path_line=$(printf 'FIFO 路径：%s%s%s ｜ 缓冲池：<span id="owntone-fifo-buffer">%s</span>' "$G" "$fifo_path" "$E" "$fifo_buffer")
fifo_script=$(cat <<'FIFOEOF'
<script>
(function() {
  if (window.__owntoneFifoTimer) clearInterval(window.__owntoneFifoTimer);
  function refresh() {
    fetch('/cgi-bin/luci/admin/multimedia/owntone/fifo_usage', { cache: 'no-store' })
      .then(function(r) { return r.json(); })
      .then(function(d) {
        var el = document.getElementById('owntone-fifo-buffer');
        if (!el || !d || !d.cap) return;
        var pct = Math.round((d.used || 0) * 100 / d.cap);
        el.innerHTML = '<span style="color:#008000;font-weight:bold;">' + (d.used || 0) +
          '</span> / <span style="color:#008000;font-weight:bold;">' + d.cap +
          '</span> 字节（<span style="color:#008000;font-weight:bold;">' + pct + '%</span>）';
      }).catch(function() {});
  }
  refresh();
  window.__owntoneFifoTimer = setInterval(refresh, 1000);
})();
</script>
FIFOEOF
)

if [ -z "$rate" ]; then
	printf '%s<br>源曲目 %s未播放%s%s' \
		"$fifo_path_line" "$G" "$E" "$fifo_script"
	exit 0
fi

printf '%s<br>' "$fifo_path_line"
printf '源曲目 %s%s%s Hz ｜ FIFO 输出 %s%s%s Hz / %s16%s bit / %s2%s ch（%s%s%s）' \
	"$G" "$rate" "$E" "$G" "${fifo_rate:-?}" "$E" "$G" "$E" "$G" "$E" "$G" "${fifo_label:-raw}" "$E"
printf '%s' "$fifo_script"
