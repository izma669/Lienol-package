#!/bin/sh
# Window-based scheduled playback & crash/reboot recovery daemon for OwnTone.
# Supports local file/dir/M3U/HTTP streams, cross-midnight windows, play mode,
# automatic recovery after OwnTone crash/restart or router reboot, and auto-stop at window end.

cfg() { uci -q get "owntone.@owntone[0].$1"; }
get_port() {
	local p
	p="$(cfg port)"
	case "$p" in ''|*[!0-9]*) p=3689 ;; esac
	echo "$p"
}
api_url() { echo "http://127.0.0.1:$(get_port)"; }

ACTIVE_FILE="/var/run/owntone-playsched.active"
RELOAD_FLAG="/var/run/owntone-playsched.reload"
PID_FILE="/var/run/owntone.pid"

stop_play()   { curl -s -m 5 -X PUT "$(api_url)/api/player/stop" >/dev/null 2>&1; }
clear_queue() { curl -s -m 5 -X PUT "$(api_url)/api/queue/clear" >/dev/null 2>&1; }
start_play()  { curl -s -m 5 -X PUT "$(api_url)/api/player/play" >/dev/null 2>&1; }

api_ready() {
	curl -s -m 3 "$(api_url)/api/player" 2>/dev/null | grep -q '"state"'
}

library_ready() {
	local lj
	lj="$(curl -s -m 3 "$(api_url)/api/library" 2>/dev/null)"
	echo "$lj" | grep -q '"updating": *false' || return 1
	return 0
}

get_owntone_pid() {
	local p=""
	[ -f "$PID_FILE" ] && p="$(cat "$PID_FILE" 2>/dev/null | tr -d '\r\n')"
	if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then
		echo "$p"
		return 0
	fi
	pidof owntone 2>/dev/null | awk '{print $1}'
}

get_player_state() {
	curl -s -m 3 "$(api_url)/api/player" 2>/dev/null | sed -n 's/.*"state": *"\([^"]*\)".*/\1/p' | head -n 1
}

queue_count() {
	curl -s -m 3 "$(api_url)/api/queue" 2>/dev/null | sed -n 's/.*"count": *\([0-9][0-9]*\).*/\1/p' | head -n 1
}

urlencode() {
	STR="$1" lua -e '
		local u = require "luci.http.protocol"
		io.write(u.urlencode(os.getenv("STR") or ""))
	' 2>/dev/null
}

owntone_expr_escape() {
	STR="$1" lua -e '
		local s = (os.getenv("STR") or ""):gsub("\\", "\\\\"):gsub("\"", "\\\"")
		io.write(s)
	' 2>/dev/null
}

add_by_expr() {
	local expr="$1" enc
	enc="$(urlencode "$expr")"
	[ -n "$enc" ] || return 1
	curl -s -m 10 -X POST "$(api_url)/api/queue/items/add?expression=${enc}&playback=start" 2>/dev/null
}

add_by_uri() {
	local uri="$1" enc
	enc="$(urlencode "$uri")"
	[ -n "$enc" ] || return 1
	curl -s -m 10 -X POST "$(api_url)/api/queue/items/add?uris=${enc}&playback=start" 2>/dev/null
}

find_playlist_uri() {
	local target="$1"
	curl -s -m 5 "$(api_url)/api/library/playlists" 2>/dev/null | TARGET="$target" lua -e '
		local j = require "luci.jsonc"
		local raw = io.read("*a") or ""
		local d = j.parse(raw)
		local t = os.getenv("TARGET") or ""
		if d and type(d.items) == "table" then
			for _, it in ipairs(d.items) do
				if it.path == t and it.uri then
					io.write(it.uri)
					return
				end
			end
		end
	' 2>/dev/null
}


