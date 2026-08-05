# avocado-ext-nvidia-tensorrt-rtx

NVIDIA **TensorRT-RTX 1.5.0.114** (CUDA 13 build) inference runtime for x86-64
systems with a discrete NVIDIA RTX GPU. Layers on top of the base-image NVIDIA
driver stack to run GPU inference and to validate the platform end to end.

Validated target: Neousys Nuvo-9000 (Intel i9-14900) with an **RTX 4000 SFF Ada**
(`sm_89`). Supported target: `intel-x86-64-v3`.

## ⚠️ Licensing gate — read before shipping

TensorRT-RTX (`libtensorrt_rtx.so`, `libtensorrt_onnxparser_rtx.so`) is **NVIDIA
proprietary software** distributed under a click-through SLA. Redistributing it
inside an Avocado image/extension delivered to devices or customers has license
implications that must be signed off by Peridio before this extension ships in
any product build. The CUDA runtime libraries are covered by NVIDIA's separate
CUDA redistributable EULA. The base GPU driver is already `NVIDIA-Proprietary`.

This extension is fine for internal bring-up and validation as-is; the gate is
about outbound distribution.

## What it installs

| Component | Version | Source | Notes |
|---|---|---|---|
| TensorRT-RTX engine + ONNX parser | 1.5.0.114 (cu13) | `pypi.nvidia.com` wheel | `libtensorrt_rtx.so.1` (208 MB) |
| Python bindings + `import tensorrt_rtx` | 1.5.0.114 | `pypi.nvidia.com` | ABI-matched to the target Python |
| `nvrtc` (runtime JIT compiler) | 13.3.33 | CUDA redist 13.3.1 | dlopen'd by `libtensorrt_rtx.so.1` (66 MB) |
| `cudart` (CUDA runtime API) | 13.3.29 | CUDA redist 13.3.1 | for cuda-python device-buffer binding (1 MB) |

**The shipped set is exactly what `libtensorrt_rtx.so.1` actually loads**, per its
own `dlopen` strings (`libcuda`, `libnvrtc`, and optionally `libcudnn`); it has no
CUDA link-time dependencies. Therefore:

- **`libcuda`** — the driver API — comes from the base-image driver, not this extension.
- **`libnvrtc`** — TensorRT-RTX's JIT compiler — is shipped.
- **`cudart`** — not used by TensorRT-RTX itself, but `cuda-python` (how consumers
  bind device buffers) dlopens it — shipped because it's tiny.
- **`cublas` is NOT shipped** — it is 780 MB and the engine never references it.
- **cuDNN is NOT shipped** — only an optional TensorRT-RTX fallback (also huge);
  add it back only if a specific model needs it.

Everything is pinned by sha256 (see `trtrtx-fetch.sh`).

## Dependencies

Requires the base image to already provide the NVIDIA GPU driver stack — kernel
modules (`nvidia`, `nvidia-modeset`, `nvidia-drm`, `nvidia-uvm`), `libcuda`, and
GSP firmware. On the Avocado Intel x86-64 build these come from
`packagegroup-avocado-nvidia-gpu` (driver 595.84). This extension does not carry
the driver itself.

## Validate

After merging the extension and rebooting:

```console
$ nvidia-inference-selftest
[ OK ] GPU visible to driver: NVIDIA RTX 4000 SFF Ada Generation, 595.84, 20475 MiB
[ OK ] tensorrt_rtx 1.5.0.114 imported
[ OK ] engine built and deserialized (2 IO tensors)

PLATFORM VALIDATED: driver + CUDA + TensorRT-RTX are functional.
```

The engine-build step JIT-compiles kernels for the physical GPU through the
driver, so success validates the whole `driver → CUDA → TensorRT-RTX` path. A
full inference run with real input/output buffers additionally needs
`cuda-python` (not shipped).

## Rollout (post-May-31 extensions are local-first)

This extension currently lives in the monorepo working tree only. Promoting it
to a standalone published extension requires creating its repo, enabling the
reusable CI workflow, and provisioning publish secrets/OIDC — same process as
the other broken-out `ext-*` / `bsp-*` repos.
