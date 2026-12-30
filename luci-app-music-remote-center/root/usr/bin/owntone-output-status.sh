#!/bin/sh
# Output status HTML for OwnTone LuCI advanced tab.
mode="$1"

if [ "$mode" = "alsa" ]; then
	sel=$(curl -s --max-time 2 http://127.0.0.1:3689/api/outputs 2>/dev/null | tr '}' '\n' | grep 'Local Audio Output' | grep -o '"selected": [a-z]*' | head -n 1 | sed 's/.*: //')
	card=""
	if [ -f /etc/asound.conf ]; then
		card=$(sed -n 's/.*pcm "hw:\([^,]*\),.*/\1/p' /etc/asound.conf 2>/dev/null | head -n 1)
	fi
	if [ -z "$card" ]; then
		card=$(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | sed 's/[[:space:]]*$//' | head -n 1)
	fi
	[ -n "$card" ] || card="未检测到"
	if [ "$sel" = "true" ]; then
		color="#008000"; label="已选中"
	else
		color="#888"; label="未选中"
	fi
	if [ "$card" = "Loopback" ]; then
		card_label="虚拟声卡"
	else
		card_label="声卡"
	fi
	printf '<div style="line-height:1.8;">ALSA 本地输出：<span style="color:%s;font-weight:bold;">%s</span> ｜ %s：<b>%s</b></div>' "$color" "$label" "$card_label" "$card"
elif [ "$mode" = "http" ]; then
	port=$(uci get owntone.@owntone[0].port 2>/dev/null)
	[ -n "$port" ] || port=3689
	if netstat -lnt 2>/dev/null | grep -q ":$port "; then
		color="#008000"; state="运行中"
	else
		color="#c00"; state="未运行"
	fi
	printf '<div style="line-height:1.8;">HTTP 流服务：<span style="color:%s;font-weight:bold;">%s</span>（端口 %s）<br>WAV：<code>/stream.wav</code>（源 PCM 流重新封装成 WAV 流）</div>' "$color" "$state" "$port"
	printf '<div style="margin-top:6px;"><a id="owntone-http-open" href="#" target="_blank" rel="noopener" class="cbi-button cbi-button-action">打开 HTTP 流</a></div>'
	cat <<OWNTONE_HTTP_EOF
<script>
(function() {
  var link = document.getElementById('owntone-http-open');
  if (link)
    link.href = location.protocol + '//' + location.hostname + ':' + "$port" + '/stream.wav';
})();
</script>
OWNTONE_HTTP_EOF
fi
