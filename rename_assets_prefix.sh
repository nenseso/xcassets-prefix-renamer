#!/usr/bin/env bash
set -euo pipefail

# 想改前缀可在此处修改
PREFIX="cutel_"

if ! command -v python3 >/dev/null 2>&1; then
  echo "需要 python3 来更新 Contents.json 与重命名内部图片文件。请先安装 python3。"
  exit 1
fi

echo "请先确保已提交当前改动（git commit）或已做备份。"
read -r -p "继续执行并对文件做修改？(y/N): " confirm
if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
  echo "已取消."
  exit 0
fi

declare -a mappings=()

# 将 .imageset 内部图片文件名重命名为与文件夹名一致（保留 @Nx 后缀，或按 scale 自动补上）
rename_inner_images() {
  local imageset_dir="$1"
  local imageset_base
  imageset_base="$(basename "${imageset_dir%.imageset}")"
  local contents_json="${imageset_dir}/Contents.json"

  if [[ ! -f "$contents_json" ]]; then
    return 0
  fi

  local py_script='
import json, os, sys, re

dir_path = sys.argv[1]
target_base = sys.argv[2]  # 目标基础名=imageset 文件夹名（不含 .imageset）
json_path = os.path.join(dir_path, "Contents.json")

with open(json_path, "r", encoding="utf-8") as f:
    try:
        data = json.load(f)
    except Exception as e:
        print(f"[WARN] 解析 JSON 失败: {json_path}: {e}")
        sys.exit(0)

def split_name(fn: str):
    # 返回 (base_without_scale, scale_suffix like "@2x"/"@3x" or "", ext including dot or "")
    if not fn or not isinstance(fn, str):
        return "", "", ""
    if "." in fn:
        base, ext = fn.rsplit(".", 1)
        ext = "." + ext
    else:
        base, ext = fn, ""
    m = re.match(r"^(.*?)(@\d+x)$", base)
    if m:
        return m.group(1), m.group(2), ext
    return base, "", ext

def scale_from_json(img):
    # 若 JSON 里有 "scale": "2x"/"3x" 则返回对应的 "@2x"/"@3x"
    s = img.get("scale")
    if isinstance(s, str) and s in ("2x", "3x"):
        return "@" + s
    return ""

changed = False
renamed_details = []

for img in data.get("images", []):
    fn = img.get("filename")
    if not isinstance(fn, str) or not fn.strip():
        # 没有 filename 的条目跳过（有些占位条目如此）
        continue

    base, scale_in_name, ext = split_name(fn)
    # 优先保留文件名里已有的 @Nx；若没有且 JSON 有 scale 则补上
    scale = scale_in_name if scale_in_name else scale_from_json(img)

    new_fn = f"{target_base}{scale}{ext}"
    if new_fn == fn:
        continue

    old_path = os.path.join(dir_path, fn)
    new_path = os.path.join(dir_path, new_fn)

    # 若旧文件存在则尝试重命名；若旧文件不存在但新文件已存在，说明之前已改过名，仅更新 JSON
    if os.path.exists(old_path):
        # 避免与已存在的不同文件冲突
        if os.path.exists(new_path) and os.path.abspath(old_path) != os.path.abspath(new_path):
            print(f"[WARN] 目标已存在，跳过此项: {old_path} -> {new_path}")
            continue
        os.rename(old_path, new_path)
        renamed_details.append(f"{fn} -> {new_fn}")
    elif not os.path.exists(new_path):
        # 两者都不存在，跳过
        print(f"[WARN] 源/目标均不存在，跳过: {fn}")
        continue

    img["filename"] = new_fn
    changed = True

if changed:
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")

print("CHANGED" if changed else "UNCHANGED")
for line in renamed_details:
    print(f"[RENAME] {line}")
'
  local output
  output="$(python3 -c "$py_script" "$imageset_dir" "$imageset_base")" || {
    echo "  [错误] 处理失败: $imageset_dir"
    return 1
  }
  # 打印详细重命名信息
  while IFS= read -r line; do
    [[ -n "$line" ]] && echo "  $line"
  done <<< "$output"
}

# 1) 遍历 .imageset：若未加前缀则先给目录加前缀；随后统一处理内部文件名
while IFS= read -r -d '' imageset; do
  dirpath="$(dirname "$imageset")"
  basename="$(basename "$imageset")"
  name="${basename%.imageset}"

  # 跳过系统保留
  if [[ "$name" == "AppIcon" || "$name" == "LaunchImage" ]]; then
    continue
  fi

  # 如目录未加前缀，则先重命名目录
  if [[ -n "$PREFIX" && "$name" != "${PREFIX}"* ]]; then
    newname="${PREFIX}${name}"
    olddir="$imageset"
    newdir="${dirpath}/${newname}.imageset"

    echo "重命名目录: ${olddir} -> ${newdir}"
    git mv -- "$olddir" "$newdir"
    mappings+=("${name}:${newname}")

    # 目录名变了，处理新目录内部文件
    rename_inner_images "$newdir"
  else
    # 目录名已符合要求，直接处理内部文件
    rename_inner_images "$imageset"
  fi
done < <(find . -type d -name "*.imageset" -print0)

# 2) 如目录名发生了变化，再替换源码中对资源名的引用（只替换 imageset 名，不涉及内部文件名）
if [[ ${#mappings[@]} -gt 0 ]]; then
  echo "开始在源码/资源文件中替换对旧资源名的引用（请注意备份并手动审查）..."

  file_exts=(swift m mm h objc storyboard xib plist json md strings html txt java kt xml)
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

    files=()
    while IFS= read -r -d '' f; do
      files+=("$f")
    done < <(
      find . -type f \
        ! -path "*/.git/*" \
        ! -path "*/*.xcassets/*" \
        \( $NAME_EXPR \) -print0 \
      | xargs -0 grep -Il -F -- "$old" 2>/dev/null \
      | tr "\n" "\0"
    )

    if [[ ${#files[@]} -eq 0 ]]; then
      echo "  未在源码中发现 \"${old}\" 的引用，跳过替换。"
      continue
    fi

    for f in "${files[@]}"; do
      perl -0777 -pe "s/(?<![A-Za-z0-9_])\Q${old}\E(?![A-Za-z0-9_])/${new}/g" -i.bak -- "$f"
      rm -f -- "${f}.bak"
      echo "  已替换: $f"
    done
  done
else
  echo "未发现需要重命名的 imageset 目录名。已在现有目录内处理图片文件名。"
fi

echo ""
echo "处理完成。建议执行以下检查："
echo "  1) git status"
echo "  2) git diff（核对 Contents.json 与文件重命名，如 [RENAME] 日志）"
echo "  3) 打开 Xcode 编译并检查资源显示是否正常"
echo ""
echo "完成后提交： git add . && git commit -m \"Normalize inner asset filenames to match imageset folder name (preserve @Nx)\""