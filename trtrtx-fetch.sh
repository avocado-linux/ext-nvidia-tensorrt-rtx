#!/usr/bin/env bash
# Fetch + verify the TensorRT-RTX inference runtime and the CUDA runtime
# libraries it dlopens, then stage them in $AVOCADO_BUILD_DIR for
# trtrtx-install.sh. We ship prebuilt NVIDIA binaries (there is no source
# build): TensorRT-RTX libs come from NVIDIA's PyPI index (pypi.nvidia.com),
# the CUDA runtime libs from NVIDIA's CUDA redistributable archive. Everything
# is pinned by sha256.
#
# What we ship, and why -- determined from libtensorrt_rtx.so.1's own dlopen
# strings (it has NO CUDA link-time deps; it resolves CUDA at runtime):
#   * libcuda   -> driver API. Comes from the BASE-IMAGE driver, not shipped here.
#   * libnvrtc  -> TensorRT-RTX's runtime JIT compiler. Referenced -> shipped (66 MB).
#   * libcudart -> NOT referenced by libtensorrt_rtx, but cuda-python (used by
#                  consumers to bind device buffers) dlopens it. Tiny -> shipped.
#   * libcublas -> NOT referenced/needed. It is 780 MB. Do NOT ship it.
#   * libcudnn  -> only an optional TensorRT-RTX fallback path (also huge); not
#                  shipped. Add later only if a specific model requires it.
set -euo pipefail

# ---- pinned versions -------------------------------------------------------
TRT_RTX_VERSION="1.5.0.114"          # TensorRT-RTX, CUDA 13 build
CUDART_VER="13.3.29"
NVRTC_VER="13.3.33"

CUDA_REDIST="https://developer.download.nvidia.com/compute/cuda/redist"
NV_PYPI="https://pypi.nvidia.com"

# ---- sha256 (from NVIDIA redist manifests / PyPI index) --------------------
SHA_CUDART="1e59c4888267d27ba1a9bd0f3669a6439db1334a96e754cd9013c7c73e18dc9d"
SHA_NVRTC="9e8f78278215babd1236b137252424ca7912c185bd093201f5d97f7dd763b74a"
SHA_TRT_LIBS="4d6f534f82b701e66f3a2bdade528e65670add4ad5d3a28cc010a1ae2abc5a60"
SHA_TRT_SHIM="bc6dcef205dd462c949d4e930696ee8e62fa0f98276e822df00d7cc063947738"

# TensorRT-RTX Python bindings are cpython-ABI specific; pick by the target's
# Python. sha256 per cp3x wheel (all 1.5.0.114, manylinux_2_28_x86_64).
sha_bindings_for() {
  case "$1" in
    cp310) echo "6a264620af436ee788ab2607fe306183d1f903d493e96521a111735d693f1699" ;;
    cp311) echo "4897c1e65e392f844cb4d22ad3b1b1722c90e4f449ff1c55e26b959b43041e8e" ;;
    cp312) echo "23a58107225db12e7d7ca32f09bb31b3d7065672e07afb6f2873189371b32253" ;;
    cp313) echo "6f821c9536112a7409ed0355878daffd464fb6b9c24e9907600ed67279d10a21" ;;
    *) echo "" ;;
  esac
}

if [ "${OECORE_TARGET_ARCH:-}" != "x86_64" ]; then
  echo "ERROR: ext-nvidia-tensorrt-rtx supports x86_64 only (got '${OECORE_TARGET_ARCH:-unset}')" >&2
  exit 1
fi

# ---- detect the target Python version so we grab the matching bindings -----
PYDIR=$(ls -d "${OECORE_TARGET_SYSROOT}"/usr/lib/python3.* 2>/dev/null | grep -E 'python3\.[0-9]+$' | sort -V | tail -1 || true)
if [ -z "$PYDIR" ]; then
  echo "ERROR: could not find a python3.x in ${OECORE_TARGET_SYSROOT}/usr/lib." >&2
  echo "       The 'python3' feed package must be resolvable for the target." >&2
  exit 1
fi
PYVER="$(basename "$PYDIR" | sed 's/python//')"        # e.g. 3.12
CPTAG="cp$(echo "$PYVER" | tr -d '.')"                  # e.g. cp312
SHA_BINDINGS="$(sha_bindings_for "$CPTAG")"
if [ -z "$SHA_BINDINGS" ]; then
  echo "ERROR: no pinned TensorRT-RTX bindings wheel for target Python $PYVER ($CPTAG)." >&2
  echo "       Supported: cp310, cp311, cp312, cp313. Add the sha256 to sha_bindings_for()." >&2
  exit 1
