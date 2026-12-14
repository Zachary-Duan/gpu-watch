# GPU Watch

一款 macOS 菜单栏小组件，使用系统 SSH 查询远端 NVIDIA GPU。每次启动都停在选机界面，只有点击「连接」才会登录选中的主机。一次监控一台主机，支持多张卡。

## 使用

1. 打开 **GPU Watch.app**。从本机 `~/.ssh/config` 的 Host 列表中选择主机，或点「手动输入」填写别名、地址或 `user@host`。端口留空时沿用 SSH 配置。新增主机后可点列表旁的刷新按钮。
2. 点「连接」。首次使用一台新服务器时，先在终端用 `ssh 别名` 登录并核对主机指纹。应用要求主机已受信任。支持 SSH 密钥、agent 及 OpenSSH 的密码或密钥口令提示。应用不保存密码。
3. 菜单栏显示可读 GPU 的平均利用率。点芯片图标展开窗口，可以看最近 30 次采样的平均利用率曲线、每张卡的利用率、显存、温度和功耗。传感器不可读时显示「—」或省略。显存以 GiB 计。
4. 默认每 5 秒刷新一次，可选 2、5、10、30、60 秒，也可手动刷新。拖动窗口背景移动窗口，用图钉置顶。
5. 右上角 × 收起窗口并继续监控。用双向箭头断开并切换主机，用电源按钮停止监控，或右键菜单栏图标退出。断开后不会自动重连。

## 运行条件

- macOS 14 或更高版本，支持 Apple 芯片与 Intel。
- 远端需要兼容 POSIX 的 shell，并能在非交互式 SSH 会话中执行 `nvidia-smi`。无需安装监控服务。可从本机终端用 `ssh 别名 nvidia-smi` 检查。
- 会话通过标准输入逐次触发固定查询。关闭或退出时结束会话。应用不转发 agent、X11 或端口，不上传 SSH 配置、密钥和指标。请只使用可信的本机 SSH 配置。
- 主机选择器读取具体 Host 别名和常规 Include 路径，忽略通配符 Host 规则。未列出的别名也能手动输入，由系统 SSH 解析。

## 构建与更新

在安装了 Xcode 或命令行开发工具的 Mac 上运行下面的命令。

```sh
./test.sh
./build.sh
open 'GPU Watch.app'
```

测试使用临时 SSH 配置和模拟的 nvidia-smi 输出，不登录服务器。构建脚本生成本地临时签名的通用应用及 `.build/GPU-Watch-macOS.zip`，未使用 Apple Developer ID 签名或公证。

每次推送都会运行 [Build GPU Watch](https://github.com/Zachary-Duan/gpu-watch/actions/workflows/macos.yml)，也可在 Actions 页面手动触发。打开成功的运行记录，下载 **Artifacts** 下的 GPU-Watch-macOS 压缩包，解压至看到应用，退出旧版本后替换。构建产物保留 30 天。GitHub Actions 只构建并提供下载，已安装的应用不会自动替换。若系统阻止打开从网上下载的版本，可在本机从源码构建。
