#!/bin/bash

# -e: 出错退出; -u: 未定义变量报错; -o pipefail: 管道中任一命令失败即失败
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/sources.sh"

# ---------------------------------------------------------------------------
# 工具链：从环境变量 TOOLCHAIN 读取路径（CI 里由 workflow 解压）
# 转绝对路径，避免 PATH 里相对路径导致 cmake 找不到编译器
# ---------------------------------------------------------------------------
TOOLCHAIN="${TOOLCHAIN:?TOOLCHAIN not set (path to x86_64-...-ucrt-v3 toolchain)}"
TOOLCHAIN="$(cd "${TOOLCHAIN}" && pwd)"
export PATH="${TOOLCHAIN}/bin:${PATH}"

# 交叉编译器（绝对路径，cmake/ninja/configure 直接引用）
CC="${TOOLCHAIN}/bin/x86_64-w64-mingw32-gcc"
CXX="${TOOLCHAIN}/bin/x86_64-w64-mingw32-g++"
AR="${TOOLCHAIN}/bin/x86_64-w64-mingw32-ar"
RANLIB="${TOOLCHAIN}/bin/x86_64-w64-mingw32-ranlib"
STRIP="${TOOLCHAIN}/bin/x86_64-w64-mingw32-strip"
WINDRES="${TOOLCHAIN}/bin/x86_64-w64-mingw32-windres"

# UARCH：v2 或 v3，由环境变量传入
UARCH="${UARCH:-v3}"

# 依赖安装前缀（Windows 目标库，按 uarch 隔离）
SYSROOT="${SYSROOT:-/opt/.ssl3-${UARCH}}"
# aria2 安装前缀
ARIA2_PREFIX="${ARIA2_PREFIX:-/opt/aria2.ssl3-${UARCH}}"
# 源码目录
SOURCE="${SOURCE:-$(pwd)/source}"
LOG_DIR="${LOG_DIR:-$(pwd)/logs}"
mkdir -p "${LOG_DIR}" "${SOURCE}" "${SYSROOT}"

# ---------------------------------------------------------------------------
# 日志封装（时间戳用东八区）
# ---------------------------------------------------------------------------
function run_logged()
{
  local log_name="$1"; shift
  local log_file="${LOG_DIR}/${log_name}.log"
  echo "[$(TZ='Asia/Shanghai' date '+%Y-%m-%d %H:%M:%S')] >>> ${log_name}"
  if "$@" >"${log_file}" 2>&1; then
    echo "[$(TZ='Asia/Shanghai' date '+%Y-%m-%d %H:%M:%S')] <<< ${log_name} OK ($(wc -l < "${log_file}") lines)"
  else
    local rc=$?
    echo "[$(TZ='Asia/Shanghai' date '+%Y-%m-%d %H:%M:%S')] !!! ${log_name} FAILED (rc=${rc}), tail:"
    tail -n 40 "${log_file}"
    exit "${rc}"
  fi
}

function pushd_build()
{
  mkdir -p "$1" && pushd "$1"
}

# ---------------------------------------------------------------------------
# 下载并解包依赖源码（用 sources.sh 的 ensure）
# ---------------------------------------------------------------------------
download_all "${SOURCE}"

# 需要 git clone 的仓库（sources.sh 里没有 tarball 的）
if [ ! -d "${SOURCE}/zlib-ng.git" ]; then
  run_logged "clone-zlib-ng" git clone https://github.com/zlib-ng/zlib-ng.git "${SOURCE}/zlib-ng.git"
fi
if [ ! -d "${SOURCE}/libssh2.git" ]; then
  run_logged "clone-libssh2" git clone https://github.com/libssh2/libssh2.git "${SOURCE}/libssh2.git"
fi
if [ ! -d "${SOURCE}/aria2.git" ]; then
  run_logged "clone-aria2" git clone --depth=1 https://github.com/motrixapp/aria2.git "${SOURCE}/aria2.git"
fi

# ===========================================================================
# 依赖库
# ===========================================================================

# ---- zlib-ng ----
pushd_build "${SOURCE}/zlib-ng.git"
run_logged "zlib-ng-configure" cmake -B build \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_PREFIX_PATH="${SYSROOT}/lib" \
  -DBUILD_SHARED_LIBS=OFF \
  -DZLIB_COMPAT=ON \
  -DBUILD_TESTING=OFF \
  -DWITH_NATIVE_INSTRUCTIONS=ON \
  -DWITH_RUNTIME_CPU_DETECTION=ON \
  -DWITH_GTEST=OFF
