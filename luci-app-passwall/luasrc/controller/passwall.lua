-- Copyright (C) 2018-2020 L-WRT Team
-- Copyright (C) 2021-2025 xiaorouji

module("luci.controller.passwall", package.seeall)
local api = require "luci.passwall.api"
local appname = "passwall"	-- not available
local uci = api.uci			-- in funtion index()
local fs = api.fs
local http = require "luci.http"
local util = require "luci.util"
local i18n = require "luci.i18n"

function index()
	if not nixio.fs.access("/etc/config/passwall") then
		if nixio.fs.access("/usr/share/passwall/0_default_config") then
			luci.sys.call('cp -f /usr/share/passwall/0_default_config /etc/config/passwall')
		else return end
	end
	local api = require "luci.passwall.api"
	local appname = "passwall"	-- global definitions not available
	local uci = api.uci			-- in function index()
	local fs = api.fs
	entry({"admin", "vpn", appname}).dependent = true
	entry({"admin", "vpn", appname, "reset_config"}, call("reset_config")).leaf = true
	entry({"admin", "vpn", appname, "show"}, call("show_menu")).leaf = true
	entry({"admin", "vpn", appname, "hide"}, call("hide_menu")).leaf = true
	local e
	if uci:get(appname, "@global[0]", "hide_from_luci") ~= "1" then
		e = entry({"admin", "vpn", appname}, alias("admin", "vpn", appname, "settings"), _("Pass Wall"), -1)
	else
		e = entry({"admin", "vpn", appname}, alias("admin", "vpn", appname, "settings"), nil, -1)
	end
	e.dependent = true
	e.acl_depends = { "luci-app-passwall" }
	--[[ Client ]]
	entry({"admin", "vpn", appname, "settings"}, cbi(appname .. "/client/global"), _("Basic Settings"), 1).dependent = true
	entry({"admin", "vpn", appname, "node_list"}, cbi(appname .. "/client/node_list"), _("Node List"), 2).dependent = true
	entry({"admin", "vpn", appname, "node_subscribe"}, cbi(appname .. "/client/node_subscribe"), _("Node Subscribe"), 3).dependent = true
	entry({"admin", "vpn", appname, "other"}, cbi(appname .. "/client/other", {autoapply = true}), _("Other Settings"), 92).leaf = true
	if fs.access("/usr/sbin/haproxy") then
		entry({"admin", "vpn", appname, "haproxy"}, cbi(appname .. "/client/haproxy"), _("Load Balancing"), 93).leaf = true
	end
	entry({"admin", "vpn", appname, "app_update"}, cbi(appname .. "/client/app_update"), _("App Update"), 95).leaf = true
	entry({"admin", "vpn", appname, "rule"}, cbi(appname .. "/client/rule"), _("Rule Manage"), 96).leaf = true
	entry({"admin", "vpn", appname, "rule_list"}, cbi(appname .. "/client/rule_list", {autoapply = true}), _("Rule List"), 97).leaf = true
	entry({"admin", "vpn", appname, "node_subscribe_config"}, cbi(appname .. "/client/node_subscribe_config")).leaf = true
	entry({"admin", "vpn", appname, "node_config"}, cbi(appname .. "/client/node_config")).leaf = true
	entry({"admin", "vpn", appname, "shunt_rules"}, cbi(appname .. "/client/shunt_rules")).leaf = true
	entry({"admin", "vpn", appname, "socks_config"}, cbi(appname .. "/client/socks_config")).leaf = true
	entry({"admin", "vpn", appname, "acl"}, cbi(appname .. "/client/acl"), _("Access control"), 98).leaf = true
	entry({"admin", "vpn", appname, "acl_config"}, cbi(appname .. "/client/acl_config")).leaf = true
	entry({"admin", "vpn", appname, "log"}, form(appname .. "/client/log"), _("Log Maint"), 999).leaf = true

	--[[ Server ]]
	entry({"admin", "vpn", appname, "server"}, cbi(appname .. "/server/index"), _("Server-Side"), 99).leaf = true
	entry({"admin", "vpn", appname, "server_user"}, cbi(appname .. "/server/user")).leaf = true

	--[[ API ]]
	entry({"admin", "vpn", appname, "server_user_status"}, call("server_user_status")).leaf = true
	entry({"admin", "vpn", appname, "server_user_log"}, call("server_user_log")).leaf = true
	entry({"admin", "vpn", appname, "server_get_log"}, call("server_get_log")).leaf = true
	entry({"admin", "vpn", appname, "server_clear_log"}, call("server_clear_log")).leaf = true
	entry({"admin", "vpn", appname, "link_add_node"}, call("link_add_node")).leaf = true
	entry({"admin", "vpn", appname, "socks_autoswitch_add_node"}, call("socks_autoswitch_add_node")).leaf = true
	entry({"admin", "vpn", appname, "socks_autoswitch_remove_node"}, call("socks_autoswitch_remove_node")).leaf = true
	entry({"admin", "vpn", appname, "get_now_use_node"}, call("get_now_use_node")).leaf = true
	entry({"admin", "vpn", appname, "get_redir_log"}, call("get_redir_log")).leaf = true
	entry({"admin", "vpn", appname, "get_socks_log"}, call("get_socks_log")).leaf = true
	entry({"admin", "vpn", appname, "get_chinadns_log"}, call("get_chinadns_log")).leaf = true
	entry({"admin", "vpn", appname, "get_log"}, call("get_log")).leaf = true
	entry({"admin", "vpn", appname, "clear_log"}, call("clear_log")).leaf = true
	entry({"admin", "vpn", appname, "index_status"}, call("index_status")).leaf = true
	entry({"admin", "vpn", appname, "haproxy_status"}, call("haproxy_status")).leaf = true
	entry({"admin", "vpn", appname, "socks_status"}, call("socks_status")).leaf = true
	entry({"admin", "vpn", appname, "connect_status"}, call("connect_status")).leaf = true
	entry({"admin", "vpn", appname, "ping_node"}, call("ping_node")).leaf = true
	entry({"admin", "vpn", appname, "urltest_node"}, call("urltest_node")).leaf = true
	entry({"admin", "vpn", appname, "set_node"}, call("set_node")).leaf = true
	entry({"admin", "vpn", appname, "copy_node"}, call("copy_node")).leaf = true
	entry({"admin", "vpn", appname, "get_node_conns"}, call("get_node_conns")).leaf = true
	entry({"admin", "vpn", appname, "export_node_url"}, call("export_node_url")).leaf = true
	entry({"admin", "vpn", appname, "clear_all_nodes"}, call("clear_all_nodes")).leaf = true
	entry({"admin", "vpn", appname, "delete_select_nodes"}, call("delete_select_nodes")).leaf = true
	entry({"admin", "vpn", appname, "update_rules"}, call("update_rules")).leaf = true

	--[[rule_list]]
	entry({"admin", "vpn", appname, "read_rulelist"}, call("read_rulelist")).leaf = true

	--[[Components update]]
	entry({"admin", "vpn", appname, "check_passwall"}, call("app_check")).leaf = true
	local coms = require "luci.passwall.com"
	local com
	for com, _ in pairs(coms) do
		entry({"admin", "vpn", appname, "check_" .. com}, call("com_check", com)).leaf = true
		entry({"admin", "vpn", appname, "update_" .. com}, call("com_update", com)).leaf = true
	end

	--[[Backup]]
	entry({"admin", "vpn", appname, "backup"}, call("create_backup")).leaf = true
