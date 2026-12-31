#!/bin/sh
# Builds IronFish variants into out/ (Windows: MSYS2 GCC; Linux: gcc). Usage: sh tests/build.sh [dev|cpp|pgo|cpppgo ...]
#   dev    = plain build with the assembly        -> out/if-dev.exe
#   cpp    = plain build of the C++ twins only    -> out/if-cpp.exe
#   pgo    = profile-build with the assembly      -> out/ironfish.exe   (the release)
#   cpppgo = profile-build of the C++ twins only  -> out/if-cpppgo.exe
set -e
[ -d /c/msys64/mingw64/bin ] && export PATH=/c/msys64/mingw64/bin:$PATH
ROOT=$(cd "$(dirname "$0")/.." && pwd); ARCH=${ARCH:-x86-64-avx512icl}
if command -v mingw32-make >/dev/null 2>&1; then MK="mingw32-make COMP=mingw OS=Windows_NT"; X=.exe; else MK=make; X=; fi
cd "$ROOT/src"; mkdir -p ../out
for v in "$@"; do
  case $v in dev) t=build a=yes o=if-dev;; cpp) t=build a=no o=if-cpp;; pgo) t=profile-build a=yes o=ironfish;; cpppgo) t=profile-build a=no o=if-cpppgo;; esac
  $MK clean >/dev/null 2>&1 || true
  nice -n 10 $MK -j${JOBS:-3} $t ARCH=$ARCH ironasm=$a > ../out/build-$v.log 2>&1 || { grep -iE 'error|undefined' ../out/build-$v.log | head -20; exit 1; }
  cp ironfish$X ../out/$o$X; echo "built out/$o$X"
done
