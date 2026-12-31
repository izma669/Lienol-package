#!/bin/sh
# Scheduled playback runner for OwnTone (file/dir/M3U/HTTP + play mode + scheduled auto-stop).
API=http://127.0.0.1:3689
cfg() { uci -q get "owntone.@owntone[0].$1"; }
state=/var/run/owntone-playstate
stopfile=/var/run/owntone-playstop

stop_play() { curl -s -m 5 -X PUT "$API/api/player/stop" >/dev/null 2>&1; }
clear_queue() { curl -s -m 5 -X PUT "$API/api/queue/clear" >/dev/null 2>&1; }
start_play() { curl -s -m 5 -X PUT "$API/api/player/play" >/dev/null 2>&1; }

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
	local expr="$1"
	local enc
	enc="$(urlencode "$expr")"
	[ -n "$enc" ] || return 1
	curl -s -m 10 -X POST "$API/api/queue/items/add?expression=${enc}&playback=start" 2>/dev/null
}

add_by_uri() {
	local uri="$1"
	local enc
	enc="$(urlencode "$uri")"
	[ -n "$enc" ] || return 1
	curl -s -m 10 -X POST "$API/api/queue/items/add?uris=${enc}&playback=start" 2>/dev/null
}

find_playlist_uri() {
	local target="$1"
	curl -s -m 5 "$API/api/library/playlists" 2>/dev/null | TARGET="$target" lua -e '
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

queue_count() {
	curl -s -m 5 "$API/api/queue" 2>/dev/null | sed -n 's/.*"count": *\([0-9][0-9]*\).*/\1/p' | head -n 1
}

apply_play_mode() {
	local i="$1"
	local shuf rep
	shuf="$(cfg "ps${i}_shuffle")"
	rep="$(cfg "ps${i}_repeat")"
	case "$shuf" in
		1) curl -s -m 5 -X PUT "$API/api/player/shuffle?state=true" >/dev/null 2>&1 ;;
		0) curl -s -m 5 -X PUT "$API/api/player/shuffle?state=false" >/dev/null 2>&1 ;;
	esac
	case "$rep" in
		all|single|off) curl -s -m 5 -X PUT "$API/api/player/repeat?state=$rep" >/dev/null 2>&1 ;;
	esac
}

schedule_auto_stop() {
	local i="$1"
	local smode smins shh smm stop_ts
	smode="$(cfg "ps${i}_stop_mode")"
	rm -f "$stopfile"
	case "$smode" in
		duration)
			smins="$(cfg "ps${i}_stop_mins")"
			case "$smins" in ''|*[!0-9]*) smins=0 ;; esac
			if [ "$smins" -ge 1 ] && [ "$smins" -le 1440 ]; then
				stop_ts=$(( $(date +%s) + smins * 60 ))
				printf '%s %s\n' "$stop_ts" "$i" > "$stopfile"
				logger -t audiomix "scheduled auto-stop for slot $i in ${smins}m (ts=$stop_ts)"
			fi
			;;
		at_time)
			shh="$(cfg "ps${i}_stop_hour")"
			smm="$(cfg "ps${i}_stop_min")"
			if [ -n "$shh" ] && [ -n "$smm" ]; then
				stop_ts="$(SHH="$shh" SMM="$smm" lua -e '
					local now = os.time()
					local t = os.date("*t", now)
					t.hour = tonumber(os.getenv("SHH")) or 0
					t.min  = tonumber(os.getenv("SMM")) or 0
					t.sec  = 0
					local target = os.time(t)
					if target <= now then target = target + 86400 end
					io.write(tostring(target))
				' 2>/dev/null)"
				if [ -n "$stop_ts" ]; then
					printf '%s %s\n' "$stop_ts" "$i" > "$stopfile"
					logger -t audiomix "scheduled auto-stop for slot $i at ${shh}:${smm} (ts=$stop_ts)"
				fi
			fi
			;;
	esac
}

check_auto_stop() {
	[ -f "$stopfile" ] || return 0
	local stop_ts slot now_ts
	read -r stop_ts slot < "$stopfile" 2>/dev/null || return 0
	case "$stop_ts" in ''|*[!0-9]*) rm -f "$stopfile"; return 0 ;; esac
	now_ts="$(date +%s)"
	if [ "$now_ts" -ge "$stop_ts" ]; then
		rm -f "$stopfile"
		stop_play
		logger -t audiomix "scheduled auto-stop triggered for slot ${slot:-?}"
	fi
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
				local dir_clean="${list%/}"
				local ed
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
	logger -t audiomix "scheduled playback queued=${cnt:-0}: $list"
}

run_slot() {
	local i="$1"
	local list noauto oldauto=""
	list="$(cfg "ps${i}_list")"
	[ -n "$list" ] || return 1
	logger -t audiomix "scheduled playback $i: $list"
	noauto="$(cfg "ps${i}_noautoplay")"
	if [ "$noauto" = "1" ]; then
		oldauto="$(uci -q get owntone.@owntone[0].autoplay)"
		uci set owntone.@owntone[0].autoplay=0 2>/dev/null
		uci commit owntone 2>/dev/null
	fi
	stop_play
	clear_queue
	apply_play_mode "$i"
	play_file "$list"
	schedule_auto_stop "$i"
	if [ "$noauto" = "1" ]; then
		sleep 2
		[ -n "$oldauto" ] && uci set owntone.@owntone[0].autoplay="$oldauto" 2>/dev/null
		uci commit owntone 2>/dev/null
	fi
}

if [ "$1" = "--run-slot" ] && [ -n "$2" ]; then
	run_slot "$2"
	exit 0
fi

if [ "$1" = "--test" ] && [ -n "$2" ]; then
	stop_play
	clear_queue
	play_file "$2"
	exit 0
fi

while :; do
	check_auto_stop
	cur_h=$(date +%H)
	cur_m=$(date +%M)
	now="${cur_h}:${cur_m}"
	mon=$(date +%m | sed 's/^0//')
	dom=$(date +%d | sed 's/^0//')
	dow=$(date +%u)
	for i in 1 2 3 4; do
		en=$(cfg "ps${i}_en")
		[ "$en" = "1" ] || continue

		h=$(cfg "ps${i}_hour")
		m=$(cfg "ps${i}_min")
		t=$(cfg "ps${i}_time")
		if [ -z "$h" ] && [ -z "$m" ] && [ -n "$t" ]; then
			h="${t%%:*}"
			m="${t#*:}"
		fi
		if [ -z "$h" ] && [ -z "$m" ] && [ -z "$t" ]; then
			continue
		fi
		case "$h" in
			''|'*') ;;
			*) [ "$h" = "$cur_h" ] || continue ;;
		esac
		case "$m" in
			''|'*') ;;
			*) [ "$m" = "$cur_m" ] || continue ;;
		esac

		month=$(cfg "ps${i}_month")
		case "$month" in
			''|'*') ;;
			*) case ",$month," in *",$mon,"*) ;; *) continue ;; esac ;;
		esac

		mdays=$(cfg "ps${i}_mdays")
		case "$mdays" in
			''|'*') ;;
			*) case ",$mdays," in *",$dom,"*) ;; *) continue ;; esac ;;
		esac

		days=$(cfg "ps${i}_days")
		case "$days" in
			''|'*') ;;
			*) case ",$days," in *",$dow,"*) ;; *) continue ;; esac ;;
		esac

		marker="$state.$i"
		last=$(cat "$marker" 2>/dev/null)
		[ "$last" = "$(date +%F) $now" ] && continue
		echo "$(date +%F) $now" > "$marker"
		run_slot "$i"
	done
	sleep 10
done
