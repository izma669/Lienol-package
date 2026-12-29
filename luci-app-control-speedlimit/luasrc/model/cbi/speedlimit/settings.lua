-- SPDX-License-Identifier: GPL-3.0-only
-- Hi-Spider style Precision Speed/Connection/UDP-PPS Control Settings CBI

local fs = require "nixio.fs"
local m, s, o

m = Map("speedlimit", translate("网速控制"),
	translate("类海蜘蛛 V6/V8 级精准 QoS 网速控制：支持填写整个网段或 IP 范围（如 192.168.0.0/24 或 192.168.0.100-192.168.0.200），默认按「独立限速」为段内每一个 IP 分别建立独立的 HTB 令牌桶、并发连接上限和每秒 UDP 发包限制，互不抢占。"))

-- Real-time status bar
m:section(SimpleSection).template = "speedlimit/status"

-- Helper to collect LAN subnet presets + DHCP/ARP client IPs
local function populate_targets(opt)
	local lan_ip = (luci.sys.exec("uci -q get network.lan.ipaddr 2>/dev/null") or ""):gsub("%s+", "")
	local prefix = lan_ip:match("^(%d+%.%d+%.%d+%.)") or "192.168.0."
	opt:value(prefix .. "0/24", prefix .. "0/24 (整个局域网段)")
	opt:value(prefix .. "100-" .. prefix .. "200", prefix .. "100-" .. prefix .. "200 (常用 DHCP 段)")

	local seen = {}
	local f = io.open("/tmp/dhcp.leases", "r")
	if f then
		for line in f:lines() do
			local _, _, ip, host = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
			if ip and not seen[ip] then
				seen[ip] = true
				local label = (host and host ~= "*") and (ip .. " (" .. host .. ")") or ip
				opt:value(ip, label)
			end
		end
		f:close()
	end
	local arp = io.open("/proc/net/arp", "r")
	if arp then
		for line in arp:lines() do
			local ip, _, flags = line:match("^(%d+%.%d+%.%d+%.%d+)%s+%S+%s+(%S+)")
			if ip and flags ~= "0x0" and not seen[ip] then
				seen[ip] = true
				opt:value(ip, ip)
			end
		end
		arp:close()
	end
end

-- === Global Settings ===
s = m:section(NamedSection, "main", "global", translate("全局带宽与引擎设置"))
s.anonymous = true
s.addremove = false

o = s:option(Flag, "enabled", translate("启用网速控制"))
o.default = "0"
o.rmempty = false

o = s:option(ListValue, "wan_iface", translate("WAN 出口接口"),
	translate("默认「自动检测」会实时追踪当前默认路由出口（如 eth0.2 / pppoe-wan / wlan1），WAN 重连或切换时自动重载。"))
