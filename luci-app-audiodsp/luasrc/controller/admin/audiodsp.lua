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
	local uci = require("luci.model.uci").cursor()
	if uci:get("audioeq", "@audioeq[0]") == nil then
		uci:section("audioeq", "audioeq", "config", { card = "Headset" })
	end
	uci:set("audioeq", "@audioeq[0]", opt, val)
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
		fx_chorus = cfg_get("fx_chorus", "0") == "1",
		fx_compress = cfg_get("fx_compress", "0") == "1",
		fx_reverb = cfg_get("fx_reverb", "0") == "1",
		fx_wider = cfg_get("fx_wider", "0") == "1",
	}
end

local function asound_template(card, f)
	local function route(mode)
		if mode == "off" then return "null" end
		return (mode == "bypass") and "dmixer" or "eq"
	end

	return string.format([[defaults.pcm.dmix.rate 44100
defaults.pcm.dmix.format S16_LE

pcm.!default {
    type plug
    slave.pcm "eq"
}

pcm.eq {
    type equal
    controls "/etc/alsaequal.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Eq10"
    slave.pcm "fx_chorus"
}

# 效果器常驻链路，开关只改下面的 mixer 参数，不重写配置、不重启
pcm.fx_chorus {
    type equal
    controls "/etc/alsaequal_chorus.bin"
    library "/usr/lib/ladspa/caps.so"
    module "ChorusI"
    slave.pcm "fx_compress"
}

pcm.fx_compress {
    type equal
    controls "/etc/alsaequal_compress.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Compress"
    slave.pcm "fx_reverb"
}

pcm.fx_reverb {
    type equal
    controls "/etc/alsaequal_reverb.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Scape"
    slave.pcm "fx_wider"
}

pcm.fx_wider {
    type equal
    controls "/etc/alsaequal_wider.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Wider"
    slave.pcm "eqout"
}

pcm.eqout {
    type plug
    slave.pcm "dmixer"
}

pcm.null {
    type null
}

# owntone（保留 owntone_vol 音量）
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
    slave.pcm "%s"
}

# AirPlay2
pcm.in_airplay {
    type plug
    slave.pcm "%s"
}

# GMediaRender
pcm.in_gmrender {
    type plug
    slave.pcm "%s"
}

pcm.dmixer {
    type dmix
    ipc_key 1024
    ipc_perm 0666
    slave {
        pcm "hw:%s,0"
        period_time 0
        period_size 1024
        buffer_size 8192
        rate 44100
        format S16_LE
    }
    bindings { 0 0 1 1 }
}

ctl.dmixer {
    type hw
    card %s
}

ctl.!default {
    type hw
    card %s
}

ctl.equal {
    type equal
    controls "/etc/alsaequal.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Eq10"
}

ctl.fx_chorus {
    type equal
    controls "/etc/alsaequal_chorus.bin"
    library "/usr/lib/ladspa/caps.so"
    module "ChorusI"
}

ctl.fx_compress {
    type equal
    controls "/etc/alsaequal_compress.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Compress"
}

ctl.fx_reverb {
    type equal
    controls "/etc/alsaequal_reverb.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Scape"
}

ctl.fx_wider {
    type equal
    controls "/etc/alsaequal_wider.bin"
    library "/usr/lib/ladspa/caps.so"
    module "Wider"
}
]], card, route(f.mode_owntone), route(f.mode_airplay), route(f.mode_gmrender),
   card, card, card)
end

local function regenerate()
	local fs = require "nixio.fs"
	local card = cfg_get("card", "Headset")
	fs.writefile(ASCONF, asound_template(card, flags()))
	return card
end

local function current_card()
	local fs = require "nixio.fs"
	local txt = fs.readfile(ASCONF) or ""
	local c = txt:match('pcm%s+"hw:([^,]+),')
	if c then cfg_set("card", c) end
	return c
end

local function service_state(id)
	local sys = require "luci.sys"
	local running = sys.call("pidof " .. id .. " >/dev/null 2>&1") == 0
	return { running = running }
end

