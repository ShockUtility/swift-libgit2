#!/usr/bin/env bash
#
# libgit2 벤더 소스 갱신 스크립트.
#
#   ./Scripts/update-libgit2.sh 1.9.7
#
# - 받아온 libgit2 태그에서 SwiftPM C 타겟이 실제로 컴파일하는 부분만 vendor/libgit2 로 복사한다.
#   (include/, src/libgit2, src/util, deps/xdiff, deps/pcre2, deps/llhttp, 라이선스/저작자 파일)
# - CMake 빌드 파일과 CMake 가 생성하는 *.in 템플릿은 지운다. 이 패키지는 CMake 를 쓰지 않는다.
# - zlib 은 번들하지 않고 macOS SDK 의 libz 를 링크한다(README 참고).
#
# 주의: 버전을 올린 뒤에는 Package.swift 의 컴파일 정의(GIT_* 매크로)와 pcre2 설정이
# 새 버전에서도 그대로 유효한지 확인한다. libgit2 가 기능 매크로 이름을 바꾸면
# src/util/git2_features.h.in (이 스크립트가 지우는 파일)의 목록과 비교하면 된다.
#   git show v<버전>:src/util/git2_features.h.in
#
set -euo pipefail

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  echo "usage: $0 <libgit2-version>   (예: 1.9.7)" >&2
  exit 64
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/vendor/libgit2"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

URL="https://github.com/libgit2/libgit2/archive/refs/tags/v${VERSION}.tar.gz"
echo "내려받는 중: $URL"
curl -fsSL -o "$TMP/libgit2.tar.gz" "$URL"
mkdir -p "$TMP/tree"
tar xzf "$TMP/libgit2.tar.gz" -C "$TMP/tree"
SRC="$TMP/tree/libgit2-${VERSION}"

if [ ! -d "$SRC/src/libgit2" ]; then
  echo "예상한 소스 구조가 아니다: $SRC" >&2
  exit 1
fi

rm -rf "$DEST"
mkdir -p "$DEST/deps"
cp -R "$SRC/include" "$SRC/src" "$DEST"/
cp "$SRC/COPYING" "$SRC/AUTHORS" "$SRC/README.md" "$DEST"/
cp -R "$SRC/deps/xdiff" "$SRC/deps/pcre2" "$SRC/deps/llhttp" "$DEST/deps"/

# CMake 전용 파일 제거
find "$DEST" -name CMakeLists.txt -delete
find "$DEST" -name "*.in" -delete
rm -rf "$DEST/src/cli" "$DEST/src/README.md" "$DEST/src/libgit2/git2.rc"

printf '%s\n' "$VERSION" > "$DEST/VERSION.txt"

echo "완료: vendor/libgit2 = libgit2 $VERSION"
echo "다음 할 일: swift build && swift test"