run_logged "zlib-ng-build" ninja -C build -j"${JOBS:-4}"
run_logged "zlib-ng-install" ninja -C build install/strip
popd

# ---- libuv ----
pushd_build "${SOURCE}/libuv-${LIBUV_VERSION}"
run_logged "libuv-configure" cmake -B build \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_PREFIX_PATH="${SYSROOT}/lib" \
  -DLIBUV_BUILD_SHARED=OFF \
  -DLIBUV_BUILD_TESTS=OFF \
  -DBUILD_TESTING=OFF
run_logged "libuv-build" ninja -C build -j"${JOBS:-4}"
run_logged "libuv-install" ninja -C build install/strip
run_logged "libuv-pc" cp -uv "${SYSROOT}/lib/pkgconfig/libuv-static.pc" "${SYSROOT}/lib/pkgconfig/libuv.pc"
popd

# ---- brotli ----
pushd_build "${SOURCE}/brotli-${BROTLI_VERSION}"
run_logged "brotli-configure" cmake -B build \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_PREFIX_PATH="${SYSROOT}/lib" \
  -DBUILD_SHARED_LIBS=OFF \
  -DBROTLI_BUILD_TOOLS=OFF
run_logged "brotli-build" ninja -C build -j"${JOBS:-4}"
run_logged "brotli-install" ninja -C build install/strip
popd

# ---- zstd ----
pushd_build "${SOURCE}/zstd-${ZSTD_VERSION}"
run_logged "zstd-configure" cmake -B build-cmake -S build/cmake \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_PREFIX_PATH="${SYSROOT}/lib" \
  -DZSTD_MULTITHREAD_SUPPORT=ON \
  -DBUILD_TESTING=OFF \
  -DZSTD_BUILD_TESTS=OFF \
  -DZSTD_BUILD_PROGRAMS=OFF \
  -DZSTD_BUILD_STATIC=ON \
  -DZSTD_BUILD_SHARED=OFF
run_logged "zstd-build" ninja -C build-cmake -j"${JOBS:-4}"
run_logged "zstd-install" ninja -C build-cmake install/strip
popd

# ---- openssl ----
pushd_build "${SOURCE}/openssl-${OPENSSL_VERSION}"
mkdir -p build && pushd build
run_logged "openssl-configure" ../Configure \
  mingw64 \
  --cross-compile-prefix=x86_64-w64-mingw32- \
  --release \
  --prefix="${SYSROOT}" \
  --openssldir="${SYSROOT}/ssl" \
  --libdir="${SYSROOT}/lib" \
  no-shared \
  no-tests \
  no-docs \
  threads \
  no-apps \
  -static \
  zlib \
  --with-zlib-include="${SYSROOT}/include" \
  --with-zlib-lib="${SYSROOT}/lib" \
  enable-brotli \
  --with-brotli-include="${SYSROOT}/include" \
  --with-brotli-lib="${SYSROOT}/lib" \
  enable-zstd \
  --with-zstd-include="${SYSROOT}/include" \
  --with-zstd-lib="${SYSROOT}/lib"
run_logged "openssl-build" make -j"${JOBS:-4}"
run_logged "openssl-install" make install
popd; popd

# ---- c-ares ----
pushd_build "${SOURCE}/c-ares-${CARES_VERSION}"
run_logged "c-ares-configure" cmake -B build \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_INCLUDE_PATH="${SYSROOT}/include" \
  -DCMAKE_LIBRARY_PATH="${SYSROOT}/lib" \
  -DCARES_STATIC=ON \
  -DCARES_SHARED=OFF \
  -DCARES_BUILD_TESTS=OFF \
  -DCARES_BUILD_CONTAINER_TESTS=OFF \
  -DCARES_BUILD_TOOLS=OFF \
  -DCARES_THREADS=ON
run_logged "c-ares-build" ninja -C build -j"${JOBS:-4}"
run_logged "c-ares-install" ninja -C build install/strip
popd

# ---- expat ----
pushd_build "${SOURCE}/expat-${EXPAT_VERSION}"
run_logged "expat-configure" cmake -B build \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_PREFIX_PATH="${SYSROOT}/lib" \
  -DEXPAT_BUILD_TOOLS=OFF \
  -DEXPAT_SHARED_LIBS=OFF \
  -DEXPAT_BUILD_DOCS=OFF \
  -DEXPAT_BUILD_EXAMPLES=OFF \
  -DEXPAT_BUILD_TESTS=OFF
run_logged "expat-build" ninja -C build -j"${JOBS:-4}"
run_logged "expat-install" ninja -C build install/strip
popd

