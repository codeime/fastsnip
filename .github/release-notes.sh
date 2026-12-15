#!/bin/sh
# Writes the notes of a Fastsnip for Mac release, in English and Chinese, to notes.md:
# what is new (from macos/release-notes/<version>.en.md and .zh.md, when they exist), then how to install.
set -e
V="$1"
NEW_EN="macos/release-notes/$V.en.md"
NEW_ZH="macos/release-notes/$V.zh.md"
# a pre-release (1.1.0-beta.1) is offered only to Fastsnip's own pre-releases
case "$V" in
  *-*)
    UPDATE_EN="This is a pre-release: download it by hand. Once on it, Settings › Updates offers the later pre-releases and releases."
    UPDATE_ZH="这是预发布版本，需要手动下载安装。装上之后，\"设置 › 更新\"会提供之后的预发布版本和正式版本。" ;;
  *)
    UPDATE_EN="Already on 1.0.2 or later? Settings › Updates installs it for you."
    UPDATE_ZH="已经在用 1.0.2 或更新的版本？在\"设置 › 更新\"里可以直接更新。" ;;
esac
{
  echo "## English"
  echo
  if [ -f "$NEW_EN" ]; then echo "### What's new"; echo; cat "$NEW_EN"; echo; fi
  cat <<NOTES
### Install

macOS 14 or later, Apple Silicon and Intel.

1. Download \`Fastsnip_${V}_mac.dmg\`, open it and drag \`Fastsnip.app\` to Applications (or download \`Fastsnip_${V}_mac.zip\`, unzip it and move \`Fastsnip.app\` there).
2. It is not notarized, so remove the quarantine flag once:
   \`xattr -dr com.apple.quarantine "/Applications/Fastsnip.app"\`
3. Open it and allow Screen Recording and Accessibility on its permissions page.

$UPDATE_EN

\`sniplite_${V}_macos.zip\` is only for the automatic update from sniplite, the name before Fastsnip; do not download it by hand.

For Windows, download sniplite from the original repository: https://github.com/MrTangLuyao/sniplite/releases

## 中文

NOTES
  if [ -f "$NEW_ZH" ]; then echo "### 更新内容"; echo; cat "$NEW_ZH"; echo; fi
  cat <<NOTES
### 安装

需要 macOS 14 或更高版本，支持 Apple 芯片和 Intel。

1. 下载 \`Fastsnip_${V}_mac.dmg\`，打开后把 \`Fastsnip.app\` 拖到"应用程序"（也可以下载 \`Fastsnip_${V}_mac.zip\`，解压后移过去）。
2. 没有经过苹果公证，运行一次下面的命令去掉隔离标记：
   \`xattr -dr com.apple.quarantine "/Applications/Fastsnip.app"\`
3. 打开后在权限页允许屏幕录制和辅助功能。

$UPDATE_ZH

\`sniplite_${V}_macos.zip\` 只供旧名 sniplite 的版本自动更新使用，无需手动下载。

Windows 版请到原仓库下载：https://github.com/MrTangLuyao/sniplite/releases
NOTES
} > notes.md
