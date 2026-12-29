-- SPDX-License-Identifier: GPL-3.0-only
-- Hi-Spider style Precision Speed/Connection/UDP-PPS Control LuCI Controller

module("luci.controller.speedlimit", package.seeall)

local function read_file(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local d = f:read("*a")
	f:close()
	return d
end

local function trim(s)
	if not s then return "" end
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_state()
	local st = {
		active = false,
		wan_dev = "",
		lan_dev = "br-lan",
		total_up_kbit = 0,
		total_down_kbit = 0,
		rule_count = 0,
		class_count = 0,
		qdisc = "fq_codel",
		offload_mode = "bypass_all",
		has_hashlimit = false
	}
	local raw = read_file("/var/run/speedlimit.state")
	if not raw then return st end
	for line in raw:gmatch("[^\r\n]+") do
		local k, v = line:match("^([%w_]+)=(.*)$")
		if k == "ACTIVE" then st.active = (v == "1")
		elseif k == "WAN_DEV" then st.wan_dev = v
		elseif k == "LAN_DEV" then st.lan_dev = v
		elseif k == "TOTAL_UP_KBIT" then st.total_up_kbit = tonumber(v) or 0
		elseif k == "TOTAL_DOWN_KBIT" then st.total_down_kbit = tonumber(v) or 0
		elseif k == "RULE_COUNT" then st.rule_count = tonumber(v) or 0
		elseif k == "CLASS_COUNT" then st.class_count = tonumber(v) or 0
		elseif k == "QDISC" then st.qdisc = v
		elseif k == "OFFLOAD_MODE" then st.offload_mode = v
		elseif k == "HAS_HASHLIMIT" then st.has_hashlimit = (v == "1")
		end
	end
	return st
end

local function norm_hex(h)
	local s = (h or ""):lower():gsub("^0+", "")
	return (s == "") and "0" or s
end

local function parse_tc_classes(dev, major)
	local out = {}
	if not dev or dev == "" then return out end
	local raw = luci.sys.exec("/usr/sbin/tc -s class show dev " .. luci.util.shellquote(dev) .. " 2>/dev/null")
	if not raw or raw == "" then return out end

	local cur = nil
	for line in raw:gmatch("[^\r\n]+") do
		local cid = line:match("^class htb " .. major .. ":([%x]+)%s")
		if cid then
			cur = norm_hex(cid)
			out[cur] = { bytes = 0, pkts = 0, dropped = 0, overlimits = 0, bps = 0 }
		elseif cur then
			local b, p = line:match("Sent%s+(%d+)%s+bytes%s+(%d+)%s+pkt")
			if b then
				out[cur].bytes = tonumber(b) or 0
				out[cur].pkts = tonumber(p) or 0
				local d = line:match("dropped%s+(%d+)")
				local ov = line:match("overlimits%s+(%d+)")
				if d then out[cur].dropped = tonumber(d) or 0 end
				if ov then out[cur].overlimits = tonumber(ov) or 0 end
			end
			local rate_val, rate_unit = line:match("rate%s+([%d%.]+)([KMG]?)bit")
			if rate_val then
				local v = tonumber(rate_val) or 0
				if rate_unit == "K" then v = v * 1000
				elseif rate_unit == "M" then v = v * 1000000
				elseif rate_unit == "G" then v = v * 1000000000
				end
				out[cur].bps = v / 8
			end
		end
	end
	return out
end

local function parse_ipt_drops()
	local conn_drops = {}
	local udp_drops = {}
	local ip_conn_drops = {}
	local ip_udp_drops = {}
	local blocked_ips = {}
	local raw = luci.sys.exec("/usr/sbin/iptables -w 3 -nvxL 2>/dev/null") or ""
	for line in raw:gmatch("[^\r\n]+") do
		local b_ip = line:match("SL_BLK_(%d+%.%d+%.%d+%.%d+)")
		if b_ip then
			blocked_ips[b_ip] = true
		end
		local pkts = tonumber(line:match("^%s*(%d+)"))
		if pkts then
			local c_idx = line:match("SL_CONN_(%d+)")
			if c_idx then
				conn_drops[c_idx] = (conn_drops[c_idx] or 0) + pkts
			end
			local u_idx = line:match("SL_UDP_(%d+)")
			if u_idx then
				udp_drops[u_idx] = (udp_drops[u_idx] or 0) + pkts
			end
			local c_ip = line:match("SLC_(%d+%.%d+%.%d+%.%d+)")
			if c_ip then
				ip_conn_drops[c_ip] = (ip_conn_drops[c_ip] or 0) + pkts
			end
			local u_ip = line:match("SLU_(%d+%.%d+%.%d+%.%d+)")
			if u_ip then
				ip_udp_drops[u_ip] = (ip_udp_drops[u_ip] or 0) + pkts
			end
		end
	end
	return conn_drops, udp_drops, ip_conn_drops, ip_udp_drops, blocked_ips
end

local function parse_small_pkt_rules()
	local rules = {}
	local raw = luci.sys.exec("/usr/sbin/iptables -w 3 -t mangle -nvxL SPEEDLIMIT_UP 2>/dev/null") or ""
	for line in raw:gmatch("[^\r\n]+") do
		if line:find("MARK", 1, true) and line:find("0x1000200", 1, true) then
			local pkts, bytes, _, prot = line:match("^%s*(%d+)%s+(%d+)%s+(%S+)%s+(%S+)")
			if pkts and bytes then
				local id, name, match_desc
				if prot == "icmp" then
					id, name, match_desc = "icmp", "ICMP / Ping 优先", "ICMP (Ping 延迟与探测包)"
				elseif prot == "udp" and line:find("dpt:53", 1, true) then
					id, name, match_desc = "dns", "DNS 查询优先", "UDP包 目的端口 53 (域名解析)"
				elseif prot == "tcp" and line:find("flags:0x17/0x02", 1, true) then
					id, name, match_desc = "syn", "TCP SYN 握手优先", "TCP SYN (新建连接握手包)"
				elseif prot == "tcp" and line:find("flags:0x17/0x04", 1, true) then
					id, name, match_desc = "rst", "TCP RST 复位优先", "TCP RST (连接快速释放包)"
				elseif prot == "tcp" and line:find("flags:0x17/0x10", 1, true) then
					id, name, match_desc = "ack", "TCP ACK 小包优先", "TCP 纯 ACK 包 (长度 0~68B)"
				else
					id = "sys_" .. tostring(#rules + 1)
					name = "小包优先规则 #" .. tostring(#rules + 1)
					match_desc = prot or "-"
				end
				rules[#rules + 1] = {
					id = id,
					name = name,
					match = match_desc,
					pkts = tonumber(pkts) or 0,
					bytes = tonumber(bytes) or 0
				}
			end
		end
	end
	return rules
end

local function get_client_names()
	local names = {}
	local leases = read_file("/tmp/dhcp.leases") or ""
	for line in leases:gmatch("[^\r\n]+") do
		local _, _, ip, host = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
		if ip and host and host ~= "*" then
			names[ip] = host
		end
	end
	return names
end

local function get_online_ips()
	local online = {}
	local leases = read_file("/tmp/dhcp.leases") or ""
	for line in leases:gmatch("[^\r\n]+") do
		local _, _, ip = line:match("^(%S+)%s+(%S+)%s+(%S+)")
		if ip then online[ip] = true end
	end
	local arp = read_file("/proc/net/arp") or ""
	for line in arp:gmatch("[^\r\n]+") do
		local ip, _, flags = line:match("^(%d+%.%d+%.%d+%.%d+)%s+%S+%s+(%S+)")
		if ip and flags ~= "0x0" then online[ip] = true end
	end
	return online
end

local function ip_to_int(ip)
	local a, b, c, d = (ip or ""):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if not a then return nil end
	return ((tonumber(a) * 256 + tonumber(b)) * 256 + tonumber(c)) * 256 + tonumber(d)
end

local function ip_matches_target(ip, target)
	if not ip or not target or target == "" then return false end
	if ip == target then return true end
	local ipn = ip_to_int(ip)
	if not ipn then return false end
	local s_ip, e_ip = target:match("^([^%-]+)%-([^%-]+)$")
	if s_ip and e_ip then
		local sn, en = ip_to_int(s_ip), ip_to_int(e_ip)
		return (sn and en and ipn >= sn and ipn <= en) and true or false
	end
	local net_ip, mask = target:match("^([^/]+)/(%d+)$")
	if net_ip and mask then
		local nn = ip_to_int(net_ip)
		local m = tonumber(mask)
		if nn and m and m >= 0 and m <= 32 then
			local sz = 2 ^ (32 - m)
			local base = math.floor(nn / sz) * sz
			return ipn >= base and ipn < (base + sz)
		end
	end
	return false
end

local function now_sec()
	local ok, nixio = pcall(require, "nixio")
	if ok and nixio and nixio.gettimeofday then
		local sec, usec = nixio.gettimeofday()
		return sec + (usec / 1000000)
	end
	return os.time()
end

local function update_ct_down_cache(cur_flows)
	local cache_path = "/tmp/speedlimit.ct_down.cache"
	local prev_t = 0
	local prev_cum = {}
	local prev_kbs = {}
	local prev_flow = {}

	local cf = io.open(cache_path, "r")
	if cf then
		for line in cf:lines() do
			local tag = line:sub(1, 2)
			if tag == "T " then
				prev_t = tonumber(line:sub(3)) or 0
			elseif tag == "C " then
				local ip, b = line:match("^C (%S+) (%S+)$")
				if ip and b then prev_cum[ip] = tonumber(b) or 0 end
			elseif tag == "R " then
				local ip, r = line:match("^R (%S+) (%S+)$")
				if ip and r then prev_kbs[ip] = tonumber(r) or 0 end
			elseif tag == "F " then
				local fk, b = line:match("^F (%S+) (%S+)$")
				if fk and b then prev_flow[fk] = tonumber(b) or 0 end
			end
		end
		cf:close()
	end

	local now = now_sec()
	local dt = (prev_t > 0) and (now - prev_t) or 0
	if prev_t > 0 and dt >= 0 and dt < 0.25 then
		return prev_cum, prev_kbs
	end

	local cum = {}
	for ip, b in pairs(prev_cum) do cum[ip] = b end
	local ip_delta = {}

	if prev_t == 0 then
		-- First poll: seed cumulative totals from active flows without creating a fake rate spike
		for _, info in pairs(cur_flows) do
			cum[info.ip] = (cum[info.ip] or 0) + info.bytes
		end
	else
		for fk, info in pairs(cur_flows) do
			local pb = prev_flow[fk]
			local d = 0
			if pb then
				if info.bytes >= pb then d = info.bytes - pb end
			else
				d = info.bytes
			end
			if d > 0 then
				ip_delta[info.ip] = (ip_delta[info.ip] or 0) + d
			end
		end
		for ip, d in pairs(ip_delta) do
			cum[ip] = (cum[ip] or 0) + d
		end
	end

	local kbs = {}
	if dt > 0.1 and dt < 30 then
		for ip, d in pairs(ip_delta) do
			kbs[ip] = math.floor(((d / 1024) / dt) * 10 + 0.5) / 10
		end
	end

	local tmp_path = cache_path .. ".tmp"
	local wf = io.open(tmp_path, "w")
	if wf then
		wf:write(string.format("T %.3f\n", now))
		for ip, b in pairs(cum) do
			if b > 0 then wf:write(string.format("C %s %.0f\n", ip, b)) end
		end
		for ip, r in pairs(kbs) do
			if r > 0 then wf:write(string.format("R %s %.1f\n", ip, r)) end
		end
		for fk, info in pairs(cur_flows) do
			wf:write(string.format("F %s %.0f\n", fk, info.bytes))
		end
		wf:close()
		os.rename(tmp_path, cache_path)
	end

	return cum, kbs
end

local function get_conntrack_top(names, collect_down)
	local lan_ip = trim(luci.sys.exec("uci -q get network.lan.ipaddr 2>/dev/null"))
	local prefix = lan_ip:match("^(%d+%.%d+%.%d+%.)") or "192.168."
	local stats = {}
	local cur_flows = collect_down and {} or nil
	local f = io.open("/proc/net/nf_conntrack", "r")
	if f then
		for line in f:lines() do
			local proto = line:match("^ipv4%s+2%s+(%w+)")
			if proto then
				local src1, dst1 = line:match("src=(%d+%.%d+%.%d+%.%d+)%s+dst=(%d+%.%d+%.%d+%.%d+)")
				if src1 and src1:sub(1, #prefix) == prefix and src1 ~= lan_ip then
					local s = stats[src1]
					if not s then
						s = { ip = src1, host = names[src1] or "-", total = 0, tcp = 0, udp = 0, other = 0 }
						stats[src1] = s
					end
					s.total = s.total + 1
					if proto == "tcp" then s.tcp = s.tcp + 1
					elseif proto == "udp" then s.udp = s.udp + 1
					else s.other = s.other + 1
					end

					if collect_down and dst1 and dst1:sub(1, #prefix) ~= prefix then
						local b1, b2
						for b in line:gmatch("bytes=(%d+)") do
							if not b1 then b1 = tonumber(b) or 0 else b2 = tonumber(b) or 0; break end
						end
						if b2 and b2 > 0 then
							local sp1, dp1 = line:match("sport=(%d+)%s+dport=(%d+)")
							local fk = proto .. ":" .. src1 .. ":" .. (sp1 or "0") .. ">" .. dst1 .. ":" .. (dp1 or "0")
							cur_flows[fk] = { ip = src1, bytes = b2 }
						end
					end
				elseif collect_down and src1 and src1:sub(1, #prefix) ~= prefix then
					-- Incoming WAN->LAN port-forward flow: reply src is LAN client, orig bytes is download
					local first_done, src2 = false, nil
					for sip in line:gmatch("src=(%d+%.%d+%.%d+%.%d+)") do
						if first_done then src2 = sip; break end
						first_done = true
					end
					if src2 and src2:sub(1, #prefix) == prefix and src2 ~= lan_ip then
						local b1 = tonumber(line:match("bytes=(%d+)")) or 0
						if b1 > 0 then
							local sp1, dp1 = line:match("sport=(%d+)%s+dport=(%d+)")
							local fk = proto .. ":" .. src1 .. ":" .. (sp1 or "0") .. ">" .. src2 .. ":" .. (dp1 or "0")
							cur_flows[fk] = { ip = src2, bytes = b1 }
						end
					end
				end
			end
		end
		f:close()
	end

	local ct_down_cum, ct_down_kbs = {}, {}
	if collect_down then
		ct_down_cum, ct_down_kbs = update_ct_down_cache(cur_flows)
	end

	local list = {}
	for _, v in pairs(stats) do
		list[#list + 1] = v
	end
	table.sort(list, function(a, b) return a.total > b.total end)
	local top = {}
	for i = 1, math.min(#list, 30) do
		top[i] = list[i]
	end
	return top, stats, ct_down_cum, ct_down_kbs
end

function index()
	if not nixio.fs.access("/etc/config/speedlimit") then
		return
	end

	entry({"admin", "control"}, firstchild(), "Control", 44).dependent = false
	entry({"admin", "control", "speedlimit"}, alias("admin", "control", "speedlimit", "monitor"), _("网速控制"), 12).dependent = false
	entry({"admin", "control", "speedlimit", "monitor"}, template("speedlimit/monitor"), _("实时监控"), 10).leaf = true
	entry({"admin", "control", "speedlimit", "config"}, cbi("speedlimit/settings"), _("规则配置"), 20).leaf = true
	entry({"admin", "control", "speedlimit", "help"}, template("speedlimit/help"), _("使用帮助"), 30).leaf = true
	entry({"admin", "control", "speedlimit", "rule"}, cbi("speedlimit/rule_detail"), nil).leaf = true

	entry({"admin", "control", "speedlimit", "status"}, call("act_status")).leaf = true
	entry({"admin", "control", "speedlimit", "stats"}, call("act_stats")).leaf = true
	entry({"admin", "control", "speedlimit", "block"}, call("act_block")).leaf = true
	entry({"admin", "control", "speedlimit", "set_conntrack"}, call("act_set_conntrack")).leaf = true
end

local function is_valid_ipv4(ip)
	if type(ip) ~= "string" then return false end
	local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
	if not a or a < 1 or a > 254 or a == 127 or b > 255 or c > 255 or d < 1 or d > 254 then
		return false
	end
	return true
end

function act_block()
	local ip = trim(luci.http.formvalue("ip") or "")
	local action = trim(luci.http.formvalue("action") or "")
	luci.http.prepare_content("application/json")

	if not is_valid_ipv4(ip) then
		luci.http.write_json({ ok = false, error = "无效的 IP 地址" })
		return
	end
	local lan_ip = trim(luci.sys.exec("uci -q get network.lan.ipaddr 2>/dev/null"))
	if lan_ip ~= "" and ip == lan_ip then
		luci.http.write_json({ ok = false, error = "不能阻止路由器本机管理 IP" })
		return
	end
	if action ~= "block" and action ~= "unblock" then
		luci.http.write_json({ ok = false, error = "无效的操作类型" })
		return
	end

	local rc = luci.sys.call("/usr/bin/speedlimit-ctl " .. action .. " " .. luci.util.shellquote(ip) .. " >/dev/null 2>&1")
	if rc ~= 0 then
		luci.http.write_json({ ok = false, error = "执行防火墙规则失败" })
		return
	end
	luci.http.write_json({ ok = true, ip = ip, blocked = (action == "block") })
end

function act_set_conntrack()
	local raw = trim(luci.http.formvalue("value") or "")
	local val = tonumber(raw)
	luci.http.prepare_content("application/json")

	if not val or val ~= math.floor(val) or val < 1024 or val > 1048576 then
		luci.http.write_json({ ok = false, error = "请输入有效整数（范围 1024 ~ 1048576）" })
		return
	end

	local rc = luci.sys.call("/usr/bin/speedlimit-ctl set_conntrack " .. tostring(val) .. " >/dev/null 2>&1")
	if rc ~= 0 then
		luci.http.write_json({ ok = false, error = "设置内核最大连接数失败" })
		return
	end
	local cur = tonumber(trim(read_file("/proc/sys/net/netfilter/nf_conntrack_max") or "0")) or val
	luci.http.write_json({ ok = true, conntrack_max = cur })
end

function act_status()
	local st = parse_state()
	st.conntrack_count = tonumber(trim(read_file("/proc/sys/net/netfilter/nf_conntrack_count") or "0")) or 0
	st.conntrack_max = tonumber(trim(read_file("/proc/sys/net/netfilter/nf_conntrack_max") or "0")) or 0
	st.has_tc = nixio.fs.access("/usr/sbin/tc") or false
	st.has_htb = (read_file("/proc/modules") or ""):find("sch_htb ") ~= nil

	luci.http.prepare_content("application/json")
	luci.http.write_json(st)
end

function act_stats()
	local show_all = (luci.http.formvalue("show_all") == "1")
	local st = parse_state()
	local names = get_client_names()
	local online = get_online_ips()

	local use_ct_down = (st.active and st.total_down_kbit <= 0)
	local ct_top, ct_by_ip, ct_down_cum, ct_down_kbs = get_conntrack_top(names, use_ct_down)

	local resp = {
		active = st.active,
		wan_dev = st.wan_dev,
		lan_dev = st.lan_dev,
		total_up_kbit = st.total_up_kbit,
		total_down_kbit = st.total_down_kbit,
		rule_count = st.rule_count,
		class_count = st.class_count,
		qdisc = st.qdisc,
		offload_mode = st.offload_mode,
		has_hashlimit = st.has_hashlimit,
		conntrack_count = tonumber(trim(read_file("/proc/sys/net/netfilter/nf_conntrack_count") or "0")) or 0,
		conntrack_max = tonumber(trim(read_file("/proc/sys/net/netfilter/nf_conntrack_max") or "0")) or 0,
		rules = {},
		groups = {},
		small_pkt_rules = {},
		clients = ct_top
	}

	if st.active then
		local up_tc = parse_tc_classes(st.wan_dev, "1")
		local down_tc = (st.total_down_kbit > 0) and parse_tc_classes(st.lan_dev, "2") or {}
		local conn_drops, udp_drops, ip_conn_drops, ip_udp_drops, blocked_ips = parse_ipt_drops()
		resp.small_pkt_rules = parse_small_pkt_rules()

		local grp_by_idx = {}
		local grp_raw = read_file("/var/run/speedlimit.groups") or ""
		for line in grp_raw:gmatch("[^\r\n]+") do
			local idx, mode, comment, target, ipcnt, prio, umin, umax, dmin, dmax, mconn, upps =
				line:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
			if idx and idx ~= "" then
				local g = {
					idx = tonumber(idx) or 0,
					mode = mode,
					comment = (comment ~= "" and comment) or target,
					target = target,
					ip_count = tonumber(ipcnt) or 1,
					active_ips = 0,
					prio = tonumber(prio) or 3,
					up_min_kbs = tonumber(umin) or 0,
					up_max_kbs = tonumber(umax) or 0,
					down_min_kbs = tonumber(dmin) or 0,
					down_max_kbs = tonumber(dmax) or 0,
					max_conn = tonumber(mconn) or 0,
					udp_pps = tonumber(upps) or 0,
					up_bytes = 0,
					down_bytes = 0,
					up_dropped = 0,
					conn_drops = conn_drops[idx] or 0,
					udp_drops = udp_drops[idx] or 0
				}
				grp_by_idx[idx] = g
				resp.groups[#resp.groups + 1] = g
			end
		end

		local map_raw = read_file("/var/run/speedlimit.map") or ""
		local claimed_ips = {}
		for line in map_raw:gmatch("[^\r\n]+") do
			local idx, hex_id, mode, comment, target, prio, umin, umax, dmin, dmax, mconn, upps =
				line:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
			if idx and hex_id then
				local key = norm_hex(hex_id)
				local uc = up_tc[key] or { bytes = 0, pkts = 0, dropped = 0, overlimits = 0, bps = 0 }
				local dc = down_tc[key] or { bytes = 0, pkts = 0, dropped = 0, overlimits = 0, bps = 0 }
				if use_ct_down then
					if mode == "per_ip" then
						claimed_ips[target] = true
						dc = {
							bytes = ct_down_cum[target] or 0,
							pkts = 0, dropped = 0, overlimits = 0,
							bps = (ct_down_kbs[target] or 0) * 1024
						}
					elseif mode == "shared" then
						local sb, sk = 0, 0
						for ip, b in pairs(ct_down_cum) do
							if not claimed_ips[ip] and ip_matches_target(ip, target) then
								claimed_ips[ip] = true
								sb = sb + b
								sk = sk + (ct_down_kbs[ip] or 0)
							end
						end
						dc = { bytes = sb, pkts = 0, dropped = 0, overlimits = 0, bps = sk * 1024 }
					elseif mode == "default" then
						local db, dk = 0, 0
						for ip, b in pairs(ct_down_cum) do
							if not claimed_ips[ip] then
								db = db + b
								dk = dk + (ct_down_kbs[ip] or 0)
							end
						end
						dc = { bytes = db, pkts = 0, dropped = 0, overlimits = 0, bps = dk * 1024 }
					end
				end

				local is_blocked = (mode == "per_ip" and blocked_ips[target]) and true or false
				local is_active = (uc.bytes > 0 or dc.bytes > 0 or online[target] or is_blocked)
				local g = grp_by_idx[idx]
				if g then
					g.up_bytes = g.up_bytes + uc.bytes
					g.down_bytes = g.down_bytes + dc.bytes
					g.up_dropped = g.up_dropped + uc.dropped
					if uc.bytes > 0 or dc.bytes > 0 then
						g.active_ips = g.active_ips + 1
					end
				end

				-- Always include system/default/shared/single-IP rules; for multi-IP per_ip rules show active/online unless show_all=1
				local include_row = show_all or mode == "system" or mode == "default" or mode == "shared"
					or (g and g.ip_count <= 1) or is_active
				if include_row then
					local label = (comment ~= "" and comment) or target
					local ct = ct_by_ip[target]
					resp.rules[#resp.rules + 1] = {
						idx = tonumber(idx) or 0,
						classid = key,
						mode = mode,
						comment = label,
						target = target,
						prio = tonumber(prio) or 3,
						up_min_kbs = tonumber(umin) or 0,
						up_max_kbs = tonumber(umax) or 0,
						down_min_kbs = tonumber(dmin) or 0,
						down_max_kbs = tonumber(dmax) or 0,
						max_conn = tonumber(mconn) or 0,
						udp_pps = tonumber(upps) or 0,
						tcp_conn = ct and ct.tcp or 0,
						udp_conn = ct and ct.udp or 0,
						up_bytes = uc.bytes,
						up_kbs = math.floor((uc.bps / 1024) * 10 + 0.5) / 10,
						up_dropped = uc.dropped,
						down_bytes = dc.bytes,
						down_kbs = math.floor((dc.bps / 1024) * 10 + 0.5) / 10,
						down_dropped = dc.dropped,
						conn_drops = (mode == "per_ip") and (ip_conn_drops[target] or 0) or (conn_drops[idx] or 0),
						udp_drops = (mode == "per_ip") and (ip_udp_drops[target] or 0) or (udp_drops[idx] or 0),
						blocked = is_blocked
					}
				end
			end
		end
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json(resp)
end