get_softvol_card() {
	local conf=/etc/asound.conf card="" num=""
	if [ -f "$conf" ]; then
		card="$(sed -n '/pcm\.owntone_vol/,/^}/ s/.*card[[:space:]]\+\([^[:space:];}]*\).*/\1/p' "$conf" 2>/dev/null | head -n 1)"
	fi
	if [ -n "$card" ]; then
		case "$card" in
			*[!0-9]*) num="$(sed -n "s/^ *\([0-9][0-9]*\) \[$card[[:space:]]*\].*/\1/p" /proc/asound/cards 2>/dev/null | head -n 1)" ;;
			*) num="$card" ;;
		esac
	fi
	[ -n "$num" ] || num="$(sed -n 's/^ *\([0-9][0-9]*\) \[Loopback.*/\1/p' /proc/asound/cards 2>/dev/null | head -n 1)"
	[ -n "$num" ] || num=0
	echo "$num"
}

get_owntone_vol() {
	local v
	v="$(curl -s -m 3 "$(api_url)/api/player" 2>/dev/null | sed -n 's/.*"volume"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n 1)"
	if [ -z "$v" ]; then
		local card
		card="$(get_softvol_card)"
		v="$(amixer -c "$card" sget owntone_vol 2>/dev/null | sed -n 's/.*\[\([0-9][0-9]*\)%\].*/\1/p' | head -n 1)"
	fi
	echo "$v"
}

set_owntone_vol() {
	local v="$1" card
	case "$v" in ''|*[!0-9]*) return 1 ;; esac
	[ "$v" -gt 100 ] && v=100
	card="$(get_softvol_card)"
	curl -s -m 3 -X PUT "$(api_url)/api/player/volume?volume=${v}" >/dev/null 2>&1 || true
	amixer -c "$card" sset owntone_vol "${v}%" unmute >/dev/null 2>&1 || true
}

enforce_slot_volume() {
	local i="$1" vmode="$2" vval="$3"
	[ -n "$vmode" ] || vmode="$(cfg "ps${i}_vol_mode")"
	[ -n "$vval" ]  || vval="$(cfg "ps${i}_vol_val")"
	case "$vmode" in
		max|min|lock) ;;
		*) return 0 ;;
	esac
	case "$vval" in ''|*[!0-9]*) return 0 ;; esac
	[ "$vval" -gt 100 ] && vval=100

	local cur
	cur="$(get_owntone_vol)"
	case "$cur" in ''|*[!0-9]*) cur="" ;; esac

	case "$vmode" in
		max)
			if [ -z "$cur" ] || [ "$cur" -gt "$vval" ]; then
				set_owntone_vol "$vval"
				logger -t owntone "playsched: 定时 $i 音量上限控制 owntone_vol ${cur:-?}% -> ${vval}% (<= ${vval}%)"
			fi
			;;
		min)
			if [ -z "$cur" ] || [ "$cur" -lt "$vval" ]; then
				set_owntone_vol "$vval"
				logger -t owntone "playsched: 定时 $i 音量下限控制 owntone_vol ${cur:-?}% -> ${vval}% (>= ${vval}%)"
			fi
			;;
		lock)
			if [ -z "$cur" ] || [ "$cur" -ne "$vval" ]; then
				set_owntone_vol "$vval"
				logger -t owntone "playsched: 定时 $i 音量锁定 owntone_vol ${cur:-?}% -> ${vval}%"
			fi
			;;
	esac
}

apply_play_mode() {
	local i="$1" shuf rep
	shuf="$(cfg "ps${i}_shuffle")"
	rep="$(cfg "ps${i}_repeat")"
	case "$shuf" in
		1) curl -s -m 5 -X PUT "$(api_url)/api/player/shuffle?state=true" >/dev/null 2>&1 ;;
		0) curl -s -m 5 -X PUT "$(api_url)/api/player/shuffle?state=false" >/dev/null 2>&1 ;;
	esac
	case "$rep" in
		all|single|off) curl -s -m 5 -X PUT "$(api_url)/api/player/repeat?state=$rep" >/dev/null 2>&1 ;;
	esac
}

