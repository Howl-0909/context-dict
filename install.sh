#!/bin/bash
# 把构建好的 App 安装到 /Applications 并启动
set -euo pipefail

cd "$(dirname "$0")"

if [ ! -d "build/ContextDict.app" ]; then
  ./build.sh
fi

# 先退出旧实例
osascript -e 'tell application "ContextDict" to quit' >/dev/null 2>&1 || true
pkill -x ContextDict >/dev/null 2>&1 || true
sleep 0.3

rm -rf "/Applications/ContextDict.app"
cp -R "build/ContextDict.app" "/Applications/ContextDict.app"

echo "已安装到 /Applications/ContextDict.app"
open "/Applications/ContextDict.app"
echo "已在菜单栏启动（图标：📖）。选中英文后按 ⌥D 查询。"