fi
echo "Target Python: $PYVER ($CPTAG)"

STAGE="${AVOCADO_BUILD_DIR}/trtrtx"
rm -rf "$STAGE"
mkdir -p "$STAGE/lib" "$STAGE/site-packages" "$STAGE/dl"
DL="$STAGE/dl"

fetch() {  # url sha256 outfile
  local url="$1" sha="$2" out="$3"
  if [ ! -f "$out" ]; then
    echo "Fetching $url"
    # NVIDIA's download hosts can be slow and reset mid-transfer. Ensure the
    # partial exists so `-C -` resumes (from offset 0 if new), and let curl's
    # own retries continue the partial rather than restarting from scratch.
    : >> "${out}.partial"
    curl -fSL --retry 5 --retry-delay 3 --retry-all-errors -C - -o "${out}.partial" "$url"
    mv "${out}.partial" "$out"
  fi
  echo "$sha  $out" | sha256sum -c -
}

# ---- CUDA runtime libraries (extract lib/*.so*, skip stubs) ----------------
stage_cuda() {  # component version sha
  local comp="$1" ver="$2" sha="$3"
  local base="${comp}-linux-x86_64-${ver}-archive"
  local tar="$DL/${base}.tar.xz"
  fetch "${CUDA_REDIST}/${comp}/linux-x86_64/${base}.tar.xz" "$sha" "$tar"
  tar -xJf "$tar" -C "$DL"
  # Copy real runtime sonames only; skip the link-time stub libcuda under lib/stubs.
  find "$DL/${base}/lib" -maxdepth 1 -name '*.so*' -exec cp -av {} "$STAGE/lib/" \;
}
stage_cuda cuda_cudart "$CUDART_VER" "$SHA_CUDART"
stage_cuda cuda_nvrtc  "$NVRTC_VER"  "$SHA_NVRTC"

# ---- TensorRT-RTX runtime libraries (from the libs wheel) ------------------
TRT_LIBS_WHL="tensorrt_rtx_cu13_libs-${TRT_RTX_VERSION}-py3-none-manylinux_2_28_x86_64.whl"
fetch "${NV_PYPI}/tensorrt-rtx-cu13-libs/${TRT_LIBS_WHL}" "$SHA_TRT_LIBS" "$DL/${TRT_LIBS_WHL}"
unzip -oq "$DL/${TRT_LIBS_WHL}" 'tensorrt_rtx_libs/*' -d "$DL/trtlibs"
# The bindings resolve the engine libs via $ORIGIN/../tensorrt_rtx_libs, so keep
# the package dir intact in site-packages; also expose the .so to /usr/lib.
cp -av "$DL/trtlibs/tensorrt_rtx_libs" "$STAGE/site-packages/"
find "$DL/trtlibs/tensorrt_rtx_libs" -maxdepth 1 -name '*.so*' -exec cp -av {} "$STAGE/lib/" \;

# ---- TensorRT-RTX Python API: bindings wheel + pure-python shim ------------
TRT_BIND_WHL="tensorrt_rtx_cu13_bindings-${TRT_RTX_VERSION}-${CPTAG}-none-manylinux_2_28_x86_64.whl"
fetch "${NV_PYPI}/tensorrt-rtx-cu13-bindings/${TRT_BIND_WHL}" "$SHA_BINDINGS" "$DL/${TRT_BIND_WHL}"
unzip -oq "$DL/${TRT_BIND_WHL}" 'tensorrt_rtx_bindings/*' -d "$DL/trtbind"
cp -av "$DL/trtbind/tensorrt_rtx_bindings" "$STAGE/site-packages/"

# The top-level `import tensorrt_rtx` module lives in the cu13 sdist shim.
TRT_SHIM_SDIST="tensorrt_rtx_cu13-${TRT_RTX_VERSION}.tar.gz"
fetch "${NV_PYPI}/tensorrt-rtx-cu13/${TRT_SHIM_SDIST}" "$SHA_TRT_SHIM" "$DL/${TRT_SHIM_SDIST}"
tar -xzf "$DL/${TRT_SHIM_SDIST}" -C "$DL"
cp -av "$DL/tensorrt_rtx_cu13-${TRT_RTX_VERSION}/tensorrt_rtx" "$STAGE/site-packages/"

# Record the resolved Python version for the installer.
echo "$PYVER" > "$STAGE/PYVER"

echo "Staged TensorRT-RTX ${TRT_RTX_VERSION} + CUDA runtime for Python ${PYVER} at ${STAGE}"
