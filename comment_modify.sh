#!/bin/bash

# 1. 进入项目根目录
cd "$(git rev-parse --show-toplevel)"

# 2. 目标目录
DISTRICT_DIR="Cutel/Assets.xcassets/district"

# 3. 遍历所有 PNG 文件，批量写入 comment
find "$DISTRICT_DIR" -type f -name "*.png" | while read -r png; do
  exiftool -overwrite_original -PNG:Comment="Cutel district asset update rev1" "$png"
done

# 4. 可选：查看所有已写入的 comment
find "$DISTRICT_DIR" -type f -name "*.png" -exec exiftool -s -Comment {} \;

# 5. 提交改动
