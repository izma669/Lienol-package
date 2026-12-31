#!/bin/sh
# Scheduled playback runner. Runs in the audiomix/owntone-playsched service.
API=http://127.0.0.1:3689
cfg() { uci -q get "owntone.@owntone[0].$1"; }
state=/var/run/owntone-playstate

stop_play() { curl -s -m 5 -X PUT "$API/api/player/stop" >/dev/null 2>&1; }
clear_queue() { curl -s -m 5 -X PUT "$API/api/queue/clear" >/dev/null 2>&1; }
play_file() {
	local list="$1"
	[ -n "$list" ] || return 1
	case "$list" in
		http://*|https://*)
			curl -s -m 8 -X POST "$API/api/queue/items/add" \
				--data-urlencode "uris=$list" \
				--data-urlencode "play=true" >/dev/null 2>&1
			;;
		*)
			if [ -d "$list" ]; then
				local dir_clean="${list%/}"
				local esc_dir
				esc_dir=$(printf '%s' "$dir_clean" | sed 's/\\/\\\\/g; s/"/\\"/g')
				curl -s -m 8 -X POST "$API/api/queue/items/add" \
					--data-urlencode "expression=path starts with \"$esc_dir/\"" \
					--data-urlencode "play=true" >/dev/null 2>&1
			else
				curl -s -m 8 -X POST "$API/api/queue/items/add" \
					--data-urlencode "uris=file:$list" \
					--data-urlencode "play=true" >/dev/null 2>&1
			fi
			;;
	esac
}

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
		# 避免时、分全空（未设置时间）时误触发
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
