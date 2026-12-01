# Pokémon Stadium Recomp — PlayStation 4 Port

A port of **Pokémon Stadium** (Nintendo 64, US v1.0) to **PlayStation 4** (Orbis OS), built on top of a static N64-to-native recompilation foundation.

This project adapts the recompiled game core to run natively on PS4 hardware, with a dedicated platform layer for graphics (Vulkan), audio, input, and filesystem.

---

## About the Project

**Pokémon Stadium Recomp** is a static recompilation of the Nintendo 64 game *Pokémon Stadium*, converting the original console code into natively executable code. This repository is the **PlayStation 4 port** of that foundation, focused on:

- Running the game natively on original PS4 hardware
- Maintaining compatibility with game features (battles, GB Tower, Transfer Pak)
- Achieving stable performance (target: 30 FPS)
- Providing an open base for community contributions

The N64 recompilation is the **technical foundation** upon which this port is built, but the focus of this repository is the adaptation to the PlayStation 4 ecosystem.

---

## Project Status

| Component | Status |
|-----------|--------|
| Boot on PS4 | ✅ Working |
| Graphics (Vulkan/Orbis) | ✅ Working |
| Audio | ⚠️ Partial (crackle possible) |
| Save Data | ❌ Disabled (under investigation) |
| GB Tower | ✅ Working |
| Transfer Pak | ✅ Working |
| Performance | 🔄 Target: stable 30 FPS (optimization in progress) |
| Battles | ✅ Working |
| Cups / Gym Leader Castle | ⚠️ Not yet tested end-to-end |

See [`docs/PS4_FPS_INVESTIGATION_LOG.md`](docs/PS4_FPS_INVESTIGATION_LOG.md) for the detailed performance investigation log.

---

## System Requirements

### For Development
- WSL2 with Ubuntu (recommended)
- OpenOrbis SDK / PkgTool.Core
- CMake 3.20+
- C/C++ compiler (clang/gcc)
- Python 3
- Git

### To Run on Console
- PlayStation 4 (firmware compatible with GoldHEN)
- GoldHEN installed and active
- GoldHEN FTP server enabled (port 2121)
- Generated `.pkg` file from the build

---

## Getting Started

### 1. Clone the Repository

```bash
git clone https://github.com/heliojoaquim/PokemonStadiumRecomp.git
cd PokemonStadiumRecomp
```

### 2. Prepare the Build Environment

The project depends on submodules and external tools that must be initialized:

```bash
# Linux / WSL
chmod +x setup.sh && ./setup.sh

# Windows
setup.bat
```

The setup script:
- Initializes submodules (`lib/rt64`, `lib/N64ModernRuntime`, `n64recomp`)
- Configures the build environment
- Prepares the output directory (`output/`)

### 3. Obtain the Game ROM

You need a legal copy of *Pokémon Stadium (US v1.0)*:

| Field | Value |
|-------|-------|
| Title | Pokémon Stadium (US, v1.0) |
| MD5 | `ed1378bc12115f71209a77844965ba50` |
| Size | 33,554,432 bytes (32 MB) |
| Format | `.z64` (big-endian, magic `80 37 12 40`) |

> ⚠️ Rev A (v1.1) is **not compatible**. The pret disassembly targets v1.0 specifically.

Place the ROM as `baserom.z64` in the project root (gitignored, not redistributed).

### 4. Build and Generate the PKG

```bash
# Full build with automatic send to PS4 (best-effort)
powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target gate-b -Ps4Ip <PS4_IP>

# Build only, no send
powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target gate-a2 -NoSend
```

The PKG will be generated in `output/` and can be installed on the PS4 via GoldHEN Package Installer.

### 5. Install on PS4

1. Generate the PKG as described above
2. Send the `.pkg` file to `/data/pkg/` on the PS4 (via FTP, port 2121)
3. On the console: **Settings → GoldHEN → Package Installer**
4. Select the PKG and install

---

## Repository Structure

```
PokemonStadiumRecomp/
├── baserom.z64              # Game ROM (gitignored, bring your own legal copy)
├── disasm/                  # pret/pokestadium disassembly (submodule)
├── generated/               # N64 recompiler output (native C)
├── lib/                     # Dependencies (rt64, N64ModernRuntime)
├── n64recomp/               # N64 static recompilation engine
├── ps4_game/                # PS4 platform layer
│   ├── main_ps4.cpp         # PS4 entry point
│   └── CMakeLists.txt       # PS4 build configuration
├── docs/                    # Documentation
│   ├── PS4_FPS_INVESTIGATION_LOG.md  # FPS investigation log
│   └── graphics.md            # Anti-aliasing and supersampling options
├── tools/                   # Game-specific tools
├── tests/                   # Regression tests
├── game.toml                # N64Recomp configuration
├── CMakeLists.txt           # Build entrypoint
├── setup.sh / setup.bat     # Environment provisioning
└── README.md
```

---

## Technologies

- **Static recompilation**: Based on [N64Recomp](https://github.com/N64Recomp/N64Recomp)
- **Runtime**: [N64ModernRuntime](https://github.com/mstan/N64ModernRuntime)
- **Rendering**: [rt64](https://github.com/mstan/rt64) (Vulkan)
- **PS4 Graphics**: Vulkan over RADV/Orbis with `VideoOut` (`ORBIS_VIDEO_OUT_FLIP_30HZ`)
- **Platform**: PlayStation 4 (Orbis OS)
- **Languages**: C, C++, PowerShell (build scripts)

---

## Contributing

This is an open source project. Contributions are welcome:

1. Fork the repository
2. Create a branch for your feature (`git checkout -b feature/your-feature`)
3. Commit your changes (`git commit -m 'feat: description of change'`)
4. Push to the branch (`git push origin feature/your-feature`)
5. Open a Pull Request

Before contributing, read the [`DEBUG.md`](DEBUG.md) to understand the debugging and divergence protocol.

---

## License

This project is distributed under the **GNU General Public License v3.0** — see the [`COPYING`](COPYING) file.

The project is built from components under their own licenses, whose terms and copyright notices are retained in their respective repositories:

| Component | License |
|-----------|---------|
| Pokémon Stadium Recomp (this project) | GPL-3.0 |
| N64ModernRuntime | GPL-3.0 |
| N64Recomp | MIT |
| rt64 | MIT |

Original game assets are **not included**. A legal copy of *Pokémon Stadium (US v1.0)* is required to build or run this project.

---

## Acknowledgments

- [pret/pokestadium](https://github.com/pret/pokestadium) — Pokémon Stadium disassembly this project builds on
- [N64Recomp](https://github.com/N64Recomp/N64Recomp) — Static recompilation toolchain
- [N64ModernRuntime](https://github.com/mstan/N64ModernRuntime) — Runtime replacing the N64 operating system
- [rt64](https://github.com/mstan/rt64) — Graphics renderer
- [ares](https://ares-emu.net/) — Accuracy reference emulator

---

<sup>Pokémon Stadium Recomp — PlayStation 4 Port</sup>