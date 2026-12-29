-- SPDX-License-Identifier: GPL-3.0-only
-- ZeroTier Per-Network Detail Configuration (Modal equivalent for Lua LuCI)

local fs = require "nixio.fs"
local sid = arg[1]

if not sid or sid == "" then
	luci.http.redirect(luci.dispatcher.build_url("admin", "vpn", "zerotier", "config"))
	return
end

local m = Map("zerotier", translate("ZeroTier - 网络详细配置"),
	translate("配置此 ZeroTier 网络的路由权限、入站/转发控制及 NAT 动态伪装接口。"))
m.redirect = luci.dispatcher.build_url("admin", "vpn", "zerotier", "config")

local s = m:section(NamedSection, sid, "network", translate("网络参数"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", translate("启用"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "id", translate("网络 ID"))
o.rmempty = false
o.description = translate("16 位 ZeroTier 网络 ID（例如 8056c2e21c000001）。")
o.validate = function(self, value)
	if not value or not value:match("^[%x]+$") or #value ~= 16 then
		return nil, translate("网络 ID 必须为 16 位十六进制字符")
	end
	return value:lower()
end

o = s:option(Flag, "allow_managed", translate("允许管理 IP/路由"),
	translate("允许 ZeroTier 设置 IP 地址和路由（仅限本地/私有范围）。"))
o.default = "1"
o.rmempty = false

o = s:option(Flag, "allow_global", translate("允许全局 IP/路由"),
	translate("允许 ZeroTier 设置公网/非私有范围的 IP 和路由（中高风险：误配可能导致公网访问异常，普通内网穿透请保持关闭）。"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "allow_default", translate("允许默认路由"),
	translate("允许 ZeroTier 接管系统默认路由（高风险：若对端未做出口或离线会导致全网断网，普通内网穿透请保持关闭）。"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "allow_dns", translate("允许 DNS"),
	translate("允许 ZeroTier 覆盖系统 DNS 服务器（高风险：对端无 DNS 服务或断连时会导致域名无法解析，通常请保持关闭）。"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "fw_allow_input", translate("允许入站"),
	translate("允许来自 ZeroTier 网络的入站流量（如访问路由器管理界面、SSH 等）。"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "fw_allow_forward", translate("允许转发"),
	translate("允许来自/到 ZeroTier 网络的转发流量（用于跨网段互访）。"))
o.default = "0"
o.rmempty = false

-- Collect system network devices (excluding lo and zt*)
local function add_net_devices(opt)
	local devs = {}
	if fs.access("/sys/class/net") then
		for dev in fs.dir("/sys/class/net") do
			if dev ~= "lo" and not dev:match("^zt") then
				devs[#devs + 1] = dev
			end
		end
	end
	table.sort(devs)
	for _, d in ipairs(devs) do
		opt:value(d)
	end
end

o = s:option(DynamicList, "fw_forward_ifaces", translate("转发接口"),
	translate("指定允许与该 ZeroTier 网络互访转发的设备接口（如 br-lan）。留空表示全部。"))
o:depends("fw_allow_forward", "1")
add_net_devices(o)

o = s:option(Flag, "fw_allow_masq", translate("IP 动态伪装"),
	translate("为此网络的出站/互访流量开启网络地址和端口转换（NAT / MASQUERADE），使内网与 ZeroTier 客户端无需额外静态路由即可互访。"))
o.default = "0"
o.rmempty = false

o = s:option(DynamicList, "fw_masq_ifaces", translate("伪装接口"),
	translate("指定需要做 NAT 伪装的设备接口（如 br-lan）。留空表示全部。"))
o:depends("fw_allow_masq", "1")
add_net_devices(o)

return m
