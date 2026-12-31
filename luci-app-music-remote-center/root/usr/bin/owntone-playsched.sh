#!/bin/sh
# Scheduled playback runner for OwnTone (supports audio file, directory, M3U/M3U8, and HTTP/HTTPS URL).
API=http://127.0.0.1:3689
cfg() { uci -q get "owntone.@owntone[0].$1"; }
state=/var/run/owntone-playstate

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

play_file() {
	local list="$1"
	[ -n "$list" ] || return 1
	local resp=""
	case "$list" in
		http://*|https://*)
			resp="$(add_by_uri "$list")"
			;;
		*.m3u|*.m3u8|*.M3U|*.M3U8|*.pls|*.PLS)
			local pl_uri
			pl_uri="$(find_playlist_uri "$list")"
			if [ -n "$pl_uri" ]; then
				resp="$(add_by_uri "$pl_uri")"
			elif [ -f "$list" ]; then
				# Fallback: playlist file not indexed in OwnTone DB, parse entries directly
				local pdir
				pdir="$(dirname "$list")"
				while IFS= read -r line || [ -n "$line" ]; do
					line="$(printf '%s' "$line" | tr -d '\r')"
					case "$line" in
						''|'#'*) continue ;;
						http://*|https://*)
							add_by_uri "$line" >/dev/null
							;;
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
				resp="$(add_by_expr "path starts with \"$ed/\"")"
			else
				local ef
				ef="$(owntone_expr_escape "$list")"
				resp="$(add_by_expr "path is \"$ef\"")"
			fi
			;;
	esac

	start_play
	local cnt
	cnt="$(queue_count)"
	logger -t audiomix "scheduled playback queued=${cnt:-0}: $list"
}

if [ "$1" = "--test" ] && [ -n "$2" ]; then
	stop_play
	clear_queue
	play_file "$2"
	exit 0
fi

while :; do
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
		list=$(cfg "ps${i}_list")
		[ -n "$list" ] || continue
		logger -t audiomix "scheduled playback $i: $list"
		noauto=$(cfg "ps${i}_noautoplay")
		oldauto=""
		if [ "$noauto" = "1" ]; then
			oldauto=$(uci -q get owntone.@owntone[0].autoplay)
			uci set owntone.@owntone[0].autoplay=0 2>/dev/null
			uci commit owntone 2>/dev/null
		fi
		stop_play
		clear_queue
		play_file "$list"
		if [ "$noauto" = "1" ]; then
			sleep 2
			[ -n "$oldauto" ] && uci set owntone.@owntone[0].autoplay="$oldauto" 2>/dev/null
			uci commit owntone 2>/dev/null
		fi
	done
	sleep 20
done
