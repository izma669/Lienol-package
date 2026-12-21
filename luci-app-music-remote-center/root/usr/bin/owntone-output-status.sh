#!/bin/sh
# Output status HTML for OwnTone LuCI advanced tab.
mode="$1"

if [ "$mode" = "alsa" ]; then
	sel=$(curl -s --max-time 2 http://127.0.0.1:3689/api/outputs 2>/dev/null | tr '}' '\n' | grep 'Local Audio Output' | grep -o '"selected": [a-z]*' | head -n 1 | sed 's/.*: //')
	card=$(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | sed 's/[[:space:]]*$//' | grep -v '^Loopback$' | head -n 1)
	[ -n "$card" ] || card="未检测到"
	if [ "$sel" = "true" ]; then
		color="#008000"; label="已选中"
	else
		color="#888"; label="未选中"
	fi
	printf '<div style="line-height:1.8;">ALSA 本地输出：<span style="color:%s;font-weight:bold;">%s</span> ｜ 声卡：<b>%s</b></div>' "$color" "$label" "$card"
elif [ "$mode" = "http" ]; then
	port=$(uci get owntone.@owntone[0].port 2>/dev/null)
	[ -n "$port" ] || port=3689
	if netstat -lnt 2>/dev/null | grep -q ":$port "; then
		color="#008000"; state="运行中"
	else
		color="#c00"; state="未运行"
	fi
	printf '<div style="line-height:1.8;">HTTP 流服务：<span style="color:%s;font-weight:bold;">%s</span>（端口 %s）<br>WAV：<code>/stream.wav</code>（转封装 WAV）</div>' "$color" "$state" "$port"
	printf '<div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-top:6px;">'
	printf '<button type="button" id="owntone-http-toggle" class="cbi-button cbi-button-action" style="padding:2px 8px;">▶ 打开 HTTP 流</button>'
	printf '<a id="owntone-http-open" href="#" target="_blank" rel="noopener" title="在新窗口打开 WAV 流">↗</a>'
	printf '<span style="font-size:12px;color:#666;">音量</span>'
	printf '<input id="owntone-http-volume" type="range" min="0" max="100" value="10" style="width:100px;" disabled="disabled" />'
	printf '<span id="owntone-http-state" style="font-size:12px;color:#888;">未播放</span>'
	printf '</div>'
	cat <<OWNTONE_HTTP_EOF
<script>
(function() {
  var port = "$port";
  var toggle = document.getElementById('owntone-http-toggle');
  if (!toggle) return;
  var slider = document.getElementById('owntone-http-volume');
  var state = document.getElementById('owntone-http-state');
  var open = document.getElementById('owntone-http-open');
  var streamBase = location.protocol + '//' + location.hostname + ':' + port + '/stream.wav';
  if (open) open.href = streamBase;
  var audio = null;

  function setState(text, color) {
    if (state) { state.textContent = text; state.style.color = color || '#888'; }
  }
  function stop() {
    if (audio) { try { audio.pause(); } catch (e) {} audio = null; }
    toggle.textContent = '▶ 打开 HTTP 流';
    if (slider) slider.disabled = true;
    setState('未播放', '#888');
  }
  function play() {
    if (audio) return;
    audio = new Audio(streamBase + '?x=' + Date.now());
    audio.volume = (Number(slider && slider.value) || 0) / 100;
    audio.addEventListener('playing', function() { setState('播放中', '#008000'); });
    audio.addEventListener('waiting', function() { setState('缓冲中...', '#c80'); });
    audio.addEventListener('error', function() { stop(); setState('播放失败', '#c00'); });
    audio.addEventListener('ended', function() { stop(); });
    toggle.textContent = '■ 停止 HTTP 流';
    if (slider) slider.disabled = false;
    setState('连接中...', '#666');
    var promise = audio.play();
    if (promise && promise.catch) promise.catch(function() { stop(); setState('浏览器阻止了播放', '#c00'); });
  }
  toggle.addEventListener('click', function() { if (audio) stop(); else play(); });
  if (slider) slider.addEventListener('input', function() { if (audio) audio.volume = (Number(slider.value) || 0) / 100; });
  setState('未播放', '#888');
})();
</script>
OWNTONE_HTTP_EOF
fi
