# CachyOS Dotfiles

个人 CachyOS 系统配置文件备份，包含桌面环境、输入法、开发工具等配置。

## 包含内容

- `.config/` - 用户配置文件（niri、fcitx5、alacritty 等）
- `.local/` - 启动脚本、应用入口和选定配置
- `etc/` - 系统配置（SDDM、GRUB）
- `pictures/` - 壁纸等图片资源
- `pkglist.txt` - 官方仓库软件包列表
- `aurlist.txt` - AUR 软件包列表

## 主要软件

| 类别 | 软件 |
|------|------|
| 窗口管理器 | Niri (Wayland) |
| 桌面 Shell | Noctalia 独立补丁版 |
| 终端 | Alacritty |
| 输入法 | Fcitx5 + WeTypeX |
| 编辑器 | VS Code, Zed |
| 浏览器 | Google Chrome |
| 文件管理器 | Tern |
| 登录管理器 | SDDM (Catppuccin 主题) |

## 使用方法

```bash
git clone <repo-url>
cd cachyos-dotfiles
chmod +x init.sh
./init.sh
```

脚本会自动：

1. 创建英文用户目录
2. 安装所有软件包
3. 恢复配置文件
4. 配置系统设置

### 首次使用 WeTypeX

`init.sh` 和 `./update.sh aur` 会从 `aurlist.txt` 读取 `fcitx5-wetypex`，通过 `paru` 安装。

阅读并同意微信输入法的上游许可后，以当前用户身份下载输入核心并重启 Fcitx5。

```bash
fcitx5-wetypex-setup --download --accept-upstream-license
fcitx5-wetypex-setup --check --transport
fcitx5 -r -d
```

[WeTypeX 安装说明](https://github.com/panxuc/fcitx5-wetypex/blob/main/docs/installation.md)

## 同步配置

```bash
./sync.sh pull  # 本机配置 → 仓库
./sync.sh push  # 仓库配置 → 本机
```

## 系统更新与 Noctalia 补丁

```bash
./update.sh system        # 更新官方仓库、AUR 与 Rust，共享库升级后自动重编失效的本地补丁包
./update.sh local         # 编译并安装本地补丁包 noctalia-local-patches
./update.sh local --user  # 免 sudo 部署补丁到 ~/.local/lib/noctalia-local-patches 并重启服务
```

直接执行 `pacman -Syu` 导致补丁二进制缺少共享库时，`noctalia-patched` 会改用官方 `/usr/bin/noctalia` 启动并读取独立配置目录，同时发送桌面通知提醒重新编译。构建细节见 [补丁文档](packages/noctalia-local-patches/README.txt)。

## 常用命令

```fish
sudo snapper create -d "备份快照"
```

## 许可证

[MIT](LICENSE)