end

local function http_write_json(content)
	http.prepare_content("application/json")
	http.write_json(content or {code = 1})
end

function reset_config()
	luci.sys.call('/etc/init.d/passwall stop')
	luci.sys.call('[ -f "/usr/share/passwall/0_default_config" ] && cp -f /usr/share/passwall/0_default_config /etc/config/passwall')
	luci.http.redirect(api.url())
end

function show_menu()
	api.sh_uci_del(appname, "@global[0]", "hide_from_luci", true)
	luci.sys.call("rm -rf /tmp/luci-*")
	luci.sys.call("/etc/init.d/rpcd restart >/dev/null")
	luci.http.redirect(api.url())
end

function hide_menu()
	api.sh_uci_set(appname, "@global[0]", "hide_from_luci", "1", true)
	luci.sys.call("rm -rf /tmp/luci-*")
	luci.sys.call("/etc/init.d/rpcd restart >/dev/null")
	luci.http.redirect(luci.dispatcher.build_url("admin", "status", "overview"))
end

function link_add_node()
	local lfile = "/tmp/links.conf"
	local link = luci.http.formvalue("link")
	luci.sys.call('echo \'' .. link .. '\' > ' .. lfile)
	luci.sys.call("lua /usr/share/passwall/subscribe.lua add log")
end

function socks_autoswitch_add_node()
	local id = luci.http.formvalue("id")
	local key = luci.http.formvalue("key")
	if id and id ~= "" and key and key ~= "" then
		uci:set(appname, id, "enable_autoswitch", "1")
		local new_list = uci:get(appname, id, "autoswitch_backup_node") or {}
		for i = #new_list, 1, -1 do
			if (uci:get(appname, new_list[i], "remarks") or ""):find(key) then
				table.remove(new_list, i)
			end
		end
		for k, e in ipairs(api.get_valid_nodes()) do
			if e.node_type == "normal" and e["remark"]:find(key) then
				table.insert(new_list, e.id)
			end
		end
		uci:set_list(appname, id, "autoswitch_backup_node", new_list)
		api.uci_save(uci, appname)
	end
	luci.http.redirect(api.url("socks_config", id))
end

function socks_autoswitch_remove_node()
	local id = luci.http.formvalue("id")
	local key = luci.http.formvalue("key")
	if id and id ~= "" and key and key ~= "" then
		uci:set(appname, id, "enable_autoswitch", "1")
		local new_list = uci:get(appname, id, "autoswitch_backup_node") or {}
		for i = #new_list, 1, -1 do
			if (uci:get(appname, new_list[i], "remarks") or ""):find(key) then
				table.remove(new_list, i)
			end
		end
		uci:set_list(appname, id, "autoswitch_backup_node", new_list)
		api.uci_save(uci, appname)
	end
	luci.http.redirect(api.url("socks_config", id))
end

