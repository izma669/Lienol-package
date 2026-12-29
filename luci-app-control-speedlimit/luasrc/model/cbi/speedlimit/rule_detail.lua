-- SPDX-License-Identifier: GPL-3.0-only
-- Per-Rule Detail Editor for SpeedLimit (Supports Per-IP Independent Range/CIDR)

local sid = arg[1]
if not sid or sid == "" then
	luci.http.redirect(luci.dispatcher.build_url("admin", "control", "speedlimit", "config"))
	return
end

local m = Map("speedlimit", translate("网速控制 - 规则详细配置"),
	translate("支持单 IP、IP 范围（如 192.168.0.100-192.168.0.200）或网段（如 192.168.0.0/24）。选择「独立限速」时，段内每一个 IP 都会独立生效各自的上下行最小/最大带宽、最大并发连接数和每秒 UDP 发包数。"))
m.redirect = luci.dispatcher.build_url("admin", "control", "speedlimit", "config")

local s = m:section(NamedSection, sid, "rule", translate("规则参数"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", translate("启用此规则"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "comment", translate("规则备注"),
	translate("例如：全网段每IP独享、VIP电脑、客厅下载机。"))

o = s:option(Value, "target", translate("目标 IP / IP 范围 / 网段"),
	translate("支持：单 IP（192.168.0.116）、IP 范围（192.168.0.100-192.168.0.200，最多 256 个 IP 独立展开）或 CIDR 网段（192.168.0.0/24，自动排除网关/网络号/广播地址）。"))
o.rmempty = false
local lan_ip = (luci.sys.exec("uci -q get network.lan.ipaddr 2>/dev/null") or ""):gsub("%s+", "")
local prefix = lan_ip:match("^(%d+%.%d+%.%d+%.)") or "192.168.0."
o:value(prefix .. "0/24", prefix .. "0/24 (整个局域网段)")
o:value(prefix .. "100-" .. prefix .. "200", prefix .. "100-" .. prefix .. "200 (常用 DHCP 段)")
local seen = {}
local f = io.open("/tmp/dhcp.leases", "r")
if f then
	for line in f:lines() do
		local _, _, ip, host = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
		if ip and not seen[ip] then
			seen[ip] = true
			local label = (host and host ~= "*") and (ip .. " (" .. host .. ")") or ip
			o:value(ip, label)
		end
	end
	f:close()
end

o = s:option(ListValue, "mode", translate("限速方式（独立 / 共享）"),
	translate("「独立限速」：海蜘蛛经典模式，IP 段内每一个 IP 各自独享一份最小/最大速率（例如 192.168.0.100-192.168.0.200 设最大 500 KB/s，则每台机器各自最高 500 KB/s，互不干扰）。「共享限速」：整个 IP 段共用这一条带宽通道。"))
o:value("per_ip", translate("独立限速（段内每个 IP 独立控制，推荐）"))
o:value("shared", translate("共享限速（整个 IP 段共享总带宽）"))
o.default = "per_ip"

o = s:option(ListValue, "prio", translate("规则优先级 (1 最高 ~ 7 最低)"),
	translate("对应内核 HTB 队列优先级：网络繁忙争抢剩余带宽时，数字越小越优先获得带宽且排队延迟越低。下载机/普通段建议设 5~7，VIP 办公/游戏设备设 1~2 且排在规则表上方。"))
o:value("1", "1 - 最高（游戏 / 语音 / 重要办公）")
o:value("2", "2 - 高")
o:value("3", "3 - 较高（默认）")
o:value("4", "4 - 中")
o:value("5", "5 - 较低")
o:value("6", "6 - 低（普通下载）")
o:value("7", "7 - 最低（BT / 迅雷 / PCDN 疯狂下载）")
o.default = "3"

o = s:option(Value, "up_min", translate("上行最小保证带宽 (KB/s)"),
	translate("HTB rate：拥塞时保底分配给每个 IP（独立模式）的最小上行速度（100 KB/s = 0.8 Mbps）。填 0 自动分配保底。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "up_max", translate("上行最大限制带宽 (KB/s)"),
	translate("HTB ceil：空闲时每个 IP 允许借用达到的最大上行天花板（如 500 KB/s = 4 Mbps），绝对不会超限。填 0 则可借用到总上行带宽。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "down_min", translate("下行最小保证带宽 (KB/s)"),
	translate("HTB rate：拥塞时保底分配给每个 IP 的最小下行速度。填 0 自动分配保底。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "down_max", translate("下行最大限制带宽 (KB/s)"),
	translate("HTB ceil：每个 IP 允许达到的最大下行速度。填 0 则可借用到总下行带宽。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "max_conn", translate("单 IP 最大并发连接数"),
	translate("按单个源 IP（/32）独立统计并限制并发外网连接数（无论独立还是共享模式，均为每个 IP 独立计数）。疯狂下载机建议 150~300，填 0 不限制。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "udp_pps", translate("单 IP 每秒最大 UDP 包数 (pps)"),
	translate("使用内核 hashlimit 按单个源 IP（srcip）独立限制每秒发往外网的 UDP 封包数。可有效扼杀 BT uTP / 迅雷 UDP / PCDN 疯狂发包（建议 100~300 pps）。填 0 不限制。"))
o.datatype = "uinteger"
o.default = "0"

return m
