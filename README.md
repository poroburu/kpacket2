# kpacket2 for Ashita v4

The plugin relays Final Fantasy XI packets to local tools using ZeroMQ. Run the parser on the same PC as the game.

## Install the Windows plugin

1. Close the game. Extract the **win-x86** ZIP for the plugin release, even on 64-bit Windows.
2. Copy `kpacket.dll` and the included `libzmq-mt-*.dll` together into the game's `plugins` directory.
3. Start the game with Ashita and type `/load kpacket`. Open kparser2 and choose **Live**.
4. To check the exact plugin version, run `kparser2.Cli.exe hello`. The Ashita load line omits the RC suffix.

## Features

- **Real-time Packet Streaming** - Live packet capture and distribution via ZeroMQ
- **Multi-Socket Architecture** - PUB/SUB for streaming, REQ/REP for commands, PUSH/PULL for reliability
- **Packet Classification** - Automatic categorization based on XiPackets documentation
- **JSON Serialization** - Human-readable packet format with metadata
- **Command Interface** - Local health checks and notifications
- **High Performance** - Multi-threaded design with minimal latency
- **Extensible** - Modular architecture for custom analyzers and tools

## Quick Start

### Prerequisites

- Windows 10/11
- Visual Studio 2019/2022 or compatible C++ compiler
- CMake 3.22+
- vcpkg package manager
- Ashita v4 SDK

### Required Dependencies

Install via vcpkg:
```bash
vcpkg install cppzmq:x86-windows nlohmann-json:x86-windows
```

### Building

From the root of this repository with the HorizonXI launcher SDK installed:

```powershell
.\build.ps1 -Package
```

That configures against the **installed** Ashita SDK (`%APPDATA%\HorizonXI-Launcher\HorizonXI\Game\plugins\sdk`) and writes a versioned artifact under `bin\staged\` without touching a running game. Use `-Deploy` before the next game launch to install `kpacket.dll` and `libzmq`.

Manual CMake:

1. Clone the repository with submodules
2. Point `ASHITA4_SDK_PATH` at the current launcher SDK (interface **4.30** as of Ashita 4.3)
3. Configure: `cmake --preset=x86-release-win`
4. Build: `cmake --build out/build/x86-release-win --config Release`

Rebuild after every HorizonXI / Ashita SDK bump. Ashita 4.3 requires the plugin to export `expCreatePlugin`, `expDestroyPlugin`, and `expGetInterfaceVersion`. A DLL built before 4.3 fails `/load` with **missing required exports** or an interface-version mismatch.

### Usage

1. Load the plugin in Ashita: `/load kpacket` (Ashita log: `ZMQ relay system initialized successfully`)
2. Start the packet monitor client: `./bin/examples/packet_monitor.exe`
3. Connect your tools to ZMQ endpoints:
   - `tcp://localhost:5555` - Packet streaming (SUB)
   - `tcp://localhost:5556` - Commands (REQ): `hello`, `status`, `stats`, **`echo`** / `notify` (prints a line in Ashita chat; not FFXI packet inject)
   - `tcp://localhost:5557` - Reliable queue (PULL)

In-game you should see `[kpacket] Recording started (120s)` when `kparser2.cli record` starts. Use `--prompt` for a second line (`Cast: Yell, Cure, Protect`). Parser builds and parser-only resets do not require restarting FFXI; deploy a new kpacket build before the next game launch.

## Packet Format

The default publisher sends a topic, JSON metadata, raw packet bytes and an optional raw chunk. The metadata includes a session ID and a message sequence number.

## Compatibility

The **kpacket2 v0.1.0-rc.2** candidate targets **kparser2 v0.1.0-rc.5** on wire **`kpacket.v1`**.

- Git semver is in the root [`VERSION`](VERSION) file; `hello` / `status` on `:5556` expose `release_version`. Ashita's load line uses the same semver packed into two decimals (`0.1.0` → `version: 0.10`) and author Poroburu.
- Wire `version` in JSON meta remains `v1` until a breaking protocol change.

## Documentation

See [docs/DESIGN.md](docs/DESIGN.md) for detailed architecture and implementation information.

See [docs/RELEASING.md](docs/RELEASING.md) for versioned GitHub releases.

## License

GNU Lesser General Public License v3.0