function action_status()
	local sys = require "luci.sys"
	local cards = {}
	local txt = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
	for num, name in txt:gmatch("(%d+)%s+%[([^%]]+)%]") do
		cards[#cards + 1] = { num = tonumber(num), name = name:gsub("%s+$", "") }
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
		for _, c in ipairs({ "Headphone", "Master", "PCM" }) do
			if sc:find("'" .. c .. "'", 1, true) then
				control = c
				break
			end
		end
		if control == "" then control = sc:match("'([^']+)'") or "" end
		if control ~= "" then
			local v = sys.exec("amixer -c " .. card .. " sget '" .. control .. "' 2>/dev/null") or ""
			volume = tonumber(v:match("%[(%d+)%%%]")) or 0
		end
	end

	local bands = {}
	for i, name in ipairs(BANDS) do
		local v = 50
		local out = sys.exec("amixer -D equal sget '" .. name .. "' 2>/dev/null") or ""
		local p = out:match("%[(%d+)%%%]")
		if p then v = tonumber(p) end
		bands[i] = v
	end

	local fs = require "nixio.fs"
	local eq = fs.access("/usr/lib/alsa-lib/libasound_module_pcm_equal.so") and
		fs.access("/usr/lib/ladspa/caps.so")
	local eq_ready = (sys.exec("amixer -D equal scontrols 2>/dev/null") or ""):find("31 Hz") ~= nil

	luci.http.prepare_content("application/json")
	luci.http.write_json({
		eq = eq and true or false, eq_ready = eq_ready,
		cards = cards, card = card, control = control, volume = volume,
		inputs = inputs, bands = bands,
		fx = { chorus = f.fx_chorus, compress = f.fx_compress, reverb = f.fx_reverb, wider = f.fx_wider },
	})
end

function action_apply()
	local sys = require "luci.sys"
	for i, name in ipairs(BANDS) do
		local v = tonumber(luci.http.formvalue("b" .. (i - 1)))
		if v and v >= 0 and v <= 100 then
			sys.call("amixer -q -D equal sset '" .. name .. "' " .. math.floor(v) .. " 2>/dev/null")
		end
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true })
end

local function fx_apply()
	local sys = require "luci.sys"
	local f = flags()
	-- 先打开一次链路，确保各个 controls 文件已创建
	sys.exec("aplay -D eq /dev/zero -d 1 >/dev/null 2>&1")
	sys.exec("amixer -D fx_chorus sset '03. blend' " .. (f.fx_chorus and "50" or "0") .. " >/dev/null 2>&1")
	sys.exec("amixer -D fx_compress sset '03. strength' " .. (f.fx_compress and "50" or "0") .. " >/dev/null 2>&1")
	sys.exec("amixer -D fx_reverb sset '03. blend' " .. (f.fx_reverb and "35" or "0") .. " >/dev/null 2>&1")
	sys.exec("amixer -D fx_wider sset '01. width' " .. (f.fx_wider and "100" or "0") .. " >/dev/null 2>&1")
end

function action_fx()
	for _, k in ipairs({ "fx_chorus", "fx_compress", "fx_reverb", "fx_wider" }) do
		cfg_set(k, luci.http.formvalue(k) == "1" and "1" or "0")
	end
	fx_apply()
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true })
end

function action_mode()
	local sys = require "luci.sys"
	local id = luci.http.formvalue("id") or ""
	local mode = luci.http.formvalue("mode") or ""
	local found = nil
	for _, it in ipairs(INPUTS) do
		if it.id == id then found = it end
	end
	if not found or (mode ~= "dsp" and mode ~= "bypass" and mode ~= "off") then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "bad request" })
		return
	end
	cfg_set(found.modekey, mode)
	cfg_set(found.key, mode == "bypass" and "1" or "0")
	regenerate()
	-- 关闭模式也保持服务运行，只是把输入接到 null，不停止插件进程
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

function action_card()
	local sys = require "luci.sys"
	local name = luci.http.formvalue("name") or ""
	if name == "" then
		local txt = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
		name = txt:match("%d+%s+%[([^%]]+)%]") or ""
	end
	if name == "" then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "no sound card" })
		return
	end
	cfg_set("card", name)
	regenerate()
	sys.exec("aplay -D owntone_vol /dev/zero -d 1 >/dev/null 2>&1")
	sys.exec("/etc/init.d/owntone restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/shairport-sync restart >/dev/null 2>&1")
	sys.exec("/etc/init.d/gmediarender restart >/dev/null 2>&1")
	fx_apply()
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, card = name })
end

function action_usb_audio()
	local sys = require "luci.sys"
	local out = sys.exec("sh /usr/bin/usb-audio-refresh.sh -r 2>&1") or ""
	local pcm = sys.exec("cat /proc/asound/pcm 2>/dev/null") or ""
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = (#pcm > 0), output = out })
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
	entry({"admin", "services", "audiodsp", "apply"}, call("action_apply")).leaf = true
	entry({"admin", "services", "audiodsp", "input"}, call("action_input")).leaf = true
	entry({"admin", "services", "audiodsp", "mode"}, call("action_mode")).leaf = true
	entry({"admin", "services", "audiodsp", "fx"}, call("action_fx")).leaf = true
	entry({"admin", "services", "audiodsp", "route"}, call("action_route")).leaf = true
	entry({"admin", "services", "audiodsp", "card"}, call("action_card")).leaf = true
	entry({"admin", "services", "audiodsp", "volume"}, call("action_volume")).leaf = true
	entry({"admin", "services", "audiodsp", "usb"}, call("action_usb_audio")).leaf = true
end
