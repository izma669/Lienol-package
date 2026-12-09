module("luci.controller.admin.audiodsp", package.seeall)

local BANDS = {
	"00. 31 Hz", "01. 63 Hz", "02. 125 Hz", "03. 250 Hz", "04. 500 Hz",
	"05. 1 kHz", "06. 2 kHz", "07. 4 kHz", "08. 8 kHz", "09. 16 kHz",
}

local INPUTS = {
	{ id = "owntone",        name = "owntone",      pcm = "owntone_vol",     key = "bypass_owntone", modekey = "mode_owntone", route = "route_owntone" },
	{ id = "shairport-sync", name = "AirPlay2",     pcm = "in_airplay",  key = "bypass_airplay", modekey = "mode_airplay", route = "route_airplay" },
	{ id = "gmediarender",   name = "GMediaRender", pcm = "in_gmrender", key = "bypass_gmrender", modekey = "mode_gmrender", route = "route_gmrender" },
}

local ASCONF = "/etc/asound.conf"

local function cfg_get(opt, def)
	local uci = require("luci.model.uci").cursor()
	local v = uci:get("audioeq", "@audioeq[0]", opt)
	if v == nil or v == "" then return def end
	return v
end

local function cfg_set(opt, val)
	if not opt or val == nil then return end
	local uci = require("luci.model.uci").cursor()
	if uci:get("audioeq", "@audioeq[0]") == nil then
		uci:section("audioeq", "audioeq", "config", { card = "Headset" })
	end
	uci:set("audioeq", "@audioeq[0]", opt, tostring(val))
	uci:commit("audioeq")
end

local function input_mode(name, opt)
	local m = cfg_get("mode_" .. name, "")
	if m == "dsp" or m == "bypass" or m == "off" then return m end
	return cfg_get(opt, "0") == "1" and "bypass" or "dsp"
end

local function flags()
	return {
		bypass_owntone = cfg_get("bypass_owntone", "0") == "1",
		bypass_airplay = cfg_get("bypass_airplay", "0") == "1",
		bypass_gmrender = cfg_get("bypass_gmrender", "0") == "1",
		mode_owntone = input_mode("owntone", "bypass_owntone"),
		mode_airplay = input_mode("airplay", "bypass_airplay"),
		mode_gmrender = input_mode("gmrender", "bypass_gmrender"),
		copy_out = cfg_get("copy_out", "0") == "1",
	}
end

local function asound_template(card, f)
	local rate = tonumber(cfg_get("samplerate", "44100")) or 44100
	local fmt = cfg_get("format", "S16_LE")
	if fmt ~= "S32_LE" then fmt = "S16_LE" end

	local out = string.format([[defaults.pcm.dmix.rate %d
defaults.pcm.dmix.format @FMT@

pcm.!default {
    type plug
    slave.pcm "camilla_in"
}

pcm.camilla_in {
    type plug
    slave.pcm "dloop"
}

pcm.dloop {
    type dmix
    ipc_key 2048
    ipc_perm 0666
    slave {
        pcm "hw:Loopback,0,0"
        rate %d
        format @FMT@
        period_size 1024
        buffer_size 8192
    }
    bindings { 0 0 1 1 }
}

pcm.null {
    type null
}

pcm.owntone_vol {
    type softvol
    slave.pcm "in_owntone"
    control {
        name "owntone_vol"
        card %s
    }
}
pcm.in_owntone {
    type plug
    slave.pcm "camilla_in"
}

pcm.in_airplay {
    type plug
    slave.pcm "camilla_in"
}

pcm.in_gmrender {
    type plug
    slave.pcm "camilla_in"
}

ctl.!default {
    type hw
    card %s
}
]], rate, rate, card, card)
	local outdecl
	if f.copy_out then
		outdecl = string.format([[pcm.camilla_out {
    type plug
    slave.pcm "camilla_copy"
}

pcm.camilla_copy {
    type plug
    slave {
        pcm {
            type multi
            slaves.a.pcm "hw:%s,0"
            slaves.b.pcm "hw:Loopback,1,0"
            slaves.a.channels 2
            slaves.b.channels 2
            bindings.0.slave a
            bindings.0.channel 0
            bindings.1.slave a
            bindings.1.channel 1
            bindings.2.slave b
            bindings.2.channel 0
            bindings.3.slave b
            bindings.3.channel 1
        }
        rate 48000
        format S16_LE
    }
}

]], card)
	else
		outdecl = string.format([[pcm.camilla_out {
    type plug
    slave {
        pcm "hw:%s,0"
        rate 48000
        format S16_LE
    }
}

]], card)
	end
	out = out:gsub("pcm%.null", outdecl .. "pcm.null", 1)
	return (out:gsub("@FMT@", fmt))
