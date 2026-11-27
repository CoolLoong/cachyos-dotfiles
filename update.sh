#!/bin/bash
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"

usage() {
    echo "用法: $0 [模式]"
    echo "  system         更新系统和 AUR 软件包，并在共享库升级后自动重编失效本地包（默认）"
    echo "  pkg            仅安装/更新 pkglist.txt 中的软件包（不升级系统）"
    echo "  aur            从 aurlist.txt 安装 AUR 软件包"
    echo "  local [--user] 从 packages/ 构建并安装 localpkglist.txt 中的本地包（--user 免 sudo 装入用户目录）"
    exit 1
}

MODE="${1:-system}"
SUBARG="${2:-}"

deploy_noctalia_user_prefix() {
    local package_dir="$1"
    local archive
    archive="$(ls -t "$package_dir"/noctalia-local-patches-*.pkg.tar.zst 2>/dev/null | head -n 1)"
    if [[ -z "$archive" ]]; then
        echo "错误：未找到构建产物 pkg.tar.zst" >&2
        return 1
    fi
    local tmpdir
    tmpdir="$(mktemp -d)"
    tar --zstd -xf "$archive" -C "$tmpdir"
    local target="$HOME/.local/lib/noctalia-local-patches"
    rm -rf "$target"
    mkdir -p "$(dirname "$target")" "$HOME/.local/bin"
    cp -a "$tmpdir/usr/lib/noctalia-local-patches" "$target"
    install -Dm755 "$tmpdir/usr/bin/noctalia-patched" "$HOME/.local/bin/noctalia-patched"
    install -Dm755 "$tmpdir/usr/bin/noctalia-patches" "$HOME/.local/bin/noctalia-patches"
    rm -rf "$tmpdir"
    echo "已将 noctalia-local-patches 部署至用户前缀：$target"
}

restart_noctalia_if_active() {
    if systemctl --user is-active --quiet noctalia-shell-patched.service 2>/dev/null; then
        systemctl --user daemon-reload
        systemctl --user restart noctalia-shell-patched.service
        echo "已重启 noctalia-shell-patched.service"
    fi
}

install_local_packages() {
    local force_rebuild="${1:-0}"
    local user_only="${2:-0}"
    local pkg
    local package_dir
    while IFS= read -r pkg || [[ -n "$pkg" ]]; do
        [[ -n "$pkg" && "$pkg" != \#* ]] || continue
        package_dir="$DOTFILES_DIR/packages/$pkg"
        if [[ ! -f "$package_dir/PKGBUILD" ]]; then
            echo "错误：本地包 $pkg 缺少 PKGBUILD"
            return 1
        fi
        echo "从仓库构建本地包 $pkg..."
        local flags=(--cleanbuild --syncdeps)
        (( force_rebuild )) && flags+=(--force)
        if (( user_only )) || { [[ ! -t 0 ]] && ! sudo -n true 2>/dev/null; }; then
            (cd "$package_dir" && makepkg "${flags[@]}")
            if [[ "$pkg" == "noctalia-local-patches" ]]; then
                deploy_noctalia_user_prefix "$package_dir"
                restart_noctalia_if_active
            fi
        else
            (( ! force_rebuild )) && flags+=(--needed)
            (cd "$package_dir" && makepkg "${flags[@]}" --install)
            if [[ "$pkg" == "noctalia-local-patches" ]]; then
                rm -rf "$HOME/.local/lib/noctalia-local-patches"
                restart_noctalia_if_active
            fi
        fi
    done < "$DOTFILES_DIR/localpkglist.txt"
}

rebuild_broken_local_packages() {
    local broken=0
    local bin
    for bin in "$HOME/.local/lib/noctalia-local-patches/bin/noctalia" "/usr/lib/noctalia-local-patches/bin/noctalia"; do
        if [[ -f "$bin" && ! -L "$bin" ]]; then
            if ! "$bin" --version >/dev/null 2>&1; then
                echo "检测到 $bin 因共享库升级失效，准备自动重编..."
                broken=1
                break
            fi
        fi
    done
    if (( broken )); then
        install_local_packages 1 0
    fi
}

case "$MODE" in
    system)
        echo "正在更新系统并同步 pkglist.txt 中的软件包..."
        sudo pacman -Syu --needed - < "$DOTFILES_DIR/pkglist.txt"

        if command -v paru &>/dev/null; then
            echo "正在更新 AUR 软件包..."
            paru -Sua --skipreview --noconfirm
        else
            echo "警告: 未安装 paru，跳过 AUR 更新"
        fi

        if command -v rustup &>/dev/null; then
            echo "正在更新 Rust 工具链..."
            rustup update
        fi

        rebuild_broken_local_packages

        echo "更新完成！"
        ;;
    pkg)
        echo "正在安装/更新 pkglist.txt 中的软件包..."
        sudo pacman -S --needed - < "$DOTFILES_DIR/pkglist.txt"
        echo "软件包同步完成！"
        ;;
    aur)
        if ! command -v paru &>/dev/null; then
            echo "错误: 未安装 paru"
            exit 1
        fi
        echo "正在从 aurlist.txt 安装 AUR 软件包..."
        failed_packages=()
        log_root="${XDG_STATE_HOME:-$HOME/.local/state}/cachyos-dotfiles/aur"
        mkdir -p "$log_root"
        log_dir="$(mktemp -d "$log_root/run-XXXXXXXX")"
        echo "本次安装日志：$log_dir"
        while IFS= read -r pkg <&3 || [[ -n "$pkg" ]]; do
            [[ -n "$pkg" && "$pkg" != \#* ]] || continue
            if [[ -f "$DOTFILES_DIR/aurignore.txt" ]] && grep -Fxq -- "$pkg" "$DOTFILES_DIR/aurignore.txt"; then
                echo "跳过自行管理的本地包 $pkg"
                continue
            fi
            if [[ -f "$DOTFILES_DIR/localpkglist.txt" ]] && grep -Fxq -- "$pkg" "$DOTFILES_DIR/localpkglist.txt"; then
                echo "跳过本地包 $pkg，请使用 ./update.sh local"
                continue
            fi
            if paru -S --needed --skipreview --noconfirm "$pkg" 2>&1 | tee "$log_dir/$pkg.log"; then
                :
            else
                status=$?
                # Preserve explicit interruption instead of starting another install.
                if (( status == 130 || status == 143 )); then
                    exit "$status"
                fi
                failed_packages+=("$pkg")
                echo "警告：$pkg 安装失败（退出码 $status），继续处理后续软件包。" >&2
            fi
        done 3< "$DOTFILES_DIR/aurlist.txt"
        if (( ${#failed_packages[@]} > 0 )); then
            echo "AUR 软件包处理结束，以下软件包安装失败：" >&2
            printf '  %s\n' "${failed_packages[@]}" >&2
            echo "详细错误日志：$log_dir/<包名>.log" >&2
            exit 1
        fi
        echo "AUR 软件包安装完成！"
        ;;
    local)
        if [[ "$SUBARG" == "--user" ]]; then
            install_local_packages 1 1
        elif [[ -n "$SUBARG" ]]; then
            usage
        else
            install_local_packages 0 0
        fi
        echo "本地软件包安装完成！"
        ;;
    *)
        usage
        ;;
esac
