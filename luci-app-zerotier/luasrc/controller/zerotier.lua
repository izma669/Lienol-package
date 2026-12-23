-- SPDX-License-Identifier: GPL-3.0-only
-- ZeroTier LuCI Controller (ImmortalWrt-inspired for OpenWrt 19.07 Lua LuCI)

module("luci.controller.zerotier", package.seeall)

local function is_running()
	return luci.sys.call("pidof zerotier-one >/dev/null 2>&1") == 0
end

local function trim(s)
	if not s then return "" end
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function read_json_cmd(cmd)
	local jsonc = require "luci.jsonc"
	local out = luci.sys.exec(cmd)
	if not out or out == "" then
		return nil
	end
	return jsonc.parse(out)
end

function index()
	if not nixio.fs.access("/etc/config/zerotier") then
		return
	end

	entry({"admin", "vpn"}, firstchild(), "VPN", 45).dependent = false

	entry({"admin", "vpn", "zerotier"}, alias("admin", "vpn", "zerotier", "config"), _("ZeroTier"), 90).dependent = false
	entry({"admin", "vpn", "zerotier", "config"}, cbi("zerotier/settings"), _("配置"), 10).leaf = true
	entry({"admin", "vpn", "zerotier", "network"}, cbi("zerotier/network_detail"), nil).leaf = true
	entry({"admin", "vpn", "zerotier", "interface"}, template("zerotier/interface"), _("接口信息"), 20).leaf = true

	-- Legacy tab aliases for backwards compatibility
	entry({"admin", "vpn", "zerotier", "general"}, alias("admin", "vpn", "zerotier", "config"), nil)
	entry({"admin", "vpn", "zerotier", "log"}, alias("admin", "vpn", "zerotier", "interface"), nil)

	-- JSON APIs
	entry({"admin", "vpn", "zerotier", "status"}, call("act_status")).leaf = true
	entry({"admin", "vpn", "zerotier", "iface_info"}, call("act_iface_info")).leaf = true
end

function act_status()
	local running = is_running()
	local version = trim(luci.sys.exec("/usr/bin/zerotier-one -v 2>/dev/null"))
	local resp = {
		running = running,
		version = version,
		node_id = "",
		online = false,
		primary_port = nil,
		secondary_port = nil
	}

	if running then
		local info = read_json_cmd("/usr/bin/zerotier-cli -j info 2>/dev/null")
		if type(info) == "table" then
			resp.node_id = info.address or ""
			resp.online = info.online == true
			if info.version and info.version ~= "" then
				resp.version = info.version
			end
			if type(info.config) == "table" and type(info.config.settings) == "table" then
				resp.primary_port = info.config.settings.primaryPort
				resp.secondary_port = info.config.settings.secondaryPort
			end
		end
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json(resp)
end

local function parse_ifconfig_iface(name)
	local out = luci.sys.exec("/sbin/ifconfig " .. luci.util.shellquote(name) .. " 2>/dev/null")
	if not out or out == "" then
		return nil
	end

	local info = {
		name = name,
		mac = "-",
		ipv4 = "-",
		ipv6 = {},
		mtu = "-",
		rxBytes = "-",
		txBytes = "-"
	}

	for line in out:gmatch("[^\r\n]+") do
		local mac = line:match("HWaddr%s+([%x:]+)")
		if mac then
			info.mac = mac
		end
		local ipv4 = line:match("inet addr:([%d%.]+)")
		if ipv4 then
			info.ipv4 = ipv4
		end
		local ipv6 = line:match("inet6 addr:%s*([%x:]+/?%d*)")
		if ipv6 then
			info.ipv6[#info.ipv6 + 1] = ipv6
		end
		local mtu = line:match("MTU:(%d+)")
		if mtu then
			info.mtu = mtu
		end
		local rx = line:match("RX bytes:%d+%s*%(([^%)]+)%)")
		if rx then
			info.rxBytes = rx
		end
		local tx = line:match("TX bytes:%d+%s*%(([^%)]+)%)")
		if tx then
			info.txBytes = tx
		end
	end

	if #info.ipv6 > 0 then
		info.ipv6 = table.concat(info.ipv6, ", ")
	else
		info.ipv6 = "-"
	end

	return info
end

function act_iface_info()
	local running = is_running()
	local resp = {
		running = running,
		version = trim(luci.sys.exec("/usr/bin/zerotier-one -v 2>/dev/null")),
		node = nil,
		interfaces = {},
		networks = {},
		peers = {}
	}

	local net_by_dev = {}
	if running then
		local info = read_json_cmd("/usr/bin/zerotier-cli -j info 2>/dev/null")
		if type(info) == "table" then
			resp.node = {
				address = info.address or "",
				online = info.online == true,
				version = info.version or resp.version,
				primaryPort = info.config and info.config.settings and info.config.settings.primaryPort or nil,
				secondaryPort = info.config and info.config.settings and info.config.settings.secondaryPort or nil
			}
		end

		local nets = read_json_cmd("/usr/bin/zerotier-cli -j listnetworks 2>/dev/null")
		if type(nets) == "table" then
			for _, n in ipairs(nets) do
				local item = {
					nwid = n.nwid or n.id or "",
					name = n.name or "",
					mac = n.mac or "",
					status = n.status or "",
					type = n.type or "",
					dev = n.portDeviceName or "",
					mtu = n.mtu or "",
					assignedAddresses = type(n.assignedAddresses) == "table" and n.assignedAddresses or {},
					allowManaged = n.allowManaged,
					allowGlobal = n.allowGlobal,
					allowDefault = n.allowDefault,
					allowDNS = n.allowDNS
				}
				resp.networks[#resp.networks + 1] = item
				if item.dev ~= "" then
					net_by_dev[item.dev] = item
				end
			end
		end

		local peers = read_json_cmd("/usr/bin/zerotier-cli -j listpeers 2>/dev/null")
		if type(peers) == "table" then
			local role_order = { PLANET = 1, MOON = 2, LEAF = 3 }
			for _, p in ipairs(peers) do
				local active_path = "-"
				if type(p.paths) == "table" then
					for _, path in ipairs(p.paths) do
						if path.preferred and path.active then
							active_path = path.address or "-"
							break
						elseif path.active and active_path == "-" then
							active_path = path.address or "-"
						end
					end
				end
				resp.peers[#resp.peers + 1] = {
					address = p.address or "",
					role = p.role or "",
					version = (p.version and p.version ~= "-1.-1.-1") and p.version or "-",
					latency = (p.latency and p.latency >= 0) and p.latency or -1,
					path = active_path,
					_ord = role_order[p.role] or 9
				}
			end
			table.sort(resp.peers, function(a, b)
				if a._ord ~= b._ord then
					return a._ord < b._ord
				end
				return (a.address or "") < (b.address or "")
			end)
		end
	end

	-- Collect all online zt* interfaces from ifconfig (matching ImmortalWrt interface.js)
	local ifout = luci.sys.exec("/sbin/ifconfig 2>/dev/null") or ""
	local seen = {}
	for dev in ifout:gmatch("(zt[%w]+)%s+Link") do
		if not seen[dev] then
			seen[dev] = true
			local info = parse_ifconfig_iface(dev)
			if info then
				local net = net_by_dev[dev]
				if net then
					info.nwid = net.nwid
					info.netName = net.name
					info.status = net.status
					info.netType = net.type
					info.assignedAddresses = net.assignedAddresses
				end
				resp.interfaces[#resp.interfaces + 1] = info
			end
		end
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json(resp)
end
