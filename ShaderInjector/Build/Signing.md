# Release Signing

Release builds always generate `dsound.dll.sha256` and `dsound.dll.release.json`
beside the DLL. Signing occurs before these files are generated.

## Certificate-store signing

Install a trusted code-signing certificate in the current user's Windows
certificate store, then set its SHA-1 thumbprint before building:

```powershell
$env:SHADER_INJECTOR_SIGNING_CERT_SHA1 = "CERTIFICATE_THUMBPRINT"
$env:SHADER_INJECTOR_REQUIRE_SIGNING = "1"
```

Optional configuration:

```powershell
$env:SHADER_INJECTOR_TIMESTAMP_URL = "https://timestamp.digicert.com"
$env:SHADER_INJECTOR_SIGNTOOL_PATH = "C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\signtool.exe"
```

Build `Release|x64`. `FinalizeRelease.ps1` signs `dsound.dll`, verifies its
Authenticode signature, and writes the checksum and release manifest. With
`SHADER_INJECTOR_REQUIRE_SIGNING=1`, a missing certificate, signing failure, or
verification failure stops the build rather than producing a publishable artifact.

Without that setting, an unsigned artifact may still be produced for local testing,
but the build emits a warning and the release manifest records `valid: false`.

Never commit a PFX file, certificate password, private key, or signing-service
credential. CI should obtain signing credentials from its secret store.

## Package standalone and reLink downloads

After the x64 release build, prepare a **clean** folder per preset. For example,
`dist/maximum-dood/` should contain the complete runtime `ShaderInjector/`
folder and, optionally, a default `ShaderInjector.ini`. Include only files
intended for players. The script copies everything under `ShaderInjector/`,
including empty folders. Keep personal settings, logs, and caches out of it.

From the repository root, run this once per preset in Windows PowerShell.

```powershell
.\ShaderInjector\Build\PackageRelease.ps1 -PayloadDirectory .\dist\maximum-dood -Variant maximum-dood
```

The script uses the finalized `x64/Release/dsound.dll`, checksum, and release
manifest, ignoring any old DLL at the preset root. It checks the metadata
and uses the DLL version for the filenames and the reLink manifest.
For version 3.0.0 the two files in `x64/Release/Packages/` are

- `shader-injector-3-0-0-maximum-dood-standalone.zip` for extraction beside the game executable.
- `shader-injector-3-0-0-maximum-dood-reLink.zip` for extraction at the game root.

Omit `-Variant` for a single preset. Set `-TargetPath` to use a different
finalized DLL with its two sidecar files. Use `-OutputDirectory` to write
another copy without overwriting existing archives. Upload the desired
ZIPs as release assets after verification. Packaging runs locally and
does not publish anything or change the build.

Before publishing the managed ZIP, check that a compatible reLink version
with the `dualMode` adapter and overlay UI service is available. Extract each ZIP separately
and compare both DLL hashes with `dsound.dll.sha256`. Check that
`End/Mods/ShaderInjector/` in the managed layout contains the DLL and
`reFramework.json`, and that only the standalone layout installs a DLL
named `dsound.dll` beside the game executable. Test each installation
separately with the same preset. Both ZIPs include the SDK license.
Run [the cursor tests](../../Tests/reLink/Run.cmd) from an x64 Native Tools prompt.