# ---- libssh2 ----
pushd_build "${SOURCE}/libssh2.git"
run_logged "libssh2-configure" cmake -B build \
  -G Ninja \
  -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_C_COMPILER="${CC}" \
  -DCMAKE_CXX_COMPILER="${CXX}" \
  -DCMAKE_PREFIX_PATH="${SYSROOT}/lib" \
  -DBUILD_STATIC_LIBS=ON \
  -DBUILD_SHARED_LIBS=OFF \
  -DENABLE_ZLIB_COMPRESSION=ON \
  -DLIBSSH2_BUILD_DOCS=OFF \
  -DLIBSSH2_USE_PKGCONFIG=ON \
  -DCRYPTO_BACKEND=OpenSSL \
  -DOPENSSL_ROOT_DIR="${SYSROOT}" \
  -DZLIB_INCLUDE_DIR="${SYSROOT}/include" \
  -DBUILD_EXAMPLES=OFF \
  -DBUILD_TESTING=OFF
run_logged "libssh2-build" ninja -C build -j"${JOBS:-4}"
run_logged "libssh2-install" ninja -C build install/strip
popd

# ---- sqlite ----
pushd_build "${SOURCE}/sqlite-autoconf-3550000"
mkdir -p build && pushd build
run_logged "sqlite-configure" ../configure \
  --host=x86_64-w64-mingw32 \
  --prefix="${SYSROOT}" \
  --enable-static \
  --disable-shared \
  --disable-load-extension \
  CC="${CC}" \
  CXX="${CXX}" \
  CPPFLAGS="-I${SYSROOT}/include" \
  LDFLAGS="-L${SYSROOT}/lib"
run_logged "sqlite-build" make -j"${JOBS:-4}" libsqlite3.a
run_logged "sqlite-install" make install-lib install-headers install-pc
popd; popd

# ===========================================================================
# aria2
# ===========================================================================
if [ "${UARCH}" == "v2" ]; then
  ARIA2_ARCH="x86-64-v2"
  ARIA2_OPT="-O2"
elif [ "${UARCH}" == "v3" ]; then
  ARIA2_ARCH="x86-64-v3"
  ARIA2_OPT="-O3"
else
  echo "Unsupported UARCH: ${UARCH} (use v2|v3)" >&2
  exit 1
fi

pushd_build "${SOURCE}/aria2.git"
run_logged "aria2-autoreconf" autoreconf -i
mkdir -p build && pushd build
run_logged "aria2-configure" ../configure \
  --host=x86_64-w64-mingw32 \
  --prefix="${ARIA2_PREFIX}" \
  --without-included-gettext \
  --disable-nls \
  --with-libuv \
  --with-libcares \
  --without-gnutls \
  --with-openssl \
  --without-wintls \
  --with-sqlite3 \
  --without-libxml2 \
  --with-libexpat \
  --with-libz \
  --without-libgmp \
  --with-libssh2 \
  --without-libgcrypt \
  --without-libnettle \
  --enable-libaria2=no \
  --enable-shared=no \
  ARIA2_STATIC=yes \
  --with-sysroot="${SYSROOT}" \
  --with-arch="${ARIA2_ARCH}" \
  CFLAGS="${ARIA2_OPT}" \
  CXXFLAGS="${ARIA2_OPT} -std=gnu++17" \
  CPPFLAGS="-DARIA2_MOTRIX_HERMETIC_OPENSSL=1 -I${SYSROOT}/include" \
  LDFLAGS="-L${SYSROOT}/lib" \
  CC="${CC}" \
  CXX="${CXX}" \
  PKG_CONFIG_PATH="${SYSROOT}/lib/pkgconfig"
run_logged "aria2-build" make -j"${JOBS:-4}"
run_logged "aria2-install" make install-strip
popd

# 删除 build/ 目录（保留 autoreconf -i 后的源码树，可直接 ./configure）
run_logged "aria2-clean" rm -rf build
popd

# ===========================================================================
# 打包
# ===========================================================================
# 1. aria2 安装产物（bin/ 下的文件，不含 bin/ 目录层级）
pushd "${ARIA2_PREFIX}/bin"
run_logged "7z-pack-bin" 7z a "${ARIA2_PREFIX}.7z" .
popd

# 2. aria2.git 源码树（含 autoreconf -i 生成的 configure 等，不含 build/）
pushd /opt
run_logged "7z-pack-src" 7z a "aria2-${UARCH}.git.7z" "${SOURCE}/aria2.git"
popd
