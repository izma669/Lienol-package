-- Copyright 2008 Yanira <forum-2008@email.de>
-- Licensed to the public under the Apache License 2.0.
-- mod by wulishui 20191205
-- mod by 2021-2022  sirpdboy  <herboy2008@gmail.com> https://github.com/sirpdboy/luci-app-cupsd

local m, s, o

m = Map("cupsd", translate("CUPS 打印服务器"))
m.description = '<font color="green">' .. translate("CUPS 是苹果公司开发的开源打印系统，支持通过网络共享 USB / 网络打印机。") .. '</font><br><a href="/cups.pdf" target="_blank">' .. translate("点击此处可浏览或下载《添加打印机教程》") .. '</a>'
m:section(SimpleSection).template = "cupsd_status"

s = m:section(TypedSection, "cupsd", translate("全局设置"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("启用"), translate("开启或关闭 CUPS 打印服务。"))
o.default = "0"
o.rmempty = false

o = s:option(Value, "port", translate("Web 管理端口"), translate("可随意设定为无冲突的端口（默认 631），对程序运行无影响。"))
o.datatype = "port"
o.default = "631"
o:depends("enabled", "1")

o = s:option(Flag, "logger", translate("启用系统日志"), translate("将 CUPS 服务错误输出记录到系统日志，便于排查打印机异常。"))
o.default = "1"
o.rmempty = false
o:depends("enabled", "1")

return m