end

local YAML_FILE = "/etc/camilladsp.yml"
local EQ_FREQS = { 31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 }
local PRESET_FILE = "/etc/audiodsp_presets.json"

local function presets_load()
	local fs = require "nixio.fs"
	local jsonc = require "luci.jsonc"
	local d = jsonc.parse(fs.readfile(PRESET_FILE) or "") or {}
	local out = {}
	for i = 1, 5 do
		local x = type(d) == "table" and d[i] or nil
		if type(x) ~= "table" then x = {} end
		x.name = x.name or ("预设" .. i)
		x.b = type(x.b) == "table" and x.b or {}
		x.t = type(x.t) == "table" and x.t or {}
		out[i] = x
	end
	return out
end

local function presets_save(p)
	local fs = require "nixio.fs"
	local jsonc = require "luci.jsonc"
	fs.writefile(PRESET_FILE, jsonc.stringify(p) or "[]")
end

function action_presets()
	luci.http.prepare_content("application/json")
	luci.http.write_json({ presets = presets_load() })
end

function action_preset()
	local slot = tonumber(luci.http.formvalue("slot")) or 1
	if slot < 1 or slot > 5 then slot = 1 end
	local op = luci.http.formvalue("op") or ""
	local p = presets_load()
	if op == "save" then
		p[slot].name = luci.http.formvalue("name") or p[slot].name
		p[slot].b = {}
		p[slot].t = {}
		for i = 0, 9 do p[slot].b[i + 1] = tonumber(luci.http.formvalue("b" .. i)) or 50 end
		for i = 0, 2 do p[slot].t[i + 1] = tonumber(luci.http.formvalue("t" .. i)) or 50 end
		presets_save(p)
	elseif op == "rename" then
		p[slot].name = luci.http.formvalue("name") or p[slot].name
		presets_save(p)
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, preset = p[slot], presets = p })
end