o:value("auto", translate("自动检测默认出口 (推荐)"))
if fs.access("/sys/class/net") then
	local devs = {}
	for dev in fs.dir("/sys/class/net") do
		if dev ~= "lo" and dev ~= "br-lan" and not dev:match("^zt") then
			devs[#devs + 1] = dev
		end
	end
	table.sort(devs)
	for _, d in ipairs(devs) do
		o:value(d)
	end
end
o.default = "auto"

o = s:option(Value, "total_up", translate("总上行带宽 (Mbps)"),
	translate("建议填实际测速上行带宽的 90%~95%（例如 30M 上行填 28，支持小数如 15.5），这是保证上行不拥塞、限速精准的关键。"))
o.default = "30"
o.rmempty = false
o.validate = function(self, value)
	local n = tonumber(value)
	if not n or n <= 0 or n > 10000 then
		return nil, translate("请输入有效的总上行带宽 (0.5 ~ 10000 Mbps)")
	end
	return value
end

o = s:option(Value, "total_down", translate("总下行带宽 (Mbps)"),
	translate("建议填实际下行带宽的 90%~95%（如 300）。填 0 表示仅控制上行、不对下行限速。注意：路由器本机 Samba/NAS 到内网的局域网流量不受此限制，仍跑满千兆。"))
o.default = "300"
o.rmempty = false
o.validate = function(self, value)
	local n = tonumber(value)
	if not n or n < 0 or n > 10000 then
		return nil, translate("请输入有效的总下行带宽 (0 ~ 10000 Mbps)")
	end
	return value
end

o = s:option(ListValue, "offload_mode", translate("流卸载 (Flow Offload) 协同"),
	translate("硬件/软件加速会让流量绕过内核限速队列导致限速完全失效。默认「全精准模式」在开启本插件时自动绕过转发流卸载，关闭插件即恢复加速，无需手动改防火墙。"))
o:value("bypass_all", translate("全部绕过流卸载（海蜘蛛同款全精准，强烈推荐）"))
o:value("bypass_rules", translate("仅绕过已配置规则的 IP（未限速设备保留硬件加速）"))
o:value("keep", translate("不干预流卸载（仅排查用，开启加速时限速会不准）"))
o.default = "bypass_all"

o = s:option(Flag, "ack_prio",
	'<span style="color:#0b5ed7;font-weight:600;">' .. translate("开启小包/ACK/DNS 最高优先") .. '</span>',
	'<strong style="color:#1a7f37;">【强烈推荐开启】</strong>' .. translate("开启后将 TCP 小 ACK 包、SYN/RST、DNS(53) 及 ICMP 自动归入最高优先级队列（prio 0），即使某设备把上行打满，网页打开和游戏延迟依然流畅；CPU 开销极低，低性能路由器也强烈推荐默认保持开启。"))
o.default = "1"
o.rmempty = false

o = s:option(ListValue, "qdisc", translate("底层队列算法"),
	translate("fq_codel 抗延迟抖动（Bufferbloat）最佳；sfq 为经典海蜘蛛随机公平队列。"))
o:value("fq_codel", translate("fq_codel（推荐，低延迟抗抖动）"))
o:value("sfq", translate("SFQ（经典随机公平队列）"))
o.default = "fq_codel"

o = s:option(Value, "default_up_min", translate("未匹配设备默认上行最小 (KB/s)"),
	translate("不在下方规则表中的其他内网设备共享的最小保证上行，填 0 自动分配（总上行的 10%）。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "default_up_max", translate("未匹配设备默认上行最大 (KB/s)"),
	translate("不在下方规则表中的其他设备允许达到的最大上行，填 0 表示空闲时可借用到总上行带宽。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "default_down_max", translate("未匹配设备默认下行最大 (KB/s)"),
	translate("不在下方规则表中的其他设备允许达到的最大下行，填 0 表示空闲时可借用到总下行带宽。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(ListValue, "default_prio", translate("未匹配设备默认优先级"))
for i = 1, 7 do
	local lbl = tostring(i)
	if i == 1 then lbl = "1 (最高)"
	elseif i == 5 then lbl = "5 (默认)"
	elseif i == 7 then lbl = "7 (最低)"
	end
	o:value(tostring(i), lbl)
end
o.default = "5"

o = s:option(Value, "default_max_conn", translate("未匹配设备单 IP 最大连接数"),
	translate("对未在规则表中的每个内网 IP 单独生效的并发连接上限，填 0 不限制。"))
o.datatype = "uinteger"
o.default = "0"

o = s:option(Value, "default_udp_pps", translate("未匹配设备单 IP 每秒 UDP 包数"),
	translate("对未在规则表中的每个内网 IP 单独限制每秒发往外网的 UDP 封包数，填 0 不限制。"))
o.datatype = "uinteger"
o.default = "0"

-- === Per-IP / Range Rules Grid Table ===
s = m:section(TypedSection, "rule", translate("IP 段 / 单 IP 限速与连接/UDP 管控规则"),
	translate("规则自上而下首次匹配生效（可拖动排序：VIP 高优单 IP 放最上方，兜底整个网段如 192.168.0.0/24 放下方）。选「独立 (每IP独享)」时，网段/IP 范围里的每一个 IP 都会独立分配自己的最小/最大带宽、连接数与 UDP 限包！速度单位 KB/s（1000 KB/s = 8 Mbps），填 0 不单独限制。"))
s.template = "cbi/tblsection"
s.anonymous = true
s.addremove = true
s.sortable = true
s.extedit = luci.dispatcher.build_url("admin", "control", "speedlimit", "rule", "%s")

o = s:option(Flag, "enabled", translate("启用"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "comment", translate("备注"))
o.size = 8
o.placeholder = translate("全网段限速")

o = s:option(Value, "target", translate("目标 IP / IP段 / 网段"))
o.rmempty = false
o.size = 18
o.placeholder = "192.168.0.100-192.168.0.200"
populate_targets(o)

o = s:option(ListValue, "mode", translate("限速方式"))
o:value("per_ip", translate("独立(每IP独享)"))
o:value("shared", translate("共享(段内共享)"))
o.default = "per_ip"

o = s:option(ListValue, "prio", translate("优先级"))
o:value("1", "1 (最高)")
o:value("2", "2 (高)")
o:value("3", "3 (较高)")
o:value("4", "4 (中)")
o:value("5", "5 (较低)")
o:value("6", "6 (低)")
o:value("7", "7 (最低)")
o.default = "3"

o = s:option(Value, "up_min", translate("上行最小(KB/s)"))
o.datatype = "uinteger"
o.default = "0"
o.size = 5

o = s:option(Value, "up_max", translate("上行最大(KB/s)"))
o.datatype = "uinteger"
o.default = "0"
o.size = 5

o = s:option(Value, "down_min", translate("下行最小(KB/s)"))
o.datatype = "uinteger"
o.default = "0"
o.size = 5

o = s:option(Value, "down_max", translate("下行最大(KB/s)"))
o.datatype = "uinteger"
o.default = "0"
o.size = 5

o = s:option(Value, "max_conn", translate("最大连接数"))
o.datatype = "uinteger"
o.default = "0"
o.size = 5

o = s:option(Value, "udp_pps", translate("UDP包/秒"))
o.datatype = "uinteger"
o.default = "0"
o.size = 5

return m