play_file() {
	local list="$1"
	[ -n "$list" ] || return 1
	case "$list" in
		http://*|https://*)
			add_by_uri "$list" >/dev/null
			;;
		*.m3u|*.m3u8|*.M3U|*.M3U8|*.pls|*.PLS)
			local pl_uri
			pl_uri="$(find_playlist_uri "$list")"
			if [ -n "$pl_uri" ]; then
				add_by_uri "$pl_uri" >/dev/null
			elif [ -f "$list" ]; then
				local pdir
				pdir="$(dirname "$list")"
				while IFS= read -r line || [ -n "$line" ]; do
					line="$(printf '%s' "$line" | tr -d '\r')"
					case "$line" in
						''|'#'*) continue ;;
						http://*|https://*) add_by_uri "$line" >/dev/null ;;
						/*)
							local ep
							ep="$(owntone_expr_escape "$line")"
							add_by_expr "path is \"$ep\"" >/dev/null
							;;
						*)
							local ep
							ep="$(owntone_expr_escape "${pdir}/${line}")"
							add_by_expr "path is \"$ep\"" >/dev/null
							;;
					esac
				done < "$list"
			fi
			;;
		*)
			if [ -d "$list" ]; then
				local dir_clean="${list%/}" ed
				ed="$(owntone_expr_escape "$dir_clean")"
				add_by_expr "path starts with \"$ed/\"" >/dev/null
			else
				local ef
				ef="$(owntone_expr_escape "$list")"
				add_by_expr "path is \"$ef\"" >/dev/null
			fi
			;;
	esac
	start_play
	local cnt
	cnt="$(queue_count)"
	logger -t owntone "playsched queued=${cnt:-0}: $list"
	[ "${cnt:-0}" -gt 0 ] 2>/dev/null
}

# Evaluate all 4 slots in one fast Lua call using current local time.
# Prints: "<slot>|<win_key>|<recover>|<noauto>|<repeat>|<list>" or empty if no window is active.
eval_active_slot() {
	lua -e '
		local uci = require("luci.model.uci").cursor()
		local sid = nil
		uci:foreach("owntone", "owntone", function(s) sid = s[".name"] end)
		if not sid then return end
		local function g(k)
			local v = uci:get("owntone", sid, k)
			if not v then return "" end
			v = tostring(v):gsub("^%s+", ""):gsub("%s+$", "")
			if v == "*" then return "" end
			return v
		end
		local function match_csv(cfg_val, num)
			if cfg_val == "" then return true end
			for tok in cfg_val:gmatch("[^,]+") do
				if tonumber(tok) == num then return true end
			end
			return false
		end
		local function date_matches(mon_c, mday_c, wday_c, dt)
			-- Lua wday: 1=Sun,2=Mon..7=Sat -> ISO 1=Mon..7=Sun
			local iso_wday = (dt.wday == 1) and 7 or (dt.wday - 1)
			if not match_csv(mon_c, dt.month) then return false end
			if not match_csv(mday_c, dt.day) then return false end
			if not match_csv(wday_c, iso_wday) then return false end
			return true
		end

		local now = os.time()
		local today = os.date("*t", now)
		local yest  = os.date("*t", now - 86400)
		local now_min = today.hour * 60 + today.min

		for i = 1, 4 do
			if g("ps" .. i .. "_en") == "1" then
				local list = g("ps" .. i .. "_list")
				local sh = g("ps" .. i .. "_hour")
				local sm = g("ps" .. i .. "_min")
				local t  = g("ps" .. i .. "_time")
				if sh == "" and sm == "" and t:find(":") then
					sh, sm = t:match("^(%d+):(%d+)$")
					sh = sh or ""; sm = sm or ""
				end
				local eh = g("ps" .. i .. "_end_hour")
				local em = g("ps" .. i .. "_end_min")
				if eh == "" or em == "" then
					-- Backwards compatibility with legacy stop_mode / stop_hour / stop_mins
					local smode = g("ps" .. i .. "_stop_mode")
					if smode == "at_time" then
						eh = g("ps" .. i .. "_stop_hour")
						em = g("ps" .. i .. "_stop_min")
					elseif smode == "duration" then
						local dm = tonumber(g("ps" .. i .. "_stop_mins"))
						if dm and dm >= 1 and tonumber(sh) and tonumber(sm) then
							local tot = (tonumber(sh) * 60 + tonumber(sm) + dm) % 1440
							eh = string.format("%02d", math.floor(tot / 60))
							em = string.format("%02d", tot % 60)
						end
					else
						local oh = g("ps" .. i .. "_stop_hour")
						local om = g("ps" .. i .. "_stop_min")
						if oh ~= "" and om ~= "" then eh, em = oh, om end
					end
				end

				local shn, smn, ehn, emn = tonumber(sh), tonumber(sm), tonumber(eh), tonumber(em)
				if list ~= "" and shn and smn and ehn and emn then
					local smin = shn * 60 + smn
					local emin = ehn * 60 + emn
					if smin ~= emin then
						local mon_c  = g("ps" .. i .. "_month")
						local mday_c = g("ps" .. i .. "_mdays")
						local wday_c = g("ps" .. i .. "_days")
						local matched = false
						local win_day = ""
						if smin < emin then
							if now_min >= smin and now_min < emin and date_matches(mon_c, mday_c, wday_c, today) then
								matched = true
								win_day = string.format("%04d-%02d-%02d", today.year, today.month, today.day)
							end
						else
							-- Cross-midnight window [smin, 1440) U [0, emin)
							if now_min >= smin and date_matches(mon_c, mday_c, wday_c, today) then
								matched = true
								win_day = string.format("%04d-%02d-%02d", today.year, today.month, today.day)
							elseif now_min < emin and date_matches(mon_c, mday_c, wday_c, yest) then
								matched = true
								win_day = string.format("%04d-%02d-%02d", yest.year, yest.month, yest.day)
							end
						end
						if matched then
							local rec = g("ps" .. i .. "_recover")
							if rec == "" then rec = "1" end
							local noa = g("ps" .. i .. "_noautoplay")
							if noa == "" then noa = "1" end
							local rep = g("ps" .. i .. "_repeat")
							local vmode = g("ps" .. i .. "_vol_mode")
							local vval  = g("ps" .. i .. "_vol_val")
							local win_key = string.format("%d_%s_%02d:%02d-%02d:%02d", i, win_day, shn, smn, ehn, emn)
							io.write(string.format("%d|%s|%s|%s|%s|%s|%s|%s", i, win_key, rec, noa, rep, vmode, vval, list))
							return
						end
					end
				end
			end
		end
	' 2>/dev/null
}

run_slot() {
	local i="$1" reason="${2:-window}"
	local list
	list="$(cfg "ps${i}_list")"
	[ -n "$list" ] || return 1
	api_ready || return 1
	# For local /mnt files/dirs/m3u, wait if OwnTone is currently scanning the DB
	case "$list" in
		http://*|https://*) ;;
		*)
			if ! library_ready; then
				return 2
			fi
			;;
	esac
	logger -t owntone "playsched[$reason] slot=$i: $list"
	stop_play
	clear_queue
	apply_play_mode "$i"
	enforce_slot_volume "$i"
	play_file "$list"
	local rc=$?
	enforce_slot_volume "$i"
	return $rc
}

if [ "$1" = "--is-active" ]; then
	hit="$(eval_active_slot)"
	if [ -n "$hit" ]; then
		noa="$(printf '%s' "$hit" | cut -d'|' -f4)"
		[ "$noa" = "1" ] && exit 0
	fi
	exit 1
fi

if [ "$1" = "--has-vol-rule" ]; then
	hit="$(eval_active_slot)"
	if [ -n "$hit" ]; then
		vm="$(printf '%s' "$hit" | cut -d'|' -f6)"
		case "$vm" in max|min|lock) exit 0 ;; esac
	fi
	exit 1
fi

if [ "$1" = "--run-slot" ] && [ -n "$2" ]; then
	run_slot "$2" "manual_test"
	exit 0
fi

if [ "$1" = "--test" ] && [ -n "$2" ]; then
	stop_play
	clear_queue
	play_file "$2"
	exit 0
fi

CUR_SLOT=""
CUR_WIN=""
CUR_LIST=""
CUR_PID=""
STOP_TICKS=0
rm -f "$ACTIVE_FILE"

while :; do
	# If user saved new schedule config, force re-evaluation of active window
	if [ -f "$RELOAD_FLAG" ]; then
		rm -f "$RELOAD_FLAG"
		CUR_WIN=""
		CUR_LIST=""
		STOP_TICKS=0
	fi

	hit="$(eval_active_slot)"
	if [ -z "$hit" ]; then
		# Left an active window -> stop playback cleanly
		if [ -n "$CUR_SLOT" ]; then
			logger -t owntone "playsched: 定时 $CUR_SLOT 时间段结束，自动停止播放"
			stop_play
			CUR_SLOT=""
			CUR_WIN=""
			CUR_LIST=""
			CUR_PID=""
			STOP_TICKS=0
			rm -f "$ACTIVE_FILE"
		fi
		sleep 10
		continue
	fi

	slot="$(printf '%s' "$hit" | cut -d'|' -f1)"
	wkey="$(printf '%s' "$hit" | cut -d'|' -f2)"
	rec="$(printf '%s' "$hit" | cut -d'|' -f3)"
	rep="$(printf '%s' "$hit" | cut -d'|' -f5)"
	vmode="$(printf '%s' "$hit" | cut -d'|' -f6)"
	vval="$(printf '%s' "$hit" | cut -d'|' -f7)"
	list="$(printf '%s' "$hit" | cut -d'|' -f8-)"

	echo "$slot" > "$ACTIVE_FILE"

	if ! api_ready; then
		# OwnTone is currently restarting or stopped; keep waiting to recover once it's back!
		sleep 5
		continue
	fi

	cur_pid="$(get_owntone_pid)"

	# Case 1: Newly entered window (or router rebooted / config changed mid-window)
	if [ "$wkey" != "$CUR_WIN" ] || [ "$list" != "$CUR_LIST" ]; then
		if run_slot "$slot" "enter"; then
			CUR_SLOT="$slot"
			CUR_WIN="$wkey"
			CUR_LIST="$list"
			CUR_PID="$cur_pid"
			STOP_TICKS=0
		else
			# Library still scanning or queue empty -> retry next tick!
			CUR_SLOT="$slot"
			sleep 5
			continue
		fi
		sleep 10
		continue
	fi

	# Enforce owntone_vol volume policy continuously during active window
	enforce_slot_volume "$slot" "$vmode" "$vval"

	# Case 2: Already inside active window — monitor crash/restart or unexpected stop
	if [ "$rec" = "1" ]; then
		if [ -n "$cur_pid" ] && [ -n "$CUR_PID" ] && [ "$cur_pid" != "$CUR_PID" ]; then
			logger -t owntone "playsched: 检测到 OwnTone 进程重启 ($CUR_PID -> $cur_pid)，正在恢复定时 $slot 播放"
			if run_slot "$slot" "crash_recover"; then
				CUR_PID="$cur_pid"
				STOP_TICKS=0
			else
				sleep 5
				continue
			fi
		else
			pstate="$(get_player_state)"
			if [ "$pstate" = "play" ]; then
				STOP_TICKS=0
			elif [ "$pstate" = "pause" ]; then
				# Respect manual pause by the user
				STOP_TICKS=0
			elif [ "$pstate" = "stop" ]; then
				qcnt="$(queue_count)"
				# Respect repeat=off natural finish if queue still has tracks (unless HTTP stream dropped)
				need_rec=1
				if [ "$rep" = "off" ] && [ "${qcnt:-0}" -gt 0 ] 2>/dev/null; then
					case "$list" in
						http://*|https://*) need_rec=1 ;;
						*) need_rec=0 ;;
					esac
				fi
				if [ "$need_rec" = "1" ]; then
					STOP_TICKS=$((STOP_TICKS + 1))
					if [ "$STOP_TICKS" -ge 2 ]; then
						logger -t owntone "playsched: 定时 $slot 时间段内检测到播放中断 (state=stop, queue=${qcnt:-0})，自动恢复播放"
						if run_slot "$slot" "stop_recover"; then
							CUR_PID="$cur_pid"
							STOP_TICKS=0
						fi
					fi
				fi
			fi
		fi
	fi

	sleep 10
done