local function url_encode(str)
	if not str then return "" end
	str = tostring(str)
	return (str:gsub("([^%w%-_%.~])", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function fmt_host(addr)
	if not addr then return "" end
	if addr:find(":") and not addr:match("^%[.*%]$") then
		return "[" .. addr .. "]"
	end
	return addr
end

local function build_node_share_url(s)
	if not s then return nil, "节点不存在" end
	local proto = (s.protocol or ""):lower()
	local ntype = s.type or ""
	local addr = s.address or ""
	local port = s.port or ""
	local remarks = s.remarks or s[".name"] or ""

	if proto == "_balancing" then
		local list = s.balancing_node
		if type(list) == "string" then list = { list } end
		if type(list) ~= "table" or #list == 0 then
			return nil, "该负载均衡节点未配置子节点"
		end
		local urls = {}
		for _, cid in ipairs(list) do
			local cs = uci:get_all(appname, cid)
			local u = build_node_share_url(cs)
			if u and u ~= "" then urls[#urls + 1] = u end
		end
		if #urls == 0 then return nil, "子节点无可导出链接" end
		return table.concat(urls, "\n")
	end

	if proto == "_shunt" or addr == "" or port == "" then
		return nil, "该节点类型为分流/聚合节点或缺少地址端口，无法导出单个 URL"
	end

	local function add_param(tbl, k, v)
		if v and tostring(v) ~= "" then
			tbl[#tbl + 1] = k .. "=" .. url_encode(v)
		end
	end

	if proto == "vless" then
		local uuid = s.uuid or ""
		local params = {}
		add_param(params, "encryption", s.encryption or "none")
		if s.flow and s.flow ~= "" then add_param(params, "flow", s.flow) end

		local security = "none"
		if s.reality == "1" then
			security = "reality"
		elseif s.tls == "1" then
			security = "tls"
		end
		add_param(params, "security", security)

		if security == "tls" or security == "reality" then
			add_param(params, "sni", s.tls_serverName)
			if s.alpn and s.alpn ~= "" and s.alpn ~= "default" then add_param(params, "alpn", s.alpn) end
			if s.utls == "1" and s.fingerprint and s.fingerprint ~= "" then add_param(params, "fp", s.fingerprint) end
			if security == "tls" and s.tls_allowInsecure == "1" then add_param(params, "allowInsecure", "1") end
			if security == "reality" then
				add_param(params, "pbk", s.reality_publicKey)
				add_param(params, "sid", s.reality_shortId)
				add_param(params, "spx", s.reality_spiderX)
			end
		end

		local tr = s.transport or "tcp"
		if tr == "raw" then tr = "tcp" end
		add_param(params, "type", tr)
		if tr == "ws" then
			add_param(params, "host", s.ws_host)
			add_param(params, "path", s.ws_path or "/")
		elseif tr == "httpupgrade" then
			add_param(params, "host", s.httpupgrade_host)
			add_param(params, "path", s.httpupgrade_path or "/")
		elseif tr == "xhttp" or tr == "splithttp" then
			add_param(params, "host", s.xhttp_host or s.splithttp_host)
			add_param(params, "path", s.xhttp_path or s.splithttp_path or "/")
			add_param(params, "mode", s.xhttp_mode)
		elseif tr == "grpc" then
			add_param(params, "serviceName", s.grpc_serviceName)
			if s.grpc_mode and s.grpc_mode ~= "" then add_param(params, "mode", s.grpc_mode) end
		elseif tr == "h2" then
			add_param(params, "host", s.h2_host)
			add_param(params, "path", s.h2_path or "/")
		elseif tr == "kcp" then
			add_param(params, "headerType", s.mkcp_guise)
			add_param(params, "seed", s.mkcp_seed)
		elseif tr == "tcp" and s.tcp_guise == "http" then
			add_param(params, "headerType", "http")
			add_param(params, "host", s.tcp_guise_http_host)
			add_param(params, "path", s.tcp_guise_http_path)
		end

		return string.format("vless://%s@%s:%s?%s#%s",
			url_encode(uuid), fmt_host(addr), port, table.concat(params, "&"), url_encode(remarks))

	elseif proto == "vmess" then
		local tr = s.transport or "tcp"
		if tr == "raw" then tr = "tcp" end
		local host, path, gtype = "", "", "none"
		if tr == "ws" then
			host = s.ws_host or ""
			path = s.ws_path or "/"
		elseif tr == "h2" then
			host = s.h2_host or ""
			path = s.h2_path or "/"
		elseif tr == "grpc" then
			path = s.grpc_serviceName or ""
			gtype = s.grpc_mode or "gun"
		elseif tr == "httpupgrade" then
			host = s.httpupgrade_host or ""
			path = s.httpupgrade_path or "/"
		elseif tr == "tcp" and s.tcp_guise == "http" then
			gtype = "http"
			host = s.tcp_guise_http_host or ""
			path = s.tcp_guise_http_path or "/"
		end
		local obj = {
			v = "2",
			ps = remarks,
			add = addr,
			port = tostring(port),
			id = s.uuid or "",
			aid = tostring(s.alter_id or 0),
			scy = s.security or "auto",
			net = tr,
			type = gtype,
			host = host,
			path = path,
			tls = (s.tls == "1") and "tls" or "",
			sni = s.tls_serverName or "",
			alpn = (s.alpn and s.alpn ~= "default") and s.alpn or "",
			fp = (s.utls == "1") and (s.fingerprint or "") or ""
		}
		local json = require "luci.jsonc"
		return "vmess://" .. nixio.bin.b64encode(json.stringify(obj))

	elseif proto == "trojan" or ntype == "Trojan-Plus" then
		local params = {}
		local security = (s.reality == "1") and "reality" or ((s.tls == "0") and "none" or "tls")
		add_param(params, "security", security)
		add_param(params, "sni", s.tls_serverName)
		if s.tls_allowInsecure == "1" then add_param(params, "allowInsecure", "1") end
		local tr = s.transport or "tcp"
		if tr == "raw" then tr = "tcp" end
		add_param(params, "type", tr)
		if tr == "ws" then
			add_param(params, "host", s.ws_host)
			add_param(params, "path", s.ws_path or "/")
		elseif tr == "grpc" then
			add_param(params, "serviceName", s.grpc_serviceName)
		end
		return string.format("trojan://%s@%s:%s?%s#%s",
			url_encode(s.password or ""), fmt_host(addr), port, table.concat(params, "&"), url_encode(remarks))

	elseif proto == "shadowsocks" or ntype == "SS" or ntype == "SS-Rust" then
		local method = s.method or s.ss_method or ""
		local pwd = s.password or ""
		local userinfo = nixio.bin.b64encode(method .. ":" .. pwd)
		return string.format("ss://%s@%s:%s#%s", userinfo, fmt_host(addr), port, url_encode(remarks))

	elseif proto == "hysteria2" or ntype == "Hysteria2" then
		local pwd = s.hysteria2_auth_password or s.password or ""
		local params = {}
		add_param(params, "sni", s.tls_serverName)
		if s.tls_allowInsecure == "1" then add_param(params, "insecure", "1") end
		if s.hysteria2_obfs_type and s.hysteria2_obfs_type ~= "" then
			add_param(params, "obfs", s.hysteria2_obfs_type)
			add_param(params, "obfs-password", s.hysteria2_obfs_password)
		elseif s.hysteria2_obfs and s.hysteria2_obfs ~= "" then
			add_param(params, "obfs", "salamander")
			add_param(params, "obfs-password", s.hysteria2_obfs)
		end
		local q = (#params > 0) and ("?" .. table.concat(params, "&")) or ""
		return string.format("hysteria2://%s@%s:%s%s#%s",
			url_encode(pwd), fmt_host(addr), port, q, url_encode(remarks))

	elseif proto == "tuic" then
		local params = {}
		add_param(params, "sni", s.tls_serverName)
		add_param(params, "congestion_control", s.tuic_congestion_control)
		if s.tls_allowInsecure == "1" then add_param(params, "allow_insecure", "1") end
		local q = (#params > 0) and ("?" .. table.concat(params, "&")) or ""
		return string.format("tuic://%s:%s@%s:%s%s#%s",
			url_encode(s.uuid or ""), url_encode(s.password or ""), fmt_host(addr), port, q, url_encode(remarks))

	elseif proto == "socks" or proto == "http" then
		local auth = ""
		if s.username and s.username ~= "" then
			auth = url_encode(s.username) .. ":" .. url_encode(s.password or "") .. "@"
		end
		return string.format("%s://%s%s:%s#%s", proto, auth, fmt_host(addr), port, url_encode(remarks))
	end

	return nil, "暂不支持导出此协议类型: " .. tostring(ntype) .. " / " .. tostring(proto)
end

function export_node_url()
	local id = luci.http.formvalue("id")
	if not id or id == "" then
		http_write_json({ code = 1, msg = "缺少节点 ID" })
		return
	end
	local s = uci:get_all(appname, id)
	local url, err = build_node_share_url(s)
	if url then
		http_write_json({ code = 0, name = (s and s.remarks) or id, url = url })
	else
		http_write_json({ code = 1, msg = err or "导出失败" })
	end
end

function get_node_conns()
	local remote_estab = {}
	local local_estab = {}

	local function norm_addr_port(ap)
		if not ap then return nil, nil end
		ap = ap:gsub("^::ffff:", "")
		local ip, port = ap:match("^%[?([^%]]+)%]?:(%d+)$")
		return ip, port
	end

	local ns = luci.sys.exec("netstat -tn 2>/dev/null") or ""
	for line in ns:gmatch("[^\r\n]+") do
		if line:find("ESTABLISHED", 1, true) then
			local cols = {}
			for tok in line:gmatch("%S+") do cols[#cols + 1] = tok end
			if #cols >= 6 then
				local _, lport = norm_addr_port(cols[4])
				local rip, rport = norm_addr_port(cols[5])
				if lport then
					local_estab[lport] = (local_estab[lport] or 0) + 1
				end
				if rip and rport then
					local k = rip .. ":" .. rport
					remote_estab[k] = (remote_estab[k] or 0) + 1
				end
			end
		end
	end

	local log_counts = {}
	local log_total_all = 0
	local logf = io.open("/tmp/etc/passwall/acl/default/TCP.log", "r")
	if logf then
		local sz = logf:seek("end") or 0
		if sz > 524288 then
			logf:seek("set", sz - 524288)
			logf:read("*l")
		else
			logf:seek("set", 0)
		end
		for line in logf:lines() do
			if line:find(" accepted ", 1, true) then
				log_total_all = log_total_all + 1
				local nid = line:match("%-> blc%-([%w_%-]+):")
				if not nid then
					nid = line:match("%-> ([%w_%-]+)%]")
				end
				if nid and nid ~= "direct" and nid ~= "blackhole" then
					log_counts[nid] = (log_counts[nid] or 0) + 1
				end
			end
		end
		logf:close()
	end

	local redir_port = "1041"
	local cfgf = io.open("/tmp/etc/passwall/acl/default/TCP_UDP_SOCKS.json", "r")
	if cfgf then
		local txt = cfgf:read("*a") or ""
		cfgf:close()
		local p = txt:match('"tag"%s*:%s*"tcp_redir".-"port"%s*:%s*(%d+)') or txt:match('"port"%s*:%s*(%d+).-"tag"%s*:%s*"tcp_redir"')
		if p then redir_port = p end
	end

	local dns_cache = {}
	local function resolve_ips(addr)
		if not addr or addr == "" then return {} end
		if addr:match("^%d+%.%d+%.%d+%.%d+$") or addr:find(":") then
			return { addr }
		end
		if dns_cache[addr] then return dns_cache[addr] end
		local ips = {}
		local seen = {}
		local ok, res = pcall(nixio.getaddrinfo, addr)
		if ok and type(res) == "table" then
			for _, item in ipairs(res) do
				if item.address and not seen[item.address] then
					seen[item.address] = true
					ips[#ips + 1] = item.address
				end
			end
		end
		dns_cache[addr] = ips
		return ips
	end

	local nodes = {}
	uci:foreach(appname, "nodes", function(s)
		nodes[s[".name"]] = s
	end)

	local cur_tcp = uci:get(appname, "@global[0]", "tcp_node") or ""
	local result = {}

	for id, s in pairs(nodes) do
		local proto = s.protocol or ""
		if proto ~= "_balancing" and proto ~= "_shunt" then
			local active = 0
			local addr = s.address or ""
			local port = s.port and tostring(s.port) or ""
			if addr ~= "" and port ~= "" then
				for _, ip in ipairs(resolve_ips(addr)) do
					active = active + (remote_estab[ip .. ":" .. port] or 0)
				end
			end
			result[id] = {
				active = active,
				total = log_counts[id] or 0,
				is_group = false
			}
		end
	end

	for id, s in pairs(nodes) do
		local proto = s.protocol or ""
		if proto == "_balancing" or proto == "_shunt" then
			local sub_active = 0
			local sub_total = 0
			if proto == "_balancing" then
				local list = s.balancing_node
				if type(list) == "string" then list = { list } end
				if type(list) == "table" then
					for _, cid in ipairs(list) do
						if result[cid] then
							sub_active = sub_active + (result[cid].active or 0)
							sub_total = sub_total + (result[cid].total or 0)
						end
					end
				end
			else
				for cid, info in pairs(result) do
					if not info.is_group then
						sub_active = sub_active + (info.active or 0)
						sub_total = sub_total + (info.total or 0)
					end
				end
			end
			local client_conns = (cur_tcp == id) and (local_estab[redir_port] or 0) or 0
			result[id] = {
				active = (cur_tcp == id) and client_conns or sub_active,
				sub_active = sub_active,
				total = (sub_total > 0) and sub_total or ((cur_tcp == id) and log_total_all or 0),
				is_group = true
			}
		end
	end

	http_write_json(result)
end

function get_now_use_node()
	local path = "/tmp/etc/passwall/acl/default"
	local e = {}
	local tcp_node = api.get_cache_var("ACL_GLOBAL_TCP_node")
	if tcp_node then
		e["TCP"] = tcp_node
	end
	local udp_node = api.get_cache_var("ACL_GLOBAL_UDP_node")
	if udp_node then
		e["UDP"] = udp_node
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

local function format_xray_log_cn(raw)
	local now = os.time()
	local utc_t = os.date("!*t", now)
	local tz_offset = os.difftime(now, os.time(utc_t))

	local shift = 0
	if tz_offset ~= 0 then
		local last_ts = nil
		for y, mo, d, h, mi, se in raw:gmatch("(%d%d%d%d)/(%d%d)/(%d%d) (%d%d):(%d%d):(%d%d) ") do
			local ts = os.time({
				year = tonumber(y), month = tonumber(mo), day = tonumber(d),
				hour = tonumber(h), min = tonumber(mi), sec = tonumber(se)
			})
			if ts then last_ts = ts end
		end
		if last_ts and math.abs(now - (last_ts + tz_offset)) < math.abs(now - last_ts) then
			shift = tz_offset
		end
	end

	local function esc(str)
		return (str:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
	end

	local function to_local_time(y, mo, d, h, mi, se)
		local ts = os.time({
			year = tonumber(y), month = tonumber(mo), day = tonumber(d),
			hour = tonumber(h), min = tonumber(mi), sec = tonumber(se)
		})
		if ts then
			return os.date("%Y/%m/%d %H:%M:%S", ts + shift)
		end
		return string.format("%s/%s/%s %s:%s:%s", y, mo, d, h, mi, se)
	end

	local function translate_tag(tag)
		if tag == "tcp_redir" then return "TCP透明代理" end
		if tag == "udp_redir" then return "UDP透明代理" end
		if tag == "tproxy" then return "TPROXY透明代理" end
		if tag == "direct" then return '<span style="color:#2e7d32;font-weight:bold;">直连</span>' end
		if tag == "blackhole" then return '<span style="color:#d32f2f;font-weight:bold;">拦截</span>' end
		tag = tag:gsub("^blc%-[%w_%-]+:", "负载均衡节点: ")
		tag = tag:gsub("^socks%-in", "SOCKS入站")
		return tag
	end

	local out = {}
	for line in (raw .. "\n"):gmatch("(.-)\r?\n") do
		if line ~= "" then
			local l = esc(line)
			l = l:gsub("^(%d%d%d%d)/(%d%d)/(%d%d) (%d%d):(%d%d):(%d%d) ", function(y, mo, d, h, mi, se)
				return '<span style="color:#888;">' .. to_local_time(y, mo, d, h, mi, se) .. '</span> '
			end)

			if l:match("^Xray ([%d%.]+)") then
				local ver = l:match("^Xray ([%d%.]+)")
				l = '<strong style="color:#0066cc;">Xray 代理内核 v' .. ver .. '（OpenWrt）</strong>'
			elseif l:match("^A unified platform for anti%-censorship") then
				l = '<span style="color:#2e7d32;">代理内核已启动</span>'
			elseif l:find(" accepted ") or l:find(" rejected ") then
				l = l:gsub(" from ([^ ]+) accepted ([a-z]+):([^ ]+) %[(.-) %-&gt; (.-)%]", function(src, pr, dst, tin, tout)
					return ' 数据来源 <strong>' .. src .. '</strong> <span style="color:#2e7d32;font-weight:bold;">放行到</span> ' ..
						pr:upper() .. ' <span style="color:#005a9e;">' .. dst .. '</span> [' ..
						translate_tag(tin) .. ' → ' .. translate_tag(tout) .. ']'
				end)
				l = l:gsub(" from ([^ ]+) accepted ([a-z]+):([^ ]+)", function(src, pr, dst)
					return ' 数据来源 <strong>' .. src .. '</strong> <span style="color:#2e7d32;font-weight:bold;">放行到</span> ' ..
						pr:upper() .. ' <span style="color:#005a9e;">' .. dst .. '</span>'
				end)
				l = l:gsub(" from ([^ ]+) rejected ", ' 数据来源 <strong>%1</strong> <span style="color:#d32f2f;font-weight:bold;">拒绝</span> ')
			end

			l = l:gsub("%[Info%]", '<span style="color:#0077cc;font-weight:bold;">[信息]</span>')
			l = l:gsub("%[Warning%]", '<span style="color:#d97706;font-weight:bold;">[警告]</span>')
			l = l:gsub("%[Error%]", '<span style="color:#d32f2f;font-weight:bold;">[错误]</span>')
			l = l:gsub("%[Debug%]", '<span style="color:#888;">[调试]</span>')

			l = l:gsub("infra/conf/serial: Reading config: &amp;%{Name:(.-) Format:(.-)%}", "加载配置：%1（格式：%2）")
			l = l:gsub("common/errors: This feature WebSocket transport %(with ALPN http/1%.1, etc%.%) is deprecated and being migrated to XHTTP H2 &amp; H3%. Please update your config%(s%) according to release note and documentation before removal%.", "提示：WebSocket 传输方式在新版 Xray 中已标记为过时（不影响当前正常使用）")
			l = l:gsub('common/errors: This feature "host" in "headers" is deprecated and being migrated to independent "host"%. Please update your config%(s%) according to release note and documentation before removal%.', "提示：WebSocket headers 中的 host 写法已标记为过时（PassWall 自动生成，不影响当前正常使用）")
			l = l:gsub("failed to handler mux client connection", "多路复用连接处理失败")
			l = l:gsub("failed to process outbound traffic", "出站流量处理失败")
			l = l:gsub("failed to read response header", "读取远端响应头失败")
			l = l:gsub("failed to dial to", "连接远端失败")
			l = l:gsub("connection reset by peer", "连接被远端重置")
			l = l:gsub("i/o timeout", "读写超时")
			l = l:gsub("context deadline exceeded", "连接超时")
			l = l:gsub("broken pipe", "连接中断")
			l = l:gsub("unexpected EOF", "连接意外断开 (EOF)")
			l = l:gsub("use of closed network connection", "网络连接已关闭")

			out[#out + 1] = l
		end
	end

	return '<!DOCTYPE html><html><head><meta charset="utf-8" /><title>PassWall 运行日志</title>' ..
		'<style>body{font-family:Consolas,"Microsoft YaHei",monospace;font-size:13px;line-height:1.75;color:#222;background:#fafafa;padding:12px 16px;margin:0;} .log-line{border-bottom:1px dashed #ececec;padding:2px 0;word-break:break-all;}</style>' ..
		'</head><body><div class="log-line">' .. table.concat(out, '</div><div class="log-line">') .. '</div></body></html>'
end

function get_redir_log()
	local name = luci.http.formvalue("name")
	local proto = luci.http.formvalue("proto")
	local path = "/tmp/etc/passwall/acl/" .. name
	proto = proto:upper()
	if proto == "UDP" and (uci:get(appname, "@global[0]", "udp_node") or "nil") == "tcp" and not fs.access(path .. "/" .. proto .. ".log") then
		proto = "TCP"
	end
	if fs.access(path .. "/" .. proto .. ".log") then
		local content = luci.sys.exec("cat ".. path .. "/" .. proto .. ".log")
		luci.http.prepare_content("text/html; charset=utf-8")
		luci.http.write(format_xray_log_cn(content))
	else
		luci.http.prepare_content("text/html; charset=utf-8")
		luci.http.write(string.format("<script>alert('%s');window.close();</script>", i18n.translate("Not enabled log")))
	end
end

function get_socks_log()
	local name = luci.http.formvalue("name")
	local path = "/tmp/etc/passwall/SOCKS_" .. name .. ".log"
	if fs.access(path) then
		local content = luci.sys.exec("cat ".. path)
		content = content:gsub("\n", "<br />")
		luci.http.write(content)
	else
		luci.http.write(string.format("<script>alert('%s');window.close();</script>", i18n.translate("Not enabled log")))
	end
end

function get_chinadns_log()
	local flag = luci.http.formvalue("flag")
	local path = "/tmp/etc/passwall/acl/" .. flag .. "/chinadns_ng.log"
	if fs.access(path) then
		local content = luci.sys.exec("cat ".. path)
		luci.http.prepare_content("text/html; charset=utf-8")
		luci.http.write(format_xray_log_cn(content))
	else
		luci.http.prepare_content("text/html; charset=utf-8")
		luci.http.write(string.format("<script>alert('%s');window.close();</script>", i18n.translate("Not enabled log")))
	end
end

function get_log()
	-- luci.sys.exec("[ -f /tmp/log/passwall.log ] && sed '1!G;h;$!d' /tmp/log/passwall.log > /tmp/log/passwall_show.log")
	luci.http.write(luci.sys.exec("[ -f '/tmp/log/passwall.log' ] && cat /tmp/log/passwall.log"))
end

function clear_log()
	luci.sys.call("echo '' > /tmp/log/passwall.log")
end

function index_status()
	local e = {}
	local dns_shunt = uci:get(appname, "@global[0]", "dns_shunt") or "dnsmasq"
	if dns_shunt == "smartdns" then
		e.dns_mode_status = luci.sys.call("pidof smartdns >/dev/null") == 0
	elseif dns_shunt == "chinadns-ng" then
		e.dns_mode_status = luci.sys.call("/bin/busybox top -bn1 | grep -v 'grep' | grep '/tmp/etc/passwall/bin/' | grep 'default' | grep 'chinadns_ng' >/dev/null") == 0
	else
		e.dns_mode_status = luci.sys.call("netstat -apn | grep ':15353 ' >/dev/null") == 0
	end

	e.haproxy_status = luci.sys.call(string.format("/bin/busybox top -bn1 | grep -v grep | grep '%s/bin/' | grep haproxy >/dev/null", appname)) == 0
	e["tcp_node_status"] = luci.sys.call("/bin/busybox top -bn1 | grep -v 'grep' | grep '/tmp/etc/passwall/bin/' | grep 'default' | grep 'TCP' >/dev/null") == 0

	if (uci:get(appname, "@global[0]", "udp_node") or "nil") == "tcp" then
		e["udp_node_status"] = e["tcp_node_status"]
	else
		e["udp_node_status"] = luci.sys.call("/bin/busybox top -bn1 | grep -v 'grep' | grep '/tmp/etc/passwall/bin/' | grep 'default' | grep 'UDP' >/dev/null") == 0
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

function haproxy_status()
	local e = luci.sys.call(string.format("/bin/busybox top -bn1 | grep -v grep | grep '%s/bin/' | grep haproxy >/dev/null", appname)) == 0
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

function socks_status()
	local e = {}
	local index = luci.http.formvalue("index")
	local id = luci.http.formvalue("id")
	e.index = index
	e.socks_status = luci.sys.call(string.format("/bin/busybox top -bn1 | grep -v 'grep' | grep '/tmp/etc/passwall/bin/' | grep -v '_acl_' | grep '%s' | grep 'SOCKS_' > /dev/null", id)) == 0
	local use_http = uci:get(appname, id, "http_port") or 0
	e.use_http = 0
	if tonumber(use_http) > 0 then
		e.use_http = 1
		e.http_status = luci.sys.call(string.format("/bin/busybox top -bn1 | grep -v 'grep' | grep '/tmp/etc/passwall/bin/' | grep -v '_acl_' | grep '%s' | grep -E 'HTTP_|HTTP2SOCKS' > /dev/null", id)) == 0
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

function connect_status()
	local e = {}
	e.use_time = ""
	local url = luci.http.formvalue("url")
	local baidu = string.find(url, "baidu")
	local chn_list = uci:get(appname, "@global[0]", "chn_list") or "direct"
	local gfw_list = uci:get(appname, "@global[0]", "use_gfw_list") or "1"
	local proxy_mode = uci:get(appname, "@global[0]", "tcp_proxy_mode") or "proxy"
	local socks_server = api.get_cache_var("GLOBAL_TCP_SOCKS_server")

	-- 兼容 curl 8.6 time_starttransfer 错误
	local curl_ver = api.get_bin_version_cache("/usr/bin/curl", "-V 2>/dev/null | head -n 1 | awk '{print $2}' | cut -d. -f1,2 | tr -d ' \n'") or "0"
	url = (curl_ver == "8.6") and "-w %{http_code}:%{time_appconnect} https://" .. url
		or "-w %{http_code}:%{time_starttransfer} http://" .. url

	if socks_server and socks_server ~= "" then
		if (chn_list == "proxy" and gfw_list == "0" and proxy_mode ~= "proxy" and baidu ~= nil) or (chn_list == "0" and gfw_list == "0" and proxy_mode == "proxy") then
		-- 中国列表+百度 or 全局
			url = "-x socks5h://" .. socks_server .. " " .. url
		elseif baidu == nil then
		-- 其他代理模式+百度以外网站
			url = "-x socks5h://" .. socks_server .. " " .. url
		end
	end
	local result = luci.sys.exec('/usr/bin/curl --connect-timeout 3 -o /dev/null -I -sk ' .. url)
	local code = tonumber(luci.sys.exec("echo -n '" .. result .. "' | awk -F ':' '{print $1}'") or "0")
	if code ~= 0 then
		local use_time = luci.sys.exec("echo -n '" .. result .. "' | awk -F ':' '{print $2}'")
		if use_time:find("%.") then
			e.use_time = string.format("%.2f", use_time * 1000)
		else
			e.use_time = string.format("%.2f", use_time / 1000)
		end
		e.ping_type = "curl"
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

function ping_node()
	local index = luci.http.formvalue("index")
	local address = luci.http.formvalue("address")
	local port = luci.http.formvalue("port")
	local type = luci.http.formvalue("type") or "icmp"
	local e = {}
	e.index = index
	if type == "tcping" and luci.sys.exec("echo -n $(command -v tcping)") ~= "" then
		if api.is_ipv6(address) then
			address = api.get_ipv6_only(address)
		end
		e.ping = luci.sys.exec(string.format("echo -n $(tcping -q -c 1 -i 1 -t 2 -p %s %s 2>&1 | grep -o 'time=[0-9]*' | awk -F '=' '{print $2}') 2>/dev/null", port, address))
	else
		e.ping = luci.sys.exec("echo -n $(ping -c 1 -W 1 %q 2>&1 | grep -o 'time=[0-9]*' | awk -F '=' '{print $2}') 2>/dev/null" % address)
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

function urltest_node()
	local index = luci.http.formvalue("index")
	local id = luci.http.formvalue("id")
	local e = {}
	e.index = index
	local result = luci.sys.exec(string.format("/usr/share/passwall/test.sh url_test_node %s %s", id, "urltest_node"))
	local code = tonumber(luci.sys.exec("echo -n '" .. result .. "' | awk -F ':' '{print $1}'") or "0")
	if code ~= 0 then
		local use_time = luci.sys.exec("echo -n '" .. result .. "' | awk -F ':' '{print $2}'")
		if use_time:find("%.") then
			e.use_time = string.format("%.2f", use_time * 1000)
		else
			e.use_time = string.format("%.2f", use_time / 1000)
		end
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end

function set_node()
	local protocol = luci.http.formvalue("protocol")
	local section = luci.http.formvalue("section")
	uci:set(appname, "@global[0]", protocol .. "_node", section)
	api.uci_save(uci, appname, true, true)
	luci.http.redirect(api.url("log"))
end

function copy_node()
	local section = luci.http.formvalue("section")
	local uuid = api.gen_short_uuid()
	uci:section(appname, "nodes", uuid)
	for k, v in pairs(uci:get_all(appname, section)) do
		local filter = k:find("%.")
		if filter and filter == 1 then
		else
			xpcall(function()
				uci:set(appname, uuid, k, v)
			end,
			function(e)
			end)
		end
	end
	uci:delete(appname, uuid, "add_from")
	uci:set(appname, uuid, "add_mode", 1)
	api.uci_save(uci, appname)
	luci.http.redirect(api.url("node_config", uuid))
end

function clear_all_nodes()
	uci:set(appname, '@global[0]', "enabled", "0")
	uci:delete(appname, '@global[0]', "tcp_node")
	uci:delete(appname, '@global[0]', "udp_node")
	uci:foreach(appname, "socks", function(t)
		uci:delete(appname, t[".name"])
		uci:set_list(appname, t[".name"], "autoswitch_backup_node", {})
	end)
	uci:foreach(appname, "haproxy_config", function(t)
		uci:delete(appname, t[".name"])
	end)
	uci:foreach(appname, "acl_rule", function(t)
		uci:delete(appname, t[".name"], "tcp_node")
		uci:delete(appname, t[".name"], "udp_node")
	end)
	uci:foreach(appname, "nodes", function(node)
		uci:delete(appname, node['.name'])
	end)

	api.uci_save(uci, appname, true)
	luci.sys.call("/etc/init.d/" .. appname .. " stop")
end

function delete_select_nodes()
	local ids = luci.http.formvalue("ids")
	string.gsub(ids, '[^' .. "," .. ']+', function(w)
		if (uci:get(appname, "@global[0]", "tcp_node") or "") == w then
			uci:delete(appname, '@global[0]', "tcp_node")
		end
		if (uci:get(appname, "@global[0]", "udp_node") or "") == w then
			uci:delete(appname, '@global[0]', "udp_node")
		end
		uci:foreach(appname, "socks", function(t)
			if t["node"] == w then
				uci:delete(appname, t[".name"])
			end
			local auto_switch_node_list = uci:get(appname, t[".name"], "autoswitch_backup_node") or {}
			for i = #auto_switch_node_list, 1, -1 do
				if w == auto_switch_node_list[i] then
					table.remove(auto_switch_node_list, i)
				end
			end
			uci:set_list(appname, t[".name"], "autoswitch_backup_node", auto_switch_node_list)
		end)
		uci:foreach(appname, "haproxy_config", function(t)
			if t["lbss"] == w then
				uci:delete(appname, t[".name"])
			end
		end)
		uci:foreach(appname, "acl_rule", function(t)
			if t["tcp_node"] == w then
				uci:delete(appname, t[".name"], "tcp_node")
			end
			if t["udp_node"] == w then
				uci:delete(appname, t[".name"], "udp_node")
			end
		end)
		uci:foreach(appname, "nodes", function(t)
			if t["preproxy_node"] == w then
				uci:delete(appname, t[".name"], "preproxy_node")
				uci:delete(appname, t[".name"], "chain_proxy")
			end
			if t["to_node"] == w then
				uci:delete(appname, t[".name"], "to_node")
				uci:delete(appname, t[".name"], "chain_proxy")
			end
		end)
		uci:delete(appname, w)
	end)
	api.uci_save(uci, appname, true)
	luci.sys.call("/etc/init.d/" .. appname .. " restart > /dev/null 2>&1 &")
end

function update_rules()
	local update = luci.http.formvalue("update")
	luci.sys.call("lua /usr/share/passwall/rule_update.lua log '" .. update .. "' > /dev/null 2>&1 &")
	http_write_json()
end

function server_user_status()
	local e = {}
	e.index = luci.http.formvalue("index")
	e.status = luci.sys.call(string.format("/bin/busybox top -bn1 | grep -v 'grep' | grep '%s/bin/' | grep -i '%s' >/dev/null", appname .. "_server", luci.http.formvalue("id"))) == 0
	http_write_json(e)
end

function server_user_log()
	local id = luci.http.formvalue("id")
	if fs.access("/tmp/etc/passwall_server/" .. id .. ".log") then
		local content = luci.sys.exec("cat /tmp/etc/passwall_server/" .. id .. ".log")
		content = content:gsub("\n", "<br />")
		luci.http.write(content)
	else
		luci.http.write(string.format("<script>alert('%s');window.close();</script>", i18n.translate("Not enabled log")))
	end
end

function server_get_log()
	luci.http.write(luci.sys.exec("[ -f '/tmp/log/passwall_server.log' ] && cat /tmp/log/passwall_server.log"))
end

function server_clear_log()
	luci.sys.call("echo '' > /tmp/log/passwall_server.log")
end

function app_check()
	local json = api.to_check_self()
	http_write_json(json)
end

function com_check(comname)
	local json = api.to_check("",comname)
	http_write_json(json)
end

function com_update(comname)
	local json = nil
	local task = http.formvalue("task")
	if task == "extract" then
		json = api.to_extract(comname, http.formvalue("file"), http.formvalue("subfix"))
	elseif task == "move" then
		json = api.to_move(comname, http.formvalue("file"))
	else
		json = api.to_download(comname, http.formvalue("url"), http.formvalue("size"))
	end

	http_write_json(json)
end

function read_rulelist()
	local rule_type = http.formvalue("type")
	local rule_path
	if rule_type == "gfw" then
		rule_path = "/usr/share/passwall/rules/gfwlist"
	elseif rule_type == "chn" then
		rule_path = "/usr/share/passwall/rules/chnlist"
	elseif rule_type == "chnroute" then
		rule_path = "/usr/share/passwall/rules/chnroute"
	else
		http.status(400, "Invalid rule type")
		return
	end
	if fs.access(rule_path) then
		http.prepare_content("text/plain")
		http.write(fs.readfile(rule_path))
	end
end

function create_backup()
	local backup_files = {
		"/etc/config/passwall",
		"/etc/config/passwall_server",
		"/usr/share/passwall/rules/block_host",
		"/usr/share/passwall/rules/block_ip",
		"/usr/share/passwall/rules/direct_host",
		"/usr/share/passwall/rules/direct_ip",
		"/usr/share/passwall/rules/proxy_host",
		"/usr/share/passwall/rules/proxy_ip"
	}
	local date = os.date("%y%m%d%H%M")
	local tar_file = "/tmp/passwall-" .. date .. "-backup.tar.gz"
	fs.remove(tar_file)
	local cmd = "tar -czf " .. tar_file .. " " .. table.concat(backup_files, " ")
	api.sys.call(cmd)
	http.header("Content-Disposition", "attachment; filename=passwall-" .. date .. "-backup.tar.gz")
	http.header("X-Backup-Filename", "passwall-" .. date .. "-backup.tar.gz")
	http.prepare_content("application/octet-stream")
	http.write(fs.readfile(tar_file))
	fs.remove(tar_file)
end
