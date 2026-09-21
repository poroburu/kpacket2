# Releasing kpacket2

Steps to publish a versioned GitHub release with the Ashita plugin DLL.

## Versioning

- Git semver lives in the root [`VERSION`](VERSION) file (e.g. `0.1.0-rc.1`).
- Wire protocol version stays in `zmq_relay` config (`protocol_version = "v1"`) until a breaking change.
- Ashita `GetVersion()` is `VERSION` packed into two decimals (`0.1.0` → `0.10`). The load line prints that as `version: 0.10`. Pre-release suffixes are not shown; `hello` / `status` still report the full `release_version`. Minor and patch must stay in `0`–`9`.

Update [`CHANGELOG.md`](CHANGELOG.md) before tagging. Keep git tags aligned with [kparser2](https://github.com/poroburu/kparser2) for RC/GA releases.

## Pre-release checklist

```powershell
cd C:\path\to\kpacket2
.\build.ps1 -Configuration Release
# optional oracle:
.\build.ps1 -Configuration Release -BuildExamples
# install only before the next game launch:
.\build.ps1 -Configuration Release -Deploy
```

The normal build stages a versioned artifact without touching a running game.
Use `-Deploy` only before the next game launch; parser builds and parser-only
resets do not require restarting FFXI. Verify `hello` / `status` on `:5556`
report `release_version` matching `VERSION` after loading the deployed plugin.

## Build release zip

```powershell
$ver = Get-Content VERSION | ForEach-Object { $_.Trim() }
$out = "dist/v$ver"
New-Item -ItemType Directory -Force -Path $out | Out-Null

Copy-Item bin\kpacket.dll $out\
Copy-Item README.md, CHANGELOG.md, LICENSE.md $out\

Compress-Archive -Path "$out/*" -DestinationPath "dist/kpacket2-v$ver-win-x86.zip" -Force
```

Copy any vcpkg runtime DLLs required beside `kpacket.dll` if your build links them dynamically.

## Tag and GitHub release

```powershell
git add VERSION CHANGELOG.md docs/RELEASING.md
git commit -m "Release v$ver"
git tag -a "v$ver" -m "kpacket2 v$ver"
git push origin main
git push origin "v$ver"

gh release create "v$ver" "dist/kpacket2-v$ver-win-x86.zip" `
  --title "kpacket2 v$ver" `
  --prerelease `
  --notes-file CHANGELOG.md
```

Tag **kpacket2 before kparser2** when releasing a paired RC.

## Install

1. Extract `kpacket.dll` (and any bundled runtime DLLs, including `libzmq-mt-*.dll`) to your Ashita `plugins/` folder.
2. `/load kpacket` in-game. Ashita 4.3 requires `expCreatePlugin`, `expDestroyPlugin`, and `expGetInterfaceVersion` (rebuild against the launcher SDK after updates).
3. Connect clients to `tcp://localhost:5555` and `tcp://localhost:5556`.
