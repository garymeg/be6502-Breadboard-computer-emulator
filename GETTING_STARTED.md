# be6502 Getting Started

For the complete, up-to-date user manuals (Python `venv` setup, unified 4-window layout, hotkeys, Monitor debugger/HEX/CRC, BASIC VIC/Sprite/Game extensions, **Hidden ROM Easter Eggs**, **Acorn MOS 1.20 + BBC BASIC II**, **BBC Logo**, and the 24-entry KERNAL Jump Table), see:

* **[`docs/GETTING_STARTED.md`](./docs/GETTING_STARTED.md)** — Full Getting Started & Command Reference
* **[`docs/BBC_BASIC_GUIDE.md`](./docs/BBC_BASIC_GUIDE.md)** — Complete Acorn MOS 1.20 + BBC BASIC II Guide (`roms/bbc_basic.bin`)
* **[`docs/BBC_LOGO_GUIDE.md`](./docs/BBC_LOGO_GUIDE.md)** — Complete BBC Logo Turtle Graphics Guide (`roms/bbc_logo.bin`)
* **[`docs/MEMORY_MAP.md`](./docs/MEMORY_MAP.md)** — Complete 64 KB Byte-by-Byte Memory Map
* **[`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md)** — Technical Architecture & KickAssembler Pipeline

## Quick Setup & Launch (`venv` + `requirements.txt`)

### Windows (PowerShell)
```powershell
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
python main.py
```
*(In Command Prompt `cmd.exe`, activate with `venv\Scripts\activate.bat`. On future runs, activate `venv` and run `python main.py`.)*

### Linux
```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
python main.py
```
*(On Debian/Ubuntu, install `python3-venv` and `python3-tk` if missing: `sudo apt install python3-venv python3-tk`. To leave the virtual environment later, run `deactivate`.)*

Use **`ROM → Load Custom ROM...`** to switch live between `roms/ar_basic.bin`, `roms/bbc_basic.bin`, and `roms/bbc_logo.bin`, and **`View → Reset Defaults`** to align all 4 windows into one centered workstation. In `ar_basic.bin`, type `B` in the Action Replay Monitor to boot Microsoft BASIC (`MON` returns to Monitor; `G` resumes). Press `F5` for Soft Reset, `F6` for Hard Reset, `F9` for NMI Freeze, and `Ctrl+V` to paste.
