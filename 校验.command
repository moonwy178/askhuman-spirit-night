#!/bin/bash
set -euo pipefail
directory="$(cd -- "$(dirname -- "$0")" && pwd)"
"$directory/bin/ThemeInstaller" verify --package "$directory"
printf '\n校验完成。按回车关闭。'
read -r answer || true
