# Changelog

All notable changes to avocado-ext-nvidia-tensorrt-rtx are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.5.0]

### Added
- Initial release: NVIDIA TensorRT-RTX 1.5.0.114 (CUDA 13) inference runtime for
  `intel-x86-64-v3` discrete NVIDIA RTX GPUs, layered on the base-image driver.
- Ships the TensorRT-RTX engine + ONNX parser libraries, ABI-matched Python
  bindings, and the CUDA runtime libraries (cudart/cublas/nvrtc) it dlopens.
  cuDNN deliberately excluded (not a dependency of TensorRT-RTX).
- `nvidia-inference-selftest` validates the driver → CUDA → TensorRT-RTX path by
  JIT-building an engine for the physical GPU.
- All prebuilt NVIDIA artifacts pinned by sha256.
