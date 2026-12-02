local sys = require "luci.sys"

m = Map("luci-app-ipsec-server", translate("IPSec VPN Server"))
m.template = "ipsec-server/ipsec-server_status"

s = m:section(TypedSection, "service")
s.anonymous = true

o = s:option(DummyValue, "ipsec-server_status", translate("Current Condition"))
o.rawhtml = true
o.cfgvalue = function(t, n)
	return '<font class="ipsec-server_status"></font>'
end

enabled = s:option(Flag, "enabled", "开启 IPsec 服务")
enabled.description = "启动/停止整个 IPsec 服务（IKEv1、IKEv2、L2TP 的总开关）。"
enabled.default = 0
enabled.rmempty = false

o = s:option(Flag, "ikev1_enable", "启用 IKEv1（Xauth PSK）")
o.description = "IKEv1 是经典 IPSec 协议，iOS/Android 内置 VPN 客户端使用；IPv6 需要 IKEv2 协议，要用 IPv6 时请同时勾选下方「启用 IKEv2」。"
o.default = 1
o.rmempty = false

clientip = s:option(Value, "clientip", translate("VPN Client IP"))
clientip.description = translate("VPN Client reserved started IP addresses with the same subnet mask, such as: 192.168.100.10/24")
clientip.datatype = "ip4addr"
clientip.optional = false
clientip.rmempty = false

secret = s:option(Value, "secret", translate("Secret Pre-Shared Key"))
secret.password = true

o = s:option(Flag, "ipv6_enable", "启用 IKEv2")
o.description = "IKEv2 是新一代 IPSec 协议，可单独启用（不依赖 IKEv1）；勾选后生成一条 IKEv2 双栈连接，也是 IPv6 必须使用的协议。"
o.default = 0
o.rmempty = false

o = s:option(Value, "ikev2_leftid", "IKEv2 服务器 ID（远程 ID）")
o.description = "作用：IKEv2 身份标识（对应 iPhone 的「远程 ID」），只用于双方认证匹配，不参与连接地址解析，也不需要能解析或打开。" ..
	"<br/>可填：合法域名（字母、数字、连字符、点；每段 1–63 字符，总长 ≤253；不能有空格、下划线、斜杠）；也可填 IPv4/IPv6 地址或邮箱格式。" ..
	"<br/>规则：所有客户端（IPv4/IPv6）必须填同一个值；「服务器」才填实际连接地址（如 izma669.x3322.net 或 izma669.dynv6.net）。" ..
	"<br/>例子1：izma669.dynv6.net（推荐，IPv4/IPv6 通用）；例子2：ikev2.izma669.net（中性身份，无需 DNS 记录）。" ..
	"<br/>留空时服务器身份为 IP，手机端需填服务器公网 IP。"
o.datatype = "string"
o.default = ""
o.placeholder = "izma669.dynv6.net"

o = s:option(DummyValue, "_iphone_tip", " ")
o.rawhtml = true
o.cfgvalue = function(t, n)
	return '<span style="color:#666;">iPhone 配置：类型 IKEv2；服务器 与 远程 ID 都填上面的域名；用户鉴定选「无」，关闭「使用证书」，密钥填上面的 PSK 密钥。</span>'
end

o = s:option(Value, "ipv6_clientip", "IPv6 客户端地址池")
o.description = "留空自动：默认 fd00:100::/64（独立 ULA 地址池，不与 LAN 冲突，由隧道路由回来）。"
o.datatype = "string"
o.default = ""
o.placeholder = "留空自动（fd00:100::/64）"

o = s:option(Value, "ipv6_dns", "IPv6 DNS 服务器")
o.description = "留空自动：使用路由器 LAN 的 IPv6 地址（dnsmasq 所在地址）。"
o.datatype = "string"
o.default = ""
o.placeholder = "留空自动（路由器 LAN IPv6）"

if sys.call("command -v xl2tpd > /dev/null") == 0 then
	o = s:option(DummyValue, "l2tp_status", "L2TP " .. translate("Current Condition"))
	o.rawhtml = true
	o.cfgvalue = function(t, n)
		return '<font class="l2tp_status"></font>'
	end

	o = s:option(Flag, "l2tp_enable", "启用 L2TP")
	o.description = "L2TP over IPsec 需要同时启用 IKEv1（因为它依赖 IKEv1 的 IPsec 传输模式）。"
	o.default = 0
	o.rmempty = false

	o = s:option(Value, "l2tp_localip", "L2TP " .. translate("Server IP"))
	o.description = translate("VPN Server IP address, such as: 192.168.101.1")
	o.datatype = "ip4addr"
	o.rmempty = true
	o.default = "192.168.101.1"
	o.placeholder = o.default

	o = s:option(Value, "l2tp_remoteip", "L2TP " .. translate("Client IP"))
	o.description = translate("VPN Client IP address range, such as: 192.168.101.10-20")
	o.rmempty = true
	o.default = "192.168.101.10-20"
	o.placeholder = o.default

	if sys.call("ls -L /usr/lib/ipsec/libipsec* 2>/dev/null >/dev/null") == 0 then
		o = s:option(DummyValue, "_o", " ")
		o.rawhtml = true
		o.cfgvalue = function(t, n)
			return string.format('<a style="color: red">%s</a>', translate("L2TP/IPSec is not compatible with kernel-libipsec, which will disable this module."))
		end
	end
end

return m
