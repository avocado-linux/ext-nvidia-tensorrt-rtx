#!/usr/bin/env bash
# Install the staged TensorRT-RTX runtime + CUDA runtime libraries and Python
# packages into the extension sysroot. Run after trtrtx-fetch.sh.
set -euo pipefail

STAGE="${AVOCADO_BUILD_DIR}/trtrtx"
DEST="${AVOCADO_BUILD_EXT_SYSROOT}"

if [ ! -d "$STAGE" ]; then
  echo "ERROR: staging dir $STAGE not found; did trtrtx-fetch.sh run?" >&2
  exit 1
fi
PYVER="$(cat "$STAGE/PYVER")"
SITE="usr/lib/python${PYVER}/site-packages"

# ---- shared libraries (TensorRT-RTX engine + CUDA runtime) -> /usr/lib -----
install -d "${DEST}/usr/lib"
cp -av "$STAGE"/lib/*.so* "${DEST}/usr/lib/"

# ---- Python packages: tensorrt_rtx (shim), _bindings, _libs ----------------
install -d "${DEST}/${SITE}"
cp -av "$STAGE"/site-packages/tensorrt_rtx        "${DEST}/${SITE}/"
cp -av "$STAGE"/site-packages/tensorrt_rtx_bindings "${DEST}/${SITE}/"
cp -av "$STAGE"/site-packages/tensorrt_rtx_libs   "${DEST}/${SITE}/"

# ---- make the engine libs discoverable by soname for C++/CLI consumers -----
# The Python bindings find the engine via RPATH ($ORIGIN/../tensorrt_rtx_libs),
# but native consumers rely on the loader cache. Point ld.so at the package dir.
install -d "${DEST}/usr/lib/ld.so.conf.d"
cat > "${DEST}/usr/lib/ld.so.conf.d/tensorrt-rtx.conf" <<EOF
/usr/lib/python${PYVER}/site-packages/tensorrt_rtx_libs
EOF

echo "Installed TensorRT-RTX + CUDA runtime into ${DEST} (Python ${PYVER})"
