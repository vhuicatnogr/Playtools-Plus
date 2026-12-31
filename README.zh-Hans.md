# PlayTools Plus

[English](README.md) · [简体中文快速入门](docs/QUICKSTART.zh-Hans.md)

**[下载 PlayTools Plus 框架 ZIP · 构建 63](downloads/PlayTools.framework.zip?raw=true)** · [安装说明](#安装框架) · [历史框架](#历史框架)

**适用于 PlayCover 的增强版 PlayTools 框架**

PlayTools Plus 基于 [PlayTools](https://github.com/PlayCover/PlayTools)，扩展了 [PlayCover](https://github.com/PlayCover/PlayCover) 在 macOS 上运行 iOS 游戏时的输入映射功能。你可以自定义控件、切换配置和键位层，并在游戏画面上直接编辑和预览键位。

## 功能

### 键位映射

将键盘、鼠标、触控板和手柄输入映射为触屏操作。

- **按钮与拖动按钮**可以绑定点按和拖动操作，位置和大小可调。
- **虚拟摇杆**支持 WASD、可调死区、线性或指数响应曲线、步行半径、冲刺阈值和冲刺键，并对斜向输入做归一化处理。
- **鼠标视角**支持分别调整水平和垂直灵敏度、加速度以及回中边距，也可在视角控制与普通光标之间切换。
- **手势与宏**支持自定义路径的滑动、双指缩放，以及由点按、长按、等待、滑动和缩放组成的宏序列。可以设置每步的时长和缓动、调整顺序，并按次数或连续重复。每一步还可以按当前键位层决定是否执行，也可以切换层或设置光标状态。要用同一个键打开和关闭商店，请在默认层添加宏，然后选择**从示例开始 → 打开和关闭菜单**。设置商店层的光标为**解锁**，再把两个点按步骤分别放在打开和关闭按钮上。

### 配置和键位层

为不同游戏或操作习惯创建配置。每个配置可以包含默认层和多个命名层。

- 为命名层设置快捷键。**按住**模式在松开按键时返回之前的层。**切换**模式在再次按键时返回默认层。
- 为每层选择是否锁定、解锁或沿用当前光标状态。游戏 HUD 会显示当前命名层。
- 复制配置和键位层，或以 JSON 导入和导出配置。

### 游戏内编辑器

按 **⌘K** 打开编辑器。工具栏和控件设置窗口可以拖动，工具栏也可以折叠。拖动控件时会显示对齐辅助线。**网格**和**吸附**默认关闭，可以分别开启。**按键绑定**会显示当前层的重复绑定以及与全局快捷键的冲突。

编辑器支持参考截图、预设、手势预览和测试模式。控件的位置和大小使用归一化坐标，布局可适应不同窗口尺寸。

默认光标快捷键是**左 Option**。要为当前配置更换快捷键，请在浮动工具栏选择**光标快捷键**并按下新按键。

### 显示和兼容性

框架保留原版 PlayTools 的自定义分辨率、宽高比、缩放比例、显示方向、应用类型、设备类型、Discord 活动、PlayChain 钥匙串和 Introspection Library 等功能。

## 免责声明

使用 PlayTools Plus 的风险由使用者自行承担。请遵守相关游戏或服务的规则。使用本软件可能导致账号受限、暂停或封禁。在适用法律允许的范围内，项目维护者对上述处罚及由此产生的损失不承担责任。项目的担保与责任条款见 [LICENSE](LICENSE)。

## 安装

### 安装框架

1. 在 Apple 芯片 Mac 上安装 Xcode 命令行工具。如果还没安装，请在终端运行 `xcode-select --install`。
2. [下载 PlayTools Plus 框架 ZIP](downloads/PlayTools.framework.zip?raw=true)。将下载的 ZIP 保留在「下载」文件夹中。
3. 退出 PlayCover 和通过它启动的游戏。
4. 将下面整段命令粘贴到终端运行。出现 ZIP 路径提示时，把下载的文件拖入终端并按回车，也可以直接输入完整路径。若两个「应用程序」文件夹中都有 PlayCover，安装程序优先使用个人文件夹中的版本。也可以编辑下面的 `PLAYCOVER_APP` 来指定位置。

```bash
bash <<'PLAYTOOLS_INSTALL'
set -euo pipefail
fail() { printf '%s\n' "$*" >&2; exit 1; }

PLAYCOVER_APP="$HOME/Applications/PlayCover.app"
if [[ ! -d "$PLAYCOVER_APP" ]]; then
    PLAYCOVER_APP="/Applications/PlayCover.app"
fi
[[ -d "$PLAYCOVER_APP/Contents/Frameworks" ]] || fail "PlayCover.app was not found. Set PLAYCOVER_APP to its full path."
[[ -w "$(dirname "$PLAYCOVER_APP")" ]] || fail "Move PlayCover.app into your personal Applications folder and retry."
if pgrep -x PlayCover >/dev/null; then
    fail "Quit PlayCover and its games, then run the installer again."
fi
xcrun --find vtool >/dev/null || fail "Install Xcode Command Line Tools and retry."

printf 'Full path to the downloaded ZIP: ' >/dev/tty
IFS= read -r archive </dev/tty
# Finder drag and drop into Terminal adds shell escapes to the path.
archive="${archive% }"
archive="${archive//\\ / }"
[[ -f "$archive" ]] || fail "ZIP not found. Paste its full path without quotes."

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto -x -k "$archive" "$stage/download"
if [[ -f "$stage/download/PlayTools.framework.zip" ]]; then
    ditto -x -k "$stage/download/PlayTools.framework.zip" "$stage/download"
fi
source="$stage/download/PlayTools.framework"
[[ -f "$source/PlayTools" && -f "$source/Info.plist" ]] || fail "The ZIP does not contain the unsigned PlayTools framework."
bridge="PlugIns/AKInterface.bundle"
[[ -f "$source/$bridge/Contents/MacOS/AKInterface" ]] || fail "The ZIP is missing the AKInterface bridge."

framework="$stage/PlayTools.framework"
version="$framework/Versions/A"
mkdir -p "$version/Resources"
cp "$source/PlayTools" "$version/PlayTools"
cp "$source/Info.plist" "$version/Resources/Info.plist"
for localization in "$source/"*.lproj; do
    [[ ! -d "$localization" ]] || ditto "$localization" "$version/Resources/$(basename "$localization")"
done
for item in PlugIns Modules Headers; do
    if [[ -d "$source/$item" ]]; then
        ditto "$source/$item" "$version/$item"
        ln -s "Versions/Current/$item" "$framework/$item"
    fi
done
ln -s A "$framework/Versions/Current"
ln -s Versions/Current/PlayTools "$framework/PlayTools"
ln -s Versions/Current/Resources "$framework/Resources"

binary="$version/PlayTools"
chmod +x "$binary" "$version/$bridge/Contents/MacOS/AKInterface"
xcrun vtool -set-build-version maccatalyst 11.0 14.0 -replace -output "$binary" "$binary"
codesign --force --sign - "$framework/$bridge"
codesign --force --sign - "$framework"
codesign --verify --deep --strict "$framework"

staged_app="$stage/PlayCover.app"
ditto "$PLAYCOVER_APP" "$staged_app"
embedded="$staged_app/Contents/Frameworks/PlayTools.framework"
rm -rf "$embedded"
ditto "$framework" "$embedded"
if ! codesign --force --sign - --options 0 "$staged_app" ||
   ! codesign --verify --deep --strict "$staged_app"; then
    codesign --force --deep --sign - --options 0 "$staged_app"
    codesign --verify --deep --strict "$staged_app"
fi

runtime="$HOME/Library/Frameworks/PlayTools.framework"
mkdir -p "$(dirname "$runtime")"
backup=$(mktemp -d "$HOME/Downloads/PlayCover-backup.XXXXXX")
ditto "$PLAYCOVER_APP" "$backup/PlayCover.app"
if [[ -e "$runtime" ]]; then
    ditto "$runtime" "$backup/PlayTools.framework"
fi

replace_bundle() {
    rm -rf "$2" && ditto "$1" "$2"
}

if replace_bundle "$staged_app" "$PLAYCOVER_APP" &&
   replace_bundle "$framework" "$runtime" &&
   codesign --verify --deep --strict "$PLAYCOVER_APP" &&
   codesign --verify --deep --strict "$runtime" &&
   cmp "$embedded/PlayTools" "$PLAYCOVER_APP/Contents/Frameworks/PlayTools.framework/PlayTools" &&
   cmp "$embedded/PlayTools" "$runtime/PlayTools"; then
    printf 'Installed and verified. Backup: %s\n' "$backup"
else
    printf 'Installation failed. Restoring from %s\n' "$backup" >&2
    replace_bundle "$backup/PlayCover.app" "$PLAYCOVER_APP"
    if [[ -d "$backup/PlayTools.framework" ]]; then
        replace_bundle "$backup/PlayTools.framework" "$runtime"
    else
        rm -rf "$runtime"
    fi
    exit 1
fi
PLAYTOOLS_INSTALL
```

安装后从 Finder 打开 PlayCover，启动游戏并按 **⌘K**。在编辑器的**关于**窗口查看实际加载的版本和构建信息。如果有问题，可选择**复制诊断信息**并附在问题报告中。安装程序会对修改后的应用使用临时签名。更新 PlayCover 后，可能需要重新安装框架。

需要回退时，先退出 PlayCover 和游戏，再用终端显示的备份文件夹里的 `PlayCover.app` 替换当前应用。如果备份中包含 `PlayTools.framework`，将其还原到 `~/Library/Frameworks`。如果备份中没有这个框架，请移除该目录下本次安装的副本。

## 从源码构建

PlayTools Plus 使用 Xcode 和 Swift Package Manager。项目包含 PlayTools 框架和 macOS 原生桥接组件两个目标。

1. 打开仓库的 **Actions → Build PlayTools**。
2. 选择 **Run workflow**，等待构建成功，再打开对应的运行记录。
3. 下载 `PlayTools-framework-unsigned` 构建产物。其中的 `PlayTools.framework.zip` 包含 `AKInterface.bundle`。
4. 按上面的安装步骤安装。构建产物是未签名的 ARM64 框架，安装时会完成 Mac Catalyst 转换和签名。

Actions 构建产物保留 14 天。维护者可以在 GitHub 手动创建 Release，将构建产物内的 `PlayTools.framework.zip` 作为附件上传，供用户直接下载。

本地开发可打开 `PlayTools.xcodeproj`。完整流程见[构建说明](docs/BUILDING.md)。

## 使用编辑器

1. 在游戏中按 **⌘K**。点击画布空白处后，编辑器会创建一个显示**等待输入**的按钮。
2. 按键、点击鼠标或使用其他支持的输入来绑定控件。用于创建按钮的那次点击和随后用于绑定的点击是分开的。
3. 等待输入时按 **W**，可选择 **WASD 摇杆**或**普通 W 按钮**。在 0.3 秒内移动鼠标至少 90 点，则会在原位置将按钮转成鼠标视角区域。
4. 在工具栏点击**取消**可删除待绑定按钮。Escape、反引号、Fn、Control 和 Option 都可以绑定。游戏中，已映射的按键优先于光标快捷键。保存时只会保留完成绑定的控件。
5. 拖动控件调整位置，按方向键可每次微调一个物理像素。按 **⌘Z** 撤销一次拖动，按 **⇧⌘Z** 重做。
6. 双击控件打开设置，调整位置、大小、触发方式、摇杆响应、鼠标灵敏度或手势参数。拖动设置窗口的标题可移动窗口。
7. 拖动工具栏标题可移动工具栏，双击标题可折叠或展开。工具栏各行可横向滚动。通过**控件库**添加手势、宏和层切换器，或使用预设。
8. 选中控件后按新键可以重新绑定。摇杆的各个方向也可单独绑定。使用**预览所选控件**查看输入轨迹。
9. 再按一次 **⌘K** 或点击**保存并关闭**，即可保存并回到游戏。

游戏 HUD 的默认快捷键是 **F10**，也能通过工具栏的 **HUD 模式**切换。编辑器会根据系统语言显示简体中文界面。

## 配置与兼容性

PlayTools Plus 使用第 3 版键位配置。控件位置、大小和手势坐标均使用归一化数值。第 2 版配置首次保存时会自动迁移，原文件会以 `.v2-backup` 后缀保留。编辑第 3 版配置时，请使用支持该格式的编辑器。

可在游戏中测试鼠标操作、模拟触摸、手势、窗口焦点变化和键位层切换。

## 文档

- [简体中文快速入门](docs/QUICKSTART.zh-Hans.md)
- [进阶输入与键位指南（英文）](docs/INPUT_GUIDE.md)
- [构建说明（英文）](docs/BUILDING.md)

## 致谢

PlayTools Plus 基于 PlayCover 团队开发的[原版 PlayTools](https://github.com/PlayCover/PlayTools)，由 [@vhuicatnogr](https://github.com/vhuicatnogr) 修改和维护。

## 许可证

本项目采用 **GNU Affero 通用公共许可证第 3 版（AGPL-3.0）**。完整条款见 [LICENSE](LICENSE)。

## 历史框架

下方提供历史版本的框架 ZIP。当前发布版本请使用上方的主下载链接。

- [构建 59](https://github.com/vhuicatnogr/Playtools-Plus/raw/c7c9f85ce116bc0101bb42b6857b573509480c27/downloads/PlayTools.framework.zip)
- [构建 56](https://github.com/vhuicatnogr/Playtools-Plus/raw/262d014d76a8fa2109c6b946f67ffb0726095f61/downloads/PlayTools.framework.zip)
- [构建 53](https://github.com/vhuicatnogr/Playtools-Plus/raw/a8f64b649123096cb22ec00bde7bca5da366f505/downloads/PlayTools.framework.zip)
- [构建 49](https://github.com/vhuicatnogr/Playtools-Plus/raw/bed6af5800e4186af731df0fc4fa6cd93e41fd8b/downloads/PlayTools.framework.zip)
- [构建 47](downloads/archive/PlayTools.framework-47.zip?raw=true)
- [构建 44](https://github.com/vhuicatnogr/Playtools-Plus/raw/862286c5e9520ec43b17ea6d69c4106afe237202/downloads/PlayTools.framework.zip)
- [构建 41](https://github.com/vhuicatnogr/Playtools-Plus/raw/cb631109b9c7df8ee0daf7f58fa2000712ee3537/downloads/PlayTools.framework.zip)
- [构建 38](https://github.com/vhuicatnogr/Playtools-Plus/raw/617103896199a01492397457f6c4d540098bfebf/downloads/PlayTools.framework.zip)
- [构建 35](https://github.com/vhuicatnogr/Playtools-Plus/raw/13422cbc8ec651a7f4db1f7b4a78f52155330f1e/downloads/PlayTools.framework.zip)
- [构建 30](downloads/archive/PlayTools.framework-30.zip?raw=true)
- [构建 28](downloads/archive/PlayTools.framework-28.zip?raw=true)
- [构建 24](downloads/archive/PlayTools.framework-24.zip?raw=true)
- [构建 22](downloads/archive/PlayTools.framework-22.zip?raw=true)
- [构建 21](downloads/archive/PlayTools.framework-21.zip?raw=true)
- [构建 20](downloads/archive/PlayTools.framework-20.zip?raw=true)
- [构建 19](downloads/archive/PlayTools.framework-19.zip?raw=true)
- [构建 12](downloads/archive/PlayTools.framework-12.zip?raw=true)
- [构建 9](downloads/archive/PlayTools.framework-9.zip?raw=true)
- [构建 7](downloads/archive/PlayTools.framework-7.zip?raw=true)
