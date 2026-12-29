-- SPDX-License-Identifier: GPL-3.0-only
-- ZeroTier LuCI Settings Model (ImmortalWrt-inspired for OpenWrt 19.07 Lua LuCI)

local m, s, o

m = Map("zerotier", translate("ZeroTier"),
	translate("ZeroTier 是一个开源、跨平台且易于使用的虚拟局域网 VPN。"))

-- Real-time service status bar
m:section(SimpleSection).template = "zerotier/zerotier_status"

-- Global configuration section
s = m:section(NamedSection, "global", "zerotier", translate("全局配置"))
s.anonymous = true
s.addremove = false

o = s:option(Flag, "enabled", translate("启用"))
o.default = "0"
o.rmempty = false

o = s:option(Value, "port", translate("监听端口"))
o.datatype = "port"
o.placeholder = "9993"
o.rmempty = true
o.description = translate("ZeroTier 监听端口（默认 9993，设为 0 表示随机端口）。")

o = s:option(Value, "secret", translate("客户端密钥"))
o.password = true
o.rmempty = true
o.placeholder = translate("留空将在首次启动时自动生成")

o = s:option(Value, "local_conf_path", translate("本地配置路径"),
	translate('可选配置文件 local.conf 的路径（请参阅 <a target="_blank" href="https://docs.zerotier.com/config/#local-configuration-options">官方文档</a>）。'))
o:value("/etc/zerotier.conf")
o.rmempty = true

o = s:option(Value, "config_path", translate("配置路径"),
	translate("持久配置目录（用于保留其他配置，例如 controller 或 moon 等）。"))
o:value("/etc/zerotier")
o.default = "/etc/zerotier"
o.rmempty = true

o = s:option(Flag, "copy_config_path", translate("复制配置目录"),
	translate("仅在填写配置路径时生效：复制持久配置目录的内容到内存中，而不是链接它，以避免写入闪存。"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "fw_allow_input", translate("允许入站流量"),
	translate("允许外部流量进入 ZeroTier 守护进程（自动在防火墙放行监听端口）。"))
o.default = "1"
o.rmempty = false

o = s:option(Flag, "protect_routes", translate("自动拦截冲突路由"),
	translate("强烈推荐开启：自动检测并移除 ZeroTier 官网下发的与本机 WAN/LAN 网段或默认网关冲突的托管路由，防止形成路由环路或导致全网断网。"))
o.default = "1"
o.rmempty = false

o = s:option(DummyValue, "_panel", translate("ZeroTier 管理中心"),
	translate("创建或管理您的 ZeroTier 网络，并允许客户端接入。"))
o.rawhtml = true
function o.cfgvalue()
	return '<input class="cbi-button cbi-button-apply" type="button" value="' ..
		luci.util.pcdata(translate("打开网站")) ..
		'" onclick="window.open(\'https://my.zerotier.com/network\', \'_blank\')" />'
end

-- Network configuration grid table (ImmortalWrt GridSection equivalent)
s = m:section(TypedSection, "network", translate("网络配置"),
	translate("可配置多个 ZeroTier 网络及独立的路由/防火墙策略。点击右侧「编辑」可设置具体的转发接口与伪装接口。"))
s.template = "cbi/tblsection"
s.anonymous = true
s.addremove = true
s.sortable = true
s.extedit = luci.dispatcher.build_url("admin", "vpn", "zerotier", "network", "%s")

o = s:option(Flag, "enabled", translate("启用"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "id", translate("网络 ID"))
o.rmempty = false
o.size = 18
o.validate = function(self, value)
	if not value or not value:match("^[%x]+$") or #value ~= 16 then
		return nil, translate("网络 ID 必须为 16 位十六进制字符")
	end
	return value:lower()
end

o = s:option(Flag, "allow_managed", translate("允许管理 IP/路由"))
o.default = "1"
o.rmempty = false

o = s:option(Flag, "allow_global", translate("允许全局 IP/路由"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "allow_default", translate("允许默认路由"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "allow_dns", translate("允许 DNS"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "fw_allow_input", translate("允许入站"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "fw_allow_forward", translate("允许转发"))
o.default = "0"
o.rmempty = false

o = s:option(Flag, "fw_allow_masq", translate("IP 动态伪装"))
o.default = "0"
o.rmempty = false

return m
