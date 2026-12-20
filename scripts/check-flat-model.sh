#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

case "${1:-}" in
  --strict | "") ;;
  *) echo "usage: $0 [--strict]" >&2; exit 2 ;;
esac

fail() {
  echo "check-flat-model: $*" >&2
  exit 2
}

roots=(Layer LayerClip LayerTests LayerUITests Tools)
for root in "${roots[@]}"; do
  [ -d "$root" ] || fail "$(pwd)/$root is missing, so it can't be searched"
done

tier1='\b(DesignElement|DesignScreen|FloatingElement|DesignContent|TreeLift|ElementConversion|pendingPointers|keepGroupsSound|keptTargets|SiblingLists|CodeOfElements)\b'
tier1+='|\bprojected(Update|Add|Remove|Move|Reorder|SetHost)\b'
tier1+='|PROJECTION:|Model/Projection'
tier1+='|\bselected(Element|Elements|Leaves|Screen)\b'
tier1+='|\bstore\.(screens|floating|resolve|element)\b'
tier1+='|LayerNode\(element:|ElementView\(element:|\bsetElements\(|\baddFloating\('
tier1+='|\bTreeProjection\.(lower|lowerHost|pose)\b'
tier1+='|\bplace\([^)]*centeredAt:|\bnewElement\('
tier1+='|\b(store|content)\??\.screen\b'
tier1+='|\bupdateScreen\('
tier1+='|\baddElement\([^)]*from:'
tier1+='|\bupdate\((ref|[A-Za-z_][A-Za-z0-9_.]*\.ref|refs?\[[^]]*\])\)|\bupdate\(\.init\(host:'
tier1+='|\bupdate\([^)]*\)[[:space:]]*\{[[:space:]]*\$0\.(text|tint|symbol|shape|imageID|fontSize|fontWeight|textColor|cornerRadius|opacity|textAlignment|borderColor|borderWidth|hasShadow|isOn|value|buttonLook|ink|group|setRotation)\b'
tier2='\bElementRef\b|\bTreeProjection\b'

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

status=0
command grep -rnE --include='*.swift' --include='*.sh' --exclude-dir=.build "$tier1|$tier2" "${roots[@]}" \
  >"$work/raw" || status=$?
[ "$status" -le 1 ] || fail "the search failed (grep exited $status)"
status=0
command grep -vE '^Tools/[^/]+/Sources/[^/]+/App/' "$work/raw" >"$work/kept" || status=$?
[ "$status" -le 1 ] || fail "the search's results couldn't be read (grep exited $status)"

awk -F: '
  { hits++; files[$1] = 1; print $1 ":" $2 }
  END {
    fileCount = 0
    for (file in files) fileCount++
    printf "flat model: %d references in %d files\n", hits, fileCount
    exit hits ? 1 : 0
  }
' "$work/kept"
