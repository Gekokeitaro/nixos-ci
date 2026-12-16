# Radiance

Use `caveman`. Read [ADR 0019](../../docs/adr/0019-radiance-native-rdna2.md)
before changing device selection or exposing the service. No secrets: the
unauthenticated listener stays local. Reserve the shared GPU before manual use.

For source updates, verify the flat tarball digest and review upstream
`CMakeLists.txt`, `libr2d/CMakeLists.txt` and `core/fleet/config.cpp`.
Keep the model file in `ExecCondition` aligned with `radiance.yaml`.
Run the [offline and host checks](README.md) after changing either.
