#!/bin/bash
set -euo pipefail
directory="$(cd -- "$(dirname -- "$0")" && pwd)"
"$directory/bin/ThemeInstaller" install --package "$directory"
printf '\n安装完成。请在访达中打开 ~/Applications/AskHuman.app。\n按回车关闭。'
read -r answer || true
