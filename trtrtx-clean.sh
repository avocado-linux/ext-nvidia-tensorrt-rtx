#!/usr/bin/env bash
# Remove staged TensorRT-RTX / CUDA artifacts from the build dir.
set -euo pipefail
rm -rf "${AVOCADO_BUILD_DIR}/trtrtx"
echo "Cleaned ${AVOCADO_BUILD_DIR}/trtrtx"
