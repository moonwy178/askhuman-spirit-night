#!/bin/bash
set -euo pipefail
directory="$(cd -- "$(dirname -- "$0")" && pwd)"
"$directory/bin/ThemeInstaller" uninstall --package "$directory"
printf '\n回退完成。按回车关闭。'
read -r answer || true
