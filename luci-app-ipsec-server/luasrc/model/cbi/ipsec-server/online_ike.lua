local fs = require "nixio.fs"

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- 解析 `ipsec statusall`，提取已建立的 IKEv1 / IKEv2 连接
local function parse_sas()
	local out = luci.sys.exec("ipsec statusall 2>/dev/null") or ""
	local list, by = {}, {}
	for line in out:gmatch("[^\r\n]+") do
		local name, inst, rest = line:match("^%s*(%S+)%[(%d+)%]:%s+ESTABLISHED%s+(.+)$")
		if name then
			local s = {
				name = name, inst = inst, since = rest,
				proto = name:match("IKEv1") and "IKEv1" or "IKEv2",
				user = "", remote = "", vip = "-", bytes = "-"
			}
			-- 格式: 本地地址[本地ID]...远端地址[远端ID]
			local right = rest:match("%.%.%.(.+)$") or rest
			s.user = right:match("%[([^%]]*)%]") or ""
			s.remote = right:match("^([%w%.:%-]+)") or ""
			list[#list + 1] = s
			by[name .. "[" .. inst .. "]"] = s
		else
			local n2, i2, body = line:match("^%s*(%S+)%{(%d+)%}:%s+(.+)$")
			local s = n2 and by[n2 .. "[" .. i2 .. "]"]
			if s then
				local bi = body:match("(%d+) bytes_i")
				local bo = body:match("(%d+) bytes_o")
				if bi then s.bytes = bi .. " / " .. (bo or "0") end
				local ts = body:match("===%s*([^%s]+)")
				if ts then s.vip = ts end
			end
		end
	end
	for _, s in ipairs(list) do
		s.since = trim((s.since or ""):match("^(.-),") or s.since or "")
		s.vip = (s.vip or ""):gsub("/32$", "")
		if s.vip == "" then s.vip = "-" end
		if s.user == "" then s.user = (s.remote ~= "" and s.remote) or "-" end
	end
	return list
end

local sas = parse_sas()

local DESC = "显示 strongSwan 当前的 IKEv1 / IKEv2 在线连接（数据来自 ipsec statusall）"

f = SimpleForm("ipsec_online")
f.reset = false
f.submit = false
f.description = DESC

if #sas == 0 then
	f.description = DESC ..
		'<div style="margin:26px 0;padding:36px 16px;text-align:center;' ..
		'background:#fafafa;border:1px dashed #d9d9d9;border-radius:8px;">' ..
		'<div style="font-size:15px;color:#666;">当前没有在线的 IPSec 用户</div>' ..
		'<div style="font-size:12px;color:#aaa;margin-top:8px;">' ..
		'手机连上 VPN 后刷新本页即可看到</div></div>'
else
	local t = f:section(Table, sas, "IPSec 在线用户")
	t:option(DummyValue, "name", "连接")
	t:option(DummyValue, "proto", "协议")
	t:option(DummyValue, "user", "用户/身份")
	t:option(DummyValue, "remote", "远端地址")
	t:option(DummyValue, "vip", "虚拟 IP")
	t:option(DummyValue, "since", "在线时长")
	t:option(DummyValue, "bytes", "流量 入/出 (字节)")
end

return f
