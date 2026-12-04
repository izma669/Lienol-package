# luci-app-audiodsp

OpenWrt 19.07 LuCI 音频处理页面：输入路由 + CamillaDSP（10 段 EQ / 音色）。

## 架构

```
OwnTone / AirPlay / GMediaRender
        ↓
   hw:Loopback,0,0          （snd-aloop 播放端）
        ↓
   hw:Loopback,1,0          （snd-aloop 采集端）
        ↓
   CamillaDSP（EQ / 低音 / 高音 / 增益 / 延迟）
        ↓
   hw:audio,0               （真实声卡）
```

- Loopback 是内核虚拟声卡，播放器一直握着它；
- CamillaDSP 可以热加载配置，不需要重启 OwnTone；
- 输入 / DSP / 输出 的页面结构保持不变。

## 依赖

| 包 | 说明 |
|---|---|
| `camilladsp` | DSP 引擎（Lienol-packages） |
| `alsa-utils` | amixer / aplay |
| `alsa-lib` | CamillaDSP 运行时 |

`snd-aloop` 以模块形式随固件提供，由 `kmod-snd-aloop` 包安装；`luci-app-audiodsp` 的依赖会自动选中它。

`kmod-snd-aloop` 的 Makefile 里声明了 `KCONFIG:=CONFIG_SND_ALOOP`，OpenWrt 构建系统会在编译内核时自动把 `CONFIG_SND_ALOOP=m` 注入内核配置，**不需要手工修改 `target/linux/generic/config-4.14`**。

只要 `CONFIG_PACKAGE_luci-app-audiodsp=y`，Loopback 就会随固件出现。

## 文件

| 路径 | 作用 |
|---|---|
| `/etc/asound.conf` | 输入 → Loopback 路由 |
| `/etc/camilladsp.yml` | CamillaDSP 配置（EQ/音色/延迟） |
| `/etc/config/audioeq` | UCI：EQ 频段、音色、输入模式、声卡 |
| `/etc/init.d/camilladsp` | CamillaDSP 服务 |

## 页面功能

- 输入：`DSP / 直通 / 关闭` 三档（关闭 = 输入接 null，不停止服务）；
- DSP：10 段 EQ（31Hz–16kHz）+ 平直/流行/摇滚/低音/人声/明亮预设；
- 音色：低音 shelf、高音 shelf、增益、延迟；
- 输出：声卡选择、检测并应用、硬件音量；
- 应用 EQ/音色只写 YAML 并 `SIGHUP camilladsp`，不重启 OwnTone。

## 音量

- 输入音量由 `pcm.owntone_vol` softvol 提供；
- `luci-app-music-remote-center` 的音量滑块现在读写 OwnTone 3689 API（`/api/player`、`/api/player/volume`），是 OwnTone 自己的软件音量，不是物理声卡音量；
- 因为播放器输出到 Loopback，**没有 CamillaDSP 消费 Loopback 时就没有声音**，所以 Music Remote Center 的播放依赖本 DSP 栈。

## 已移除

- `alsaequal`、`caps`：旧的 `type equal` EQ 已由 CamillaDSP 取代；
- CAPS 的 Chorus / Saturate / Compress / ToneStack 效果器不再使用。

## 多声卡输出

暂未实现。CamillaDSP 只有一个 playback 设备，多声卡需要额外的 ALSA `multi` + 每卡 `softvol`。