local function yaml_write(card)
	local fs = require "nixio.fs"
	local fmt = cfg_get("format", "S16_LE")
	if fmt ~= "S32_LE" then fmt = "S16_LE" end
	local out = {}
	local function add(l) out[#out + 1] = l end
	add("devices:")
	add(string.format("  samplerate: %d", tonumber(cfg_get("samplerate", "44100")) or 44100))
	add("  chunksize: 1024")
	add("  capture:")
	add("    type: Alsa")
	add("    channels: 2")
	add('    device: "hw:Loopback,1,0"')
	add("    format: " .. fmt)
	add("  playback:")
	add("    type: Alsa")
	add("    channels: 2")
	add('    device: "camilla_out"')
	add("    format: " .. fmt)
	add("")
	add("filters:")
	for i = 1, 10 do
		local v = tonumber(cfg_get("eq_b" .. (i - 1), "50")) or 50
		local gain = (v - 50) * 0.24
		add(string.format("  eq%d:", i - 1))
		add("    type: Biquad")
		add(string.format("    parameters: {type: Peaking, freq: %d, gain: %.2f, q: 1.4}", EQ_FREQS[i], gain))
	end
	local bass = ((tonumber(cfg_get("bass", "50")) or 50) - 50) * 0.24
	local treble = ((tonumber(cfg_get("treble", "50")) or 50) - 50) * 0.24
	local pregain = ((tonumber(cfg_get("gain", "50")) or 50) - 50) * 0.24
	local sp = tonumber(cfg_get("space", "60")) or 60
	if sp < 0 then sp = 0 end
	if sp > 100 then sp = 100 end
	local sp_gain = -30 + 27 * math.sqrt(sp / 100)
	add(string.format("  bass: {type: Biquad, parameters: {type: Lowshelf, freq: 100, gain: %.2f, q: 0.7}}", bass))
	add(string.format("  treble: {type: Biquad, parameters: {type: Highshelf, freq: 8000, gain: %.2f, q: 0.7}}", treble))
	add(string.format("  pregain: {type: Gain, parameters: {gain: %.2f}}", pregain))
	local bal = tonumber(cfg_get("balance", "50")) or 50
	local bal_l, bal_r = 0, 0
	local off = bal - 50
	if off ~= 0 then
		local att = -40 * (math.abs(off) / 50) ^ 2
		if off > 0 then
			bal_l = att
		else
			bal_r = att
		end
	end
	add(string.format("  bal_l: {type: Gain, parameters: {gain: %.2f}}", bal_l))
	add(string.format("  bal_r: {type: Gain, parameters: {gain: %.2f}}", bal_r))
	local cf = tonumber(cfg_get("crossfeed", "0")) or 0
	local cf_gain = -28 + cf * 0.26
	local wd = tonumber(cfg_get("wide", "0")) or 0
	local wd_own = wd * 0.030
	local wd_other = -9.5 - (100 - wd) * 0.28
	local fx = cfg_get("effect", "off")
	local fx_filter = nil
	if fx == "bass" then
		add("  fx_bass: {type: Biquad, parameters: {type: Lowshelf, freq: 90, gain: 6.00, q: 0.7}}")
		fx_filter = "fx_bass"
	elseif fx == "vocal" then
		add("  fx_vocal: {type: Biquad, parameters: {type: Peaking, freq: 2500, gain: 4.00, q: 1.0}}")
		fx_filter = "fx_vocal"
	elseif fx == "night" then
		add("  fx_night: {type: Loudness, parameters: {reference_level: -25, high_boost: 8, low_boost: 10}}")
		fx_filter = "fx_night"
	elseif fx == "surround" then
		add("  fx_delay: {type: Delay, parameters: {delay: 16, unit: ms, subsample: false}}")
	elseif fx == "space" then
		add("  space_delay: {type: Delay, parameters: {delay: 120, unit: ms, subsample: false}}")
		add("  space_lp: {type: Biquad, parameters: {type: Lowpass, freq: 4000, q: 0.7}}")
		add(string.format("  space_gain: {type: Gain, parameters: {gain: %.2f}}", sp_gain))
	end
	add("")
	add("mixers:")
	add("  stereo:")
	add("    channels:")
	add("      in: 2")
	add("      out: 2")
	add("    mapping:")
	add("      - dest: 0")
	add("        sources:")
	add("          - channel: 0")
	if fx == "wide" then
		add(string.format("            gain: %.2f", wd_own))
	else
		add("            gain: 0")
	end
	add("            inverted: false")
	if fx == "crossfeed" or fx == "surround" then
		add("          - channel: 1")
		add(string.format("            gain: %.2f", cf_gain))
		add("            inverted: false")
	elseif fx == "wide" then
		add("          - channel: 1")
		add(string.format("            gain: %.2f", wd_other))
		add("            inverted: true")
	end
	add("      - dest: 1")
	add("        sources:")
	add("          - channel: 1")
	if fx == "wide" then
		add(string.format("            gain: %.2f", wd_own))
	else
		add("            gain: 0")
	end
	add("            inverted: false")
	if fx == "crossfeed" or fx == "surround" then
		add("          - channel: 0")
		add(string.format("            gain: %.2f", cf_gain))
		add("            inverted: false")
	elseif fx == "wide" then
		add("          - channel: 0")
		add(string.format("            gain: %.2f", wd_other))
		add("            inverted: true")
	end
	add("")
	add("  space_split:")
	add("    channels:")
	add("      in: 2")
	add("      out: 4")
	add("    mapping:")
	for i = 0, 3 do
		add("      - dest: " .. i)
		add("        sources:")
		add("          - channel: " .. (i % 2))
		add("            gain: 0")
		add("            inverted: false")
	end
	add("  space_merge:")
	add("    channels:")
	add("      in: 4")
	add("      out: 2")
	add("    mapping:")
	for i = 0, 1 do
		add("      - dest: " .. i)
		add("        sources:")
		add("          - channel: " .. i)
		add("            gain: 0")
		add("            inverted: false")
		add("          - channel: " .. (i + 2))
		add("            gain: 0")
		add("            inverted: false")
	end
	add("")
	add("pipeline:")
	add("  - type: Mixer")
	add("    name: stereo")
	add("  - type: Filter")
	add("    channels: [0, 1]")
	add("    names: [eq0, eq1, eq2, eq3, eq4, eq5, eq6, eq7, eq8, eq9]")
	if cfg_get("eq_enabled", "1") == "0" then
		add("    bypassed: true")
	end
	add("  - type: Filter")
	add("    channels: [0, 1]")
	add("    names: [bass, treble, pregain]")
	add("  - type: Filter")
	add("    channels: [0]")
	add("    names: [bal_l]")
	add("  - type: Filter")
	add("    channels: [1]")
	add("    names: [bal_r]")
	if fx == "space" then
		add("  - type: Mixer")
		add("    name: space_split")
		add("  - type: Filter")
		add("    channels: [2, 3]")
		add("    names: [space_delay, space_lp, space_gain]")
		add("  - type: Mixer")
		add("    name: space_merge")
	end
	if fx_filter then
		add("  - type: Filter")
		add("    channels: [0, 1]")
		add("    names: [" .. fx_filter .. "]")
	end
	if fx == "surround" then
		add("  - type: Filter")
		add("    channels: [1]")
		add("    names: [fx_delay]")
	end
	fs.writefile(YAML_FILE, table.concat(out, "\n") .. "\n")
end

local function regenerate()
	local fs = require "nixio.fs"
	local card = cfg_get("card", "Headset")
	fs.writefile(ASCONF, asound_template(card, flags()))
	return card
end

local function current_card()
	local fs = require "nixio.fs"
	local c = cfg_get("card", "")
	if c ~= "" and c ~= "Loopback" and c ~= "Headset" then return c end
	local txt = fs.readfile(ASCONF) or ""
	for name in txt:gmatch('pcm%s+"hw:([^,]+),') do
		if name ~= "Loopback" then c = name; break end
	end
	if c == "" or c == "Loopback" or c == "Headset" then
		local cards = fs.readfile("/proc/asound/cards") or ""
		for name in cards:gmatch("%d+%s+%[([^%]]+)%]") do
			name = name:gsub("%s+$", "")
			if name ~= "Loopback" then c = name; break end
		end
	end
	if c == "" then c = "audio" end
	cfg_set("card", c)
	return c
end

local function card_caps(card)
	local fs = require "nixio.fs"
	local caps = { rates = {}, formats = {}, channels = {} }
	if not card or card == "" then return caps end
	local cards = fs.readfile("/proc/asound/cards") or ""
	local num = nil
	for n, name in cards:gmatch("(%d+)%s+%[([^%]]+)%]") do
		name = name:gsub("%s+$", "")
		if name == card then num = n; break end
	end
	if not num then return caps end
	local txt = fs.readfile("/proc/asound/card" .. num .. "/stream0") or ""
	local seen_r, seen_f, seen_c = {}, {}, {}
	for line in txt:gmatch("[^\n]+") do
		local r = line:match("Rates:%s*(.+)$")
		if r then
			for v in r:gmatch("%d+") do
				local n = tonumber(v)
				if n and not seen_r[n] then seen_r[n] = true; caps.rates[#caps.rates + 1] = n end
			end
		end
		local fm = line:match("Format:%s*(%S+)")
		if fm and not seen_f[fm] then seen_f[fm] = true; caps.formats[#caps.formats + 1] = fm end
		local ch = line:match("Channels:%s*(%d+)")
		if ch then
			local n = tonumber(ch)
			if n and not seen_c[n] then seen_c[n] = true; caps.channels[#caps.channels + 1] = n end
		end
	end
	table.sort(caps.rates)
	table.sort(caps.channels)
	return caps
end
local function service_state(id)
	local sys = require "luci.sys"
	local running = sys.call("pidof " .. id .. " >/dev/null 2>&1") == 0
	return { running = running }
end

function action_inputs()
	local sys = require "luci.sys"
	local cards = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
	local lbnum = nil
	for n, name in cards:gmatch("(%d+)%s+%[([^%]]+)%]") do
		if name:gsub("%s+$", "") == "Loopback" then lbnum = n end
	end
	local inputs = {}
	for _, it in ipairs(INPUTS) do
		local st = service_state(it.id)
		inputs[#inputs + 1] = {
			id = it.id, name = it.name, pcm = it.pcm,
			running = st.running,
			bypass = cfg_get(it.key, "0") == "1",
		}
	end
	local clients = {}
	if lbnum then
		local pcmpath = "/dev/snd/pcmC" .. lbnum .. "D0p"
		local cl = sys.exec("for p in /proc/[0-9]*; do for f in \"$p\"/fd/*; do t=$(readlink \"$f\" 2>/dev/null); [ \"$t\" = \"" .. pcmpath .. "\" ] && echo \"${p##*/} $(cat \"$p/comm\" 2>/dev/null)\"; done; done") or ""
		local seen = {}
		for cpid, cname in cl:gmatch("(%d+)%s+([^\n]+)") do
			if not seen[cpid] then
				seen[cpid] = true
				clients[#clients + 1] = { pid = tonumber(cpid), name = cname:gsub("%s+$", "") }
			end
		end
	end
	local rate = tonumber(cfg_get("samplerate", "44100")) or 44100
	local fmt = cfg_get("format", "S16_LE")
	local state = "closed"
	if lbnum then
		local st = sys.exec("cat /proc/asound/card" .. lbnum .. "/pcm0p/sub0/status 2>/dev/null") or ""
		state = st:match("state:%s*(%S+)") or "closed"
	end
	local mix = {
		device = "dloop", rate = rate, format = fmt, channels = 2,
		buffer = 8192, latency_ms = math.floor(8192 / rate * 1000),
		state = state, clients = clients,
	}
	luci.http.prepare_content("application/json")
	luci.http.write_json({ inputs = inputs, clients = clients, mix = mix })
end

function action_status()
	local sys = require "luci.sys"
	local cards = {}
	local txt = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
	for num, name in txt:gmatch("(%d+)%s+%[([^%]]+)%]") do
		name = name:gsub("%s+$", "")
		if name ~= "Loopback" then
			cards[#cards + 1] = { num = tonumber(num), name = name }
		end
	end

	local card = current_card() or ""
	local f = flags()
	local inputs = {}
	for _, it in ipairs(INPUTS) do
		local st = service_state(it.id)
		inputs[#inputs + 1] = {
			id = it.id, name = it.name, pcm = it.pcm,
			route = it.route, bypass = f[it.key], running = st.running,
			mode = f[it.modekey] or "dsp",
		}
	end

	local control, volume = "", 0
	if card ~= "" then
		local sc = sys.exec("amixer -c " .. card .. " scontrols 2>/dev/null") or ""
		local names = {}
		for n in sc:gmatch("'([^']+)'") do names[#names + 1] = n end
		local function pick(pat)
			for _, n in ipairs(names) do
				if n:lower():find(pat, 1, true) then return n end
			end
		end
		control = pick("playback vol") or pick("volume") or pick("headphone")
			or pick("master") or pick("pcm")
		if not control then
			for _, n in ipairs(names) do
				if not n:lower():find("switch", 1, true) and not n:lower():find("swi", 1, true) then
					control = n
					break
				end
			end
		end
		control = control or ""
		if control ~= "" then
			local v = sys.exec("amixer -c " .. card .. " sget '" .. control .. "' 2>/dev/null") or ""
			volume = tonumber(v:match("%[(%d+)%%%]")) or 0
		end
	end

	local bands = {}
	for i = 1, 10 do
		bands[i] = tonumber(cfg_get("eq_b" .. (i - 1), "50")) or 50
	end

	local fs = require "nixio.fs"
	local mix = {
		device = "dloop",
		channels = 2,
		rate = tonumber(cfg_get("samplerate", "44100")) or 44100,
		format = cfg_get("format", "S16_LE"),
		period = 1024,
		buffer = 8192,
	}
	mix.latency_ms = math.floor(mix.buffer / mix.rate * 1000)
	local lbnum = nil
	for n, name in (sys.exec("cat /proc/asound/cards 2>/dev/null") or ""):gmatch("(%d+)%s+%[([^%]]+)%]") do
		name = name:gsub("%s+$", "")
		if name == "Loopback" then lbnum = n end
	end
	if lbnum then
		local st = sys.exec("cat /proc/asound/card" .. lbnum .. "/pcm0p/sub0/status 2>/dev/null") or ""
		mix.state = st:match("state:%s*(%S+)") or "closed"
		mix.clients = {}
		local pcmpath = "/dev/snd/pcmC" .. lbnum .. "D0p"
		local cl = sys.exec("for p in /proc/[0-9]*; do for f in \"$p\"/fd/*; do t=$(readlink \"$f\" 2>/dev/null); [ \"$t\" = \"" .. pcmpath .. "\" ] && echo \"${p##*/} $(cat \"$p/comm\" 2>/dev/null)\"; done; done") or ""
		local seen = {}
		for cpid, cname in cl:gmatch("(%d+)%s+([^\n]+)") do
			if not seen[cpid] then
				seen[cpid] = true
				cname = cname:gsub("%s+$", "")
				mix.clients[#mix.clients + 1] = { pid = tonumber(cpid), name = cname }
			end
		end
		if #mix.clients > 0 then
			mix.owner = mix.clients[1].name .. " (" .. mix.clients[1].pid .. ")"
		end
		local pid = st:match("owner_pid%s*:%s*(%d+)")
		if pid and pid ~= "0" then
			local tg = sys.exec("grep -m1 '^Tgid:' /proc/" .. pid .. "/status 2>/dev/null") or ""
			tg = tg:match("(%d+)")
			local opid = tg or pid
			local cmd = sys.exec("tr '\\0' ' ' < /proc/" .. opid .. "/cmdline 2>/dev/null") or ""
			cmd = cmd:gsub("%s+$", "")
			local first = cmd:match("^(%S+)") or ""
			if first ~= "" then
				mix.owner = (first:match("([^/]+)$") or first) .. " (" .. pid .. ")"
			else
				local comm = sys.exec("cat /proc/" .. pid .. "/comm 2>/dev/null") or ""
				comm = comm:gsub("%s+$", "")
				if comm ~= "" then mix.owner = comm .. " (" .. pid .. ")" end
			end
		end
	end
	local eq = fs.access("/usr/bin/camilladsp") and fs.access(YAML_FILE)
	local eq_ready = sys.call("pidof camilladsp >/dev/null 2>&1") == 0

	luci.http.prepare_content("application/json")
	luci.http.write_json({
		eq = eq and true or false, eq_ready = eq_ready,
		cards = cards, card = card, control = control, volume = volume,
		inputs = inputs, bands = bands, caps = card_caps(card),
		tone = { bass = tonumber(cfg_get("bass", "50")) or 50, treble = tonumber(cfg_get("treble", "50")) or 50, balance = tonumber(cfg_get("balance", "50")) or 50, crossfeed = tonumber(cfg_get("crossfeed", "0")) or 0, wide = tonumber(cfg_get("wide", "0")) or 0,
			gain = tonumber(cfg_get("gain", "50")) or 50, space = tonumber(cfg_get("space", "60")) or 60 },
		eq_enabled = (cfg_get("eq_enabled", "1") ~= "0"),
		effect = cfg_get("effect", "off"),
		samplerate = tonumber(cfg_get("samplerate", "44100")) or 44100,
		copy_out = (cfg_get("copy_out", "0") == "1"),
		format = cfg_get("format", "S16_LE"),
		mix = mix,
		presets = presets_load(),
	})
end

function action_apply()
	local sys = require "luci.sys"
	cfg_set("eq_enabled", luci.http.formvalue("eq_on") == "1" and "1" or "0")
	local fx = luci.http.formvalue("fx")
	if fx and fx ~= "" then
		local allowed = { off = true, crossfeed = true, wide = true, bass = true, vocal = true, night = true, surround = true, space = true }
		if allowed[fx] then cfg_set("effect", fx) end
	end
	local vals = {}
	for i = 0, 9 do
		local v = tonumber(luci.http.formvalue("b" .. i))
		if not v or v < 0 or v > 100 then v = 50 end
		vals[i] = math.floor(v)
		cfg_set("eq_b" .. i, tostring(vals[i]))
	end
	for i, key in ipairs({ "bass", "treble", "gain", "balance", "crossfeed", "wide", "space" }) do
		local v = tonumber(luci.http.formvalue("t" .. (i - 1)))
		if not v then v = 50 end
		v = math.max(0, math.min(100, v))
		cfg_set(key, tostring(math.floor(v)))
	end
	yaml_write(current_card() or "")
	sys.call("kill -HUP $(pidof camilladsp) >/dev/null 2>&1")
	local rb = {}
	for i = 0, 9 do rb[i + 1] = vals[i] end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, bands = rb })
end

function action_mode()
	local sys = require "luci.sys"
	local id = luci.http.formvalue("id") or ""
	local mode = luci.http.formvalue("mode") or ""
	local found = nil
	for _, it in ipairs(INPUTS) do
		if it.id == id then found = it end
	end
	if not found or (mode ~= "dsp" and mode ~= "bypass") then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "bad request" })
		return
	end
	cfg_set(found.modekey, mode)
	cfg_set(found.key, mode == "bypass" and "1" or "0")
	regenerate()
	sys.call("/etc/init.d/" .. id .. " restart >/dev/null 2>&1")
	sys.call("sleep 1")
	local st = service_state(id)
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, running = st.running, mode = mode })
end

function action_input()
	local sys = require "luci.sys"
	local id = luci.http.formvalue("id") or ""
	local on = luci.http.formvalue("on") == "1"
	local found = nil
	for _, it in ipairs(INPUTS) do
		if it.id == id then found = it end
	end
	if not found then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "unknown input" })
		return
	end
	if on then
		sys.call("/etc/init.d/" .. id .. " start >/dev/null 2>&1")
	else
		sys.call("/etc/init.d/" .. id .. " stop >/dev/null 2>&1")
	end
	sys.call("sleep 1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, running = service_state(id).running })
end

function action_route()
	local sys = require "luci.sys"
	local id = luci.http.formvalue("id") or ""
	local bypass = luci.http.formvalue("bypass") == "1"
	local found = nil
	for _, it in ipairs(INPUTS) do
		if it.id == id then found = it end
	end
	if not found then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "unknown input" })
		return
	end
	cfg_set(found.key, bypass and "1" or "0")
	cfg_set(found.modekey, bypass and "bypass" or "dsp")
	regenerate()
	sys.call("/etc/init.d/" .. id .. " restart >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, bypass = bypass })
end

function action_output_signal()
	local fs = require "nixio.fs"
	local card = current_card() or ""
	local cards = fs.readfile("/proc/asound/cards") or ""
	local num = nil
	for n, name in cards:gmatch("(%d+)%s+%[([^%]]+)%]") do
		if name:gsub("%s+$", "") == card then num = n; break end
	end
	local res = { ok = true, card = card, state = "closed" }
	if num then
		local txt = fs.readfile("/proc/asound/card" .. num .. "/pcm0p/sub0/hw_params") or ""
		if txt:match("closed") then
			res.state = "closed"
		else
			res.state = "open"
			res.format = txt:match("format:%s*(%S+)") or ""
			res.channels = tonumber(txt:match("channels:%s*(%d+)")) or 0
			res.rate = tonumber(txt:match("rate:%s*(%d+)")) or 0
		end
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(res)
end

function action_card()
	local sys = require "luci.sys"
	local name = luci.http.formvalue("name") or ""
	if name == "" or name == "Loopback" then
		local txt = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
		local found = nil
		for cname in txt:gmatch("%d+%s+%[([^%]]+)%]") do
			cname = cname:gsub("%s+$", "")
			if cname ~= "Loopback" then found = cname; break end
		end
		name = found or ""
	end
	if name == "" then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "no sound card" })
		return
	end
	local rate = tonumber(luci.http.formvalue("rate")) or 44100
	if rate < 8000 or rate > 192000 then rate = 48000 end
	local copy = luci.http.formvalue("copy") == "1"
	cfg_set("samplerate", tostring(rate))
	cfg_set("copy_out", copy and "1" or "0")
	cfg_set("card", name)
	regenerate()
	yaml_write(name)
	sys.exec("aplay -D owntone_vol /dev/zero -d 1 >/dev/null 2>&1")
	sys.exec("/etc/init.d/camilladsp restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/owntone restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/shairport-sync restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/gmediarender restart >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, card = name, samplerate = rate })
end

function action_usb_audio()
	local sys = require "luci.sys"
	local out = sys.exec("sh /usr/bin/usb-audio-refresh.sh -r 2>&1") or ""
	local pcm = sys.exec("cat /proc/asound/pcm 2>/dev/null") or ""
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = (#pcm > 0), output = out })
end

function action_effect()
	local sys = require "luci.sys"
	local fx = luci.http.formvalue("fx") or "off"
	local allowed = { off = true, crossfeed = true, wide = true, bass = true, vocal = true, night = true, surround = true, space = true }
	if not allowed[fx] then fx = "off" end
	cfg_set("effect", fx)
	yaml_write(current_card() or "")
	sys.call("kill -HUP $(pidof camilladsp) >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, effect = fx })
end

function action_audio()
	local sys = require "luci.sys"
	local rate = tonumber(luci.http.formvalue("rate")) or 44100
	if rate < 8000 or rate > 384000 then rate = 44100 end
	local fmt = luci.http.formvalue("format") or "S16_LE"
	if fmt ~= "S32_LE" then fmt = "S16_LE" end
	cfg_set("samplerate", tostring(rate))
	cfg_set("format", fmt)
	regenerate()
	yaml_write(current_card() or "")
	sys.exec("aplay -D owntone_vol /dev/zero -d 1 >/dev/null 2>&1")
	sys.exec("/etc/init.d/camilladsp restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/owntone restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/shairport-sync restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/gmediarender restart >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, samplerate = rate, format = fmt })
end

function action_volume()
	local sys = require "luci.sys"
	local card = luci.http.formvalue("card") or ""
	local control = luci.http.formvalue("control") or "Headphone"
	local v = tonumber(luci.http.formvalue("value"))
	if card ~= "" and v and v >= 0 and v <= 100 then
		sys.call("amixer -q -c " .. card .. " sset '" .. control .. "' " .. math.floor(v) .. "% 2>/dev/null")
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true })
end

function index()
	entry({"admin", "services", "audiodsp"}, template("audiodsp/dsp"), "音频处理", 92).dependent = false
	entry({"admin", "services", "audiodsp", "status"}, call("action_status")).leaf = true
	entry({"admin", "services", "audiodsp", "inputs"}, call("action_inputs")).leaf = true
	entry({"admin", "services", "audiodsp", "apply"}, call("action_apply")).leaf = true
	entry({"admin", "services", "audiodsp", "presets"}, call("action_presets")).leaf = true
	entry({"admin", "services", "audiodsp", "preset"}, call("action_preset")).leaf = true
	entry({"admin", "services", "audiodsp", "input"}, call("action_input")).leaf = true
	entry({"admin", "services", "audiodsp", "mode"}, call("action_mode")).leaf = true
	entry({"admin", "services", "audiodsp", "route"}, call("action_route")).leaf = true
	entry({"admin", "services", "audiodsp", "card"}, call("action_card")).leaf = true
	entry({"admin", "services", "audiodsp", "output_signal"}, call("action_output_signal")).leaf = true
	entry({"admin", "services", "audiodsp", "volume"}, call("action_volume")).leaf = true
	entry({"admin", "services", "audiodsp", "audio"}, call("action_audio")).leaf = true
	entry({"admin", "services", "audiodsp", "usb"}, call("action_usb_audio")).leaf = true
	entry({"admin", "services", "audiodsp", "effect"}, call("action_effect")).leaf = true
end
