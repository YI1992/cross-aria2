#!/bin/bash
# 源码版本控制 / 校验 / 下载 / 解包
# 被 build.sh 以 source 方式引入，不单独执行。
#
# 用法:
#   source ./sources.sh
#   download_all "${SOURCE}"
#   fetch <url> <sha256> <dir>            # 只下载 + 校验
#   extract <archive> <dir>               # 只解包
#   ensure <url> <sha256> <dir> <expect>  # 下载 + 校验 + 解包（幂等）

# ---------------------------------------------------------------------------
# 版本与校验值
# ---------------------------------------------------------------------------
BROTLI_VERSION=1.2.1
BROTLI_SHA256=98d35d11a78dc453aebb7d10c3748f3f73ff78c8267c0dc697b8631f67bf7e8f

ZSTD_VERSION=1.6.0
ZSTD_SHA256=2ba599ae2a257976278e7e71e998433a387bfd18aa7b78678229fd5d84f5e9b8

EXPAT_VERSION=2.11.0
EXPAT_SHA256=61e7614b602201c28a189dafee78f5bceaee192bbde46a930752ff09cf5542fa

SQLITE_VERSION=autoconf-3550000
SQLITE_SHA256=1d9c4569215c99f8e8e1c4a8aa405a89105de45bb1ce010a6bfba9dfa74049e8

"C-ARES_VERSION"=1.34.9
"C-ARES_SHA256"=9364b70a12eb59a06830fb488d9357f90100dff0d98b23ea3593a183d43e6f2f

OPENSSL_VERSION=3.5.10
OPENSSL_SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03

LIBUV_VERSION=1.53.0
LIBUV_SHA256=cb0d6dd2128d5a95bd242c6cc982a24fe608fa93da57b6b4ec763b0018c53e64

# ---------------------------------------------------------------------------
# 下载 + 校验（不修改全局状态）
# 参数:
#   $1 url
#   $2 sha256
#   $3 存放目录
# 输出:
#   压缩包路径（stdout 最后一行之外的调试信息走 stderr）
# ---------------------------------------------------------------------------
function fetch()
{
  local url="$1" sha256="$2" dir="$3"
  local file="${url##*/}"
  local path="${dir}/${file}"

  mkdir -p "${dir}"

  # 已存在则先校验
  if [ -f "${path}" ]; then
    if echo "${sha256}  ${path}" | sha256sum -c - >/dev/null 2>&1; then
      echo ">>> ${file} already present and verified" >&2
      echo "${path}"
      return 0
    else
      echo ">>> ${file} exists but SHA256 mismatch, re-downloading" >&2
      rm -f "${path}"
    fi
  fi

  # 下载（--no-progress-meter 禁用进度条，保留错误输出）
  echo ">>> downloading ${url}" >&2
  curl -fL --no-progress-meter --retry 3 --retry-delay 5 "${url}" -o "${path}" >&2

  # 校验
  if ! echo "${sha256}  ${path}" | sha256sum -c - >/dev/null 2>&1; then
    echo "!!! SHA256 mismatch after download: ${file}" >&2
    rm -f "${path}"
    exit 1
  fi

  echo ">>> ${file} downloaded and verified" >&2
  echo "${path}"
}

# ---------------------------------------------------------------------------
# 解包（不下载、不校验）
# 参数:
#   $1 压缩包路径
#   $2 解包目标目录
# ---------------------------------------------------------------------------
function extract()
{
  local archive="$1" dir="$2"
  mkdir -p "${dir}"
  case "${archive##*.}" in
  gz|tgz)
    tar --warning=none -xzf "${archive}" -C "${dir}"
    ;;
  bz2)
    tar --warning=none -xjf "${archive}" -C "${dir}"
    ;;
  xz)
    tar --warning=none -xJf "${archive}" -C "${dir}"
    ;;
  *)
    echo "Unsupported archive type: ${archive}" >&2
    exit 1
    ;;
  esac
}

# ---------------------------------------------------------------------------
# 下载 + 校验 + 解包（幂等）
# 参数:
#   $1 url
#   $2 sha256
#   $3 压缩包与解包目录的共同根目录
#   $4 预期的解包目录名（相对 $3）
# ---------------------------------------------------------------------------
function ensure()
{
  local url="$1" sha256="$2" dir="$3" expect="$4"
  local archive
  archive="$(fetch "${url}" "${sha256}" "${dir}")"

  if [ -d "${dir}/${expect}" ]; then
    echo ">>> ${expect} already extracted" >&2
    return 0
  fi

  echo ">>> extracting ${archive##*/} -> ${dir}/${expect}" >&2
  extract "${archive}" "${dir}"

  if [ ! -d "${dir}/${expect}" ]; then
    echo "!!! expected directory ${dir}/${expect} not found after extraction" >&2
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# 下载并解包全部源码到 $1
# ---------------------------------------------------------------------------
function download_all()
{
  local dir="$1"
  ensure https://github.com/facebook/zstd/releases/download/v${ZSTD_VERSION}/zstd-${ZSTD_VERSION}.tar.gz                  ${ZSTD_SHA256}    "${dir}" "zstd-${ZSTD_VERSION}"
  ensure https://github.com/libexpat/libexpat/releases/download/R_${EXPAT_VERSION//./_}/expat-${EXPAT_VERSION}.tar.xz     ${EXPAT_SHA256}   "${dir}" "expat-${EXPAT_VERSION}"
  ensure https://github.com/c-ares/c-ares/releases/download/v1.34.9/c-ares-1.34.9.tar.gz                                  ${C-ARES_SHA256}   "${dir}" "c-ares-${C-ARES_VERSION}"
  ensure https://www2.sqlite.org/2026/sqlite-autoconf-3550000.tar.gz                                                      ${SQLITE_SHA256}  "${dir}"  "sqlite-${SQLITE_VERSION}"
  ensure https://github.com/google/brotli/archive/refs/tags/v1.2.1.tar.gz                                                 ${BROTLI_SHA256}   "${dir}" "brotli-${BROTLI_VERSION}"
  ensure https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz                        ${OPENSSL_SHA256}   "${dir}" "openssl-${OPENSSL_VERSION}"
  ensure https://dist.libuv.org/dist/v1.53.0/libuv-v1.53.0.tar.gz                                                         ${LIBUV_SHA256}   "${dir}" "libuv-${LIBUV_VERSION}"
}
