# ADR 0022 — Package a pinned TheRock gfx1035 SDK as an optional alternate

**Date**: 2026-12-20

**Status**: Accepted for opt-in packaging and CI evaluation. Default hosts stay on
nixpkgs ROCm until CI builds and live GPU checks pass.

## Context

`nixos-llamaswap-rocm` currently builds `llama.cpp` against nixpkgs `rocmPackages`
and relies on `HSA_OVERRIDE_GFX_VERSION = "10.3.0"` because `gfx1035` is not in the
official upstream ROCm target list. `nixos-radiance` builds natively for `gfx1035`
([ADR 0019](0019-radiance-native-rdna2.md)) without that override.

Issue #92 asks for a shared, pinned, verified TheRock `gfx103X-all` SDK that both
guests can opt into side-by-side without changing the existing nixpkgs defaults.
Vulkan was retired in [ADR 0021](0021-retire-vulkan-backend.md) and is not
re-added.

## Decision

- Add `packages/therock/default.nix` fetching the verified upstream tarball and
  patching ELF binaries with `autoPatchelfHook` while keeping `dontStrip = true`
  and preserving `kpack/`.
- Expose `packages.x86_64-linux.therock` in `flake.nix`.
- Expose `nixos-radiance-therock` and `nixos-llamaswap-therock` via
  `extendModules { specialArgs = {rocmSdk = therock;}; }` targeting the same two
  guest definitions while leaving `nixos-radiance` and `nixos-llamaswap-rocm`
  unchanged.
- Add an optional `rocmSdk ? null` argument to:
  - `hosts/nixos-radiance/packages/radiance/default.nix` and
    `hosts/nixos-radiance/configuration.nix`
  - `hosts/llamaswap-lxc/packages/llama-cpp/default.nix`,
    `hosts/llamaswap-lxc/configuration.nix`, and
    `hosts/llamaswap-lxc/modules/gpu.nix`
- Keep `HSA_OVERRIDE_GFX_VERSION = "10.3.0"` on `nixos-llamaswap-rocm`, and omit
  it only on `nixos-llamaswap-therock` (it remains absent on both Radiance
  configurations).

### Verified Source

- Version: `10.2.0` (`ROCm/TheRock` release `therock-10.2`, published `2026-11-18`)
- URL: `https://stable.repo.amd.com/rocm/core/tarball/therock-dist-linux-gfx103X-all-10.2.0.tar.gz`
- Size: `2906702786` bytes (`30657` entries)
- SHA256 (hex): `e4464ed2161ff9e506fca5b090e93d0602b488866c94f292858aace34d9ba6ee`
- SHA256 (SRI): `sha256-5EZO0hYf+eUG/KWwkOk9BgK0iIZslPKShYqs402bpu4=`
- Layout: extracts directly at root (`lib/`, `include/`, `libexec/`, `share/`,
  `bin/`, `kpack/`, `etc/`, `info/`, `llvm/`, `amdgcn/`). Note `kpack/`, not
  `.kpack/`.
- Confirmed `gfx1035` coverage (152 matching files):
  - `kpack/{blas,fft,miopen,rand,rccl,rocalution,solver,sparse}_lib_gfx1035.kpack`
  - `lib/rocblas/library/Kernels.so-000-gfx1035.hsaco`
  - TensileLibrary `gfx1035` `.dat`/`.hsaco`/`.co` (`4xi8I`, `BB`, `BS`, `CC`,
    `DD`, `HH`, `HH_HPA`, `HS_HPA`, `I8I_HPA`, `SS`)
  - `lib/llvm/amdgcn/bitcode/oclc_isa_version_1035.bc`
- Toolchain and bundled sysdeps: `bin/hipcc`, `bin/rocminfo`,
  `lib/llvm/bin/clang++`, `lib/libamdhip64.so`, `lib/libhsa-runtime64.so`,
  `lib/librocblas.so`, `lib/libhipblas.so`, and `lib/rocm_sysdeps/lib`.

## Rationale

Using `extendModules` with `specialArgs = {rocmSdk = therock;}` keeps the default
`nixosConfigurations` byte-for-byte intact and avoids duplicating host modules.
Extracting directly into `$out` prevents doubling the multi-gigabyte archive on
the CI builder. Keeping `autoPatchelfIgnoreMissingDeps` narrow ensures core HIP,
HSA, rocBLAS, hipBLAS, and comgr libraries cannot silently stay unresolved.

## Compatibility and Rollback

- **Driver compatibility**: TheRock `10.2.0` userspace runtimes depend on the
  Proxmox host kernel `amdgpu`/`amdkfd` ioctl ABI. Confirm compatibility on live
  hardware with `rocminfo` and a smoke load before promoting either `-therock`
  output.
- **HSA override**: Omitting `HSA_OVERRIDE_GFX_VERSION` on
  `nixos-llamaswap-therock` is a hypothesis to test against the native `gfx1035`
  artifacts shipped in the tarball; keep the override on `nixos-llamaswap-rocm`
  until live GPU execution confirms it is unnecessary.
- **Rollback**: Default outputs (`nixos-radiance` and `nixos-llamaswap-rocm`) are
  untouched. If either `-therock` configuration fails to build, start, or serve,
  continue deploying the default output or run `nixos-rebuild switch --rollback`
  on the guest and revert the change on `nixos-ci`.

## Consequences and Open Verification

No performance claim is made until measured on the ROCm host under the workspace
battery and evaluation gates.

Still owed on `nixos-ci` and live guests (this dev host has no `nix`):

- Evaluate and build all four configurations on CI: `nixos-radiance`,
  `nixos-radiance-therock`, `nixos-llamaswap-rocm`, and `nixos-llamaswap-therock`.
- Verify `autoPatchelfHook` resolves every runtime dependency (including checking
  whether `libtinfo.so.5` or `libcrypt.so.1` warnings appear) and that the
  `rocmPackages` shim satisfies the pinned nixpkgs `llama-cpp` expression.
- Inspect linked runtimes (`ldd`/`readelf`), verify native `gfx1035` kernel and
  `rocBLAS` coverage, and confirm whether `HSA_OVERRIDE_GFX_VERSION` can be
  omitted on live hardware.
