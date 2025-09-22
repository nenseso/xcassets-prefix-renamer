
# bash
#!/usr/bin/env bash
set -euo pipefail

PREFIX="cutel_"
ROOT_DIR="$(pwd)"

echo "请先确保已提交当前改动（git commit）或已做备份。"
read -p "继续执行并对文件做修改？(y/N): " confirm
if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
  echo "已取消."
  exit 0
fi

declare -a mappings=()

# 1) 重命名 .imageset 目录
while IFS= read -r -d '' imageset; do
  dirpath="$(dirname "$imageset")"
  basename="$(basename "$imageset")"
  name="${basename%.imageset}"

  # 跳过已加前缀、AppIcon、LaunchImage 等
  if [[ "$name" == "${PREFIX}"* ]]; then
    continue
  fi
  if [[ "$name" == "AppIcon" || "$name" == "LaunchImage" ]]; then
    continue
  fi

  newname="${PREFIX}${name}"
  olddir="$imageset"
  newdir="${dirpath}/${newname}.imageset"

  echo "重命名: ${olddir} -> ${newdir}"
  git mv -- "$olddir" "$newdir"
  mappings+=("${name}:${newname}")
done < <(find . -type d -name "*.imageset" -print0)

if [[ ${#mappings[@]} -eq 0 ]]; then
  echo "没有发现需要重命名的 imageset。"
  exit 0
fi

echo "开始在源码/资源文件中替换引用（请注意备份并手动审查）..."

# 2) 需要搜索的文件类型白名单（可按需增减）
file_exts=(swift m mm h objc storyboard xib plist json md strings html txt java kt xml)

# 3) 生成 find 的 -name 过滤表达式
build_name_expr() {
  local expr=""
  local first=1
  for ext in "${file_exts[@]}"; do
    if [[ $first -eq 1 ]]; then
      expr="-name *.${ext}"
      first=0
    else
      expr="${expr} -o -name *.${ext}"
    fi
  done
  printf "%s" "$expr"
}

NAME_EXPR="$(build_name_expr)"

for map in "${mappings[@]}"; do
  old="${map%%:*}"
  new="${map##*:}"
  echo "替换引用: ${old} -> ${new}"

  # 使用 find 过滤文件，再用 xargs -0 grep -Il -F 检出包含旧名的文件（BSD/ GNU 通用）
  files=()
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(
    # 说明：
    # - 排除 .git 与 .xcassets 内容
    # - 只在白名单后缀中搜索
    # - 用 -print0 保持安全
    # - 再用 xargs -0 将候选文件交给 grep 过滤出真正包含 old 的文件
    # - grep: -I 忽略二进制，-l 仅列文件名，-F 按纯文本匹配
    find . -type f \
      ! -path "*/.git/*" \
      ! -path "*/*.xcassets/*" \
      \( $NAME_EXPR \) -print0 \
    | xargs -0 grep -Il -F -- "$old" 2>/dev/null \
    | tr '\n' '\0'
  )

  if [[ ${#files[@]} -eq 0 ]]; then
    echo "  未在源码中发现 \"${old}\" 的引用，跳过替换。"
    continue
  fi

  # 逐文件用 perl 做边界安全替换，避免部分匹配
  for f in "${files[@]}"; do
    perl -0777 -pe "s/(?<![A-Za-z0-9_])\Q${old}\E(?![A-Za-z0-9_])/${new}/g" -i.bak -- "$f"
    rm -f -- "${f}.bak"
    echo "  已替换: $f"
  done
done

echo "替换完成。请执行下面的检查："
echo "  1) git status 查看修改"
echo "  2) git diff 逐个文件核对改动"
echo "  3) 打开 Xcode 编译并检查运行时资源引用"
echo ""
echo "完成后请手动 commit： git add . && git commit -m \"Rename assets with prefix ${PREFIX}\""
