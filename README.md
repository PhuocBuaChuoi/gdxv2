# 🎮 gdxv2 — Neon Co-op

> **Game 2D co-op 2 người chơi** · **Engine:** Godot 4.7.2 · **Language:** GDScript 2.0 · **Renderer:** GL Compatibility · **Resolution:** 1920×1080

Hai người chơi cùng vượt qua 6 màn campaign — đổi hình dạng (Cube / Ship / UFO / Dash) qua portal, phối hợp qua button, crate, cổng năng lượng, kèm level editor + workshop màn custom.

---

## 📋 Mục lục

- [Giới thiệu](#giới-thiệu)
- [Tính năng chính](#tính-năng-chính-features)
- [Yêu cầu hệ thống](#yêu-cầu-hệ-thống)
- [Cài đặt & Khởi chạy](#cài-đặt--khởi-chạy)
- [Kiểm thử](#kiểm-thử)
- [Cấu trúc dự án](#cấu-trúc-dự-án)
- [Level Editor & màn Custom](#level-editor--màn-custom)
- [🤖 Hướng dẫn cho AI Agents](#-hướng-dẫn-cho-ai-agents)
- [Git Workflow](#git-workflow)
- [Quy ước code](#quy-ước-code)
- [Tools & MCP](#tools--mcp)
- [Packaging / Release](#packaging--release)

---

## Giới thiệu

`gdxv2` (tên product: **gdxv2 - Neon Co-op**) là game platformer co-op 2 người:

- **P1:** `A/D` di chuyển · `W`/`Space` nhảy · `S` tương tác (tether)
- **P2:** `←/→` di chuyển · `↑` nhảy · `↓` tương tác
- **R:** về checkpoint · `Esc`: pause

Điểm lõi: mỗi player tự đổi hình qua **Form Portal** (Cube → Ship → UFO → Dash), các cơ chế chỉ **một trong hai người** mới kích hoạt được (button `P1_ONLY` / `P2_ONLY`, cổng EnergyGate cao 144px, tether kéo crate…) nên phải phối hợp mới qua màn.

---

## Tính năng chính (Features)

| Nhóm | Nội dung |
|---|---|
| **Campaign** | 6 màn `level_01..06`, checkpoint, DualExitGate, attempt/death/time tracking |
| **4 hình dạng** | Cube, Ship, UFO, Dash — FSM 4 state (`scripts/*_state.gd`), portal/pad/orb chuyển hình |
| **Cơ chế co-op** | PressureButton (single/pair/simultaneous), CoopBox + tether, EnergyGate, BreakableDashWall, BalancedFloatPair, laser theo nhịp |
| **Level Editor** | Editor riêng (`ui/level_editor.tscn`): palette drag-drop, paint ô, wire trigger/pair, inspector props, undo/redo, copy-paste, playtest F5 |
| **Workshop hub** | List / import / export / duplicate / delete màn `.gdx.json` portable (`ui/custom_levels_hub.tscn`) |
| **Audio** | Chiptune SFX + BGM sinh bằng code 16-bit PCM (`autoloads/audio_manager.gd`), không cần file ngoài |
| **UI/UX** | Menu, Level Select, HUD, Pause, Complete popup, Skin Shop, keybind settings |
| **Cosmetics** | 5 skin (`resources/character_skins.gd`), coin thưởng, 4 UI theme: CYBER_CYAN / SOLAR_GOLD / CRIMSON_SYNTH / EMERALD_MATRIX |
| **i18n** | 5 ngôn ngữ: `vi` `en` `ja` `zh` `fr` (`resources/lang/`) |
| **Online** | Epic Online Services SDK + EAC fail-hard guard (`addons/epic-online-services-godot`, `autoloads/eos_eac_manager.gd`) |
| **Bảo vệ asset** | `AssetVault` — AES-256 + zstd per-resource, có tamper-guard |
| **VFX** | Death explosion, ground sparks, motion trail (`vfx/`), cyber FX overlay |

---

## Yêu cầu hệ thống

| Thành phần | Yêu cầu |
|---|---|
| Godot Engine | 4.7.2 stable (binary local trong `godot_engine/`, không commit) |
| OS | Windows 10/11 (chính), Linux, macOS |
| GPU | OpenGL 3.3+ (GL Compatibility) — Vulkan khuyến nghị |
| RAM | ≥ 4 GB |
| Dev extras | Node.js ≥ 18 (tools MCP), PowerShell 5.1, Python 3 (asset pipeline) |

---

## Cài đặt & Khởi chạy

```powershell
# 1. Clone repo
git clone https://github.com/PhuocBuaChuoi/gdxv2.git
cd gdxv2

# 2. Mở Godot 4.7.2 → Import → chọn project.godot
#    (hoặc chạy binary console local nếu có)
.\godot_engine\Godot_v4.7.2-stable_win64_console.exe --path .

# 3. Nhấn F5 để chạy — entry: ui/main_menu.tscn
```

Không có bước build/compile — Godot tự import asset khi mở project.

---

## Kiểm thử

```powershell
# Bắt buộc xanh trước khi commit / PR (exit 0 = pass)
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1

# Chạy nhanh, bỏ qua bước import asset
$env:GDX_SKIP_IMPORT = "1"
powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
```

- **17 suite** headless, **3902 checks** — tự discover `tests/test_*.gd`, tự chạy tuần tự.
- Base class: `tests/gdx_test.gd` · Runner: `tests/test_runner.gd`
- Dùng **Windows PowerShell 5.1** (`powershell`), không phải `pwsh`.
- Cảnh báo `EAC` / `AssetVault: Tampered chunk rejected` trong log là **có chủ đích** (test giả lập), không phải lỗi.

---

## Cấu trúc dự án

```
gdxv2/
├── project.godot           # Config, autoloads, input map, physics layers — sửa cực hiếm
├── CHECKLIST.txt           # WBS gốc 9 giai đoạn (T1–T9)
├── BONUS_CHECKLIST.md      # Checklist bonus
│
├── autoloads/              # Events (signal bus) · LevelManager · AudioManager
│                           # AssetVault · EosEacManager · GodotMcpRuntime
├── characters/             # player.gd/.tscn — FSM dùng chung cho P1/P2
├── scripts/                # 4 form state + FSM + visual_root + procedural_shapes
│   └── custom/             # custom_level_builder / catalog / store / importer
├── components/             # Portal, EnergyGate, hazard, button, crate, checkpoint, camera
├── levels/                 # base_level + level_01..06 + e2e_gallery + AUTHORING.md
├── ui/                     # main_menu, level_select, HUD, pause, popup, editor, hub, skin_shop
├── vfx/                    # death_explosion / ground_sparks / motion_trail
├── resources/              # lang/ (5 locale), theme, character_skins, provenance
├── assets/sprites/         # Pixel-art (AI + procedural), skins/, app_icon
├── scenes/main/            # Main.tscn (entry cũ — entry hiện tại là ui/main_menu.tscn)
│
├── tests/                  # 17 suite headless + runner + base class
├── tools/                  # run_tests.ps1, claim.ps1, asset generators, mcp/
│   └── mcp/                # Live-play harness (input thật, screenshot, evidence runs/)
├── packaging/              # gdxv2_installer.iss (Inno Setup)
├── export_presets.cfg      # Windows Desktop (+ bản AES-256 PCK)
├── addons/                 # epic-online-services-godot, godot_mcp
└── .agents/                # COLLAB.md + ownership.json (claim registry) + mcp_config.json
```

> **Không commit:** `godot_engine/`, `.godot/`, `*.import`, `*.uid`, `scratch/`, `artifacts/`, `build/`, `override.cfg`, secret (`*.key`, `*.pem`, `resources/eos_credentials.cfg`, `packaging/secrets/`).

---

## Level Editor & màn Custom

- Vào từ menu → **LEVEL EDITOR**, hoặc sửa màn có sẵn từ hub.
- Lưu ra **`.gdx.json`** — file JSON portable (không phụ thuộc scene), chia sẻ được bằng copy clipboard hay import đường dẫn file.
- Hub (`ui/custom_levels_hub.tscn`): list, chơi thử, duplicate, delete, import (file path hoặc JSON payload).
- Màn custom tự xuất hiện trong **LEVEL SELECT** (mục `[Custom]`).
- Quy tắc validate: phải có `ascii_map` không rỗng, Spawn P1/P2, DualExitGate; UID object phải duy nhất.
- Sơ đồ viết màn tay: `levels/AUTHORING.md`.

---

## 🤖 Hướng dẫn cho AI Agents

> **⚠️ ĐỌC KỸ TRƯỚC KHI BẮT ĐẦU** — dành riêng cho AI agent làm việc trên dự án này.
> Guide song song (local-only, không trong repo): `CLIXAD.md`.

### Nguyên tắc tuyệt đối

1. **LUÔN commit trước khi bắt đầu task mới**
   ```powershell
   git status          # working tree phải sạch trước khi nhận task mới
   ```

2. **Làm việc trên branch riêng, KHÔNG commit thẳng `master`**
   ```powershell
   git checkout -b feature/<tên-task>     # hoặc fix/<tên-bug>
   ```

3. **Commit thường xuyên, message có ý nghĩa**
   ```powershell
   git commit -m "<type>(<scope>): <mô tả ngắn>"
   # feat | fix | refactor | docs | test | chore | assets | config
   #VD: git commit -m "feat(player): them double-jump cho Cube"
   ```

4. **Test XANH trước khi push — bắt buộc**
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1   # exit 0 = xanh
   ```

### Claim file trước khi sửa (chống đụng độ)

Registry: `.agents/ownership.json`, quy trình đầy đủ: `.agents/COLLAB.md`.

```powershell
# 1. git pull, đọc registry — có claim active trùng paths thì KHÔNG làm
# 2. Đăng ký claim
powershell -ExecutionPolicy Bypass -File tools/claim.ps1 `
  -Owner "<tên-agent>" -Id "<task-id>" `
  -Paths "<paths,cách-nhau-phẩy>" -Branch "feature/<task>" -Status active

# 3. Commit claim riêng để agent khác thấy
git add .agents/ownership.json
git commit -m "chore(claim): <task-id> giu <paths>"
```

Nếu overlap với claim `active` của người khác → **dừng lại**, thỏa thuận (chia file / nhường / review chéo) rồi mới làm tiếp.

### Quy tắc chống đụng độ

**KHÔNG bao giờ:**
- Sửa cùng `.tscn` với agent khác đang claim
- Commit `.godot/`, `*.import`, `*.uid`, `scratch/`, `artifacts/`
- Force push, hoặc merge mà không resolve conflict
- Đặt `main`/`develop` làm đích pull — **branch mặc định của repo là `master`**

**LUÔN LUÔN:**
- `git pull origin master` trước khi bắt đầu
- Rebase/merge `master` thường xuyên
- Push branch riêng + tạo Pull Request: https://github.com/PhuocBuaChuoi/gdxv2
- Ghi trong commit message file nào đang được sửa

> `*.lock` nằm trong `.gitignore` (không commit lock file) — dùng claim registry thay cho lock file.

### Files quan trọng — cẩn thận khi sửa

| File / thư mục | Mức rủi ro | Ghi chú |
|---|---|---|
| `project.godot` | 🔴 Rất cao | Autoloads, input map, physics layers |
| `autoloads/*.gd` | 🟠 Cao | Ảnh hưởng toàn dự án (Events/LevelManager/…) |
| `characters/player.gd` | 🟠 Cao | FSM dùng chung P1/P2, dễ regression |
| `levels/level_0*.tscn` | 🟡 Trung bình | Mỗi màn 1 file, test `test_phase7_*` bao phủ |
| `scripts/custom/*` | 🟡 Trung bình | Sanitize/validate JSON — có test bao |
| `assets/*`, `vfx/*` | 🟢 Thấp | Thường không conflict |

### Phối hợp nhiều agent

- Đọc `.agents/COLLAB.md` + claim trong `.agents/ownership.json` trước khi sửa file — áp dụng cho cả agent và người.
- Test bao phủ: `tests/test_collab_registry.gd` kiểm tra registry hợp lệ.

---

## Git Workflow

### Branch naming

```
master            — production, luôn xanh, không commit trực tiếp
feature/<name>    — tính năng mới
fix/<name>        — sửa bug
hotfix/<name>     — sửa gấp trên master
```

### Merge Strategy

- **Squash and Merge** cho feature branch nhỏ
- **Merge Commit** cho feature branch lớn nhiều commit có ý nghĩa
- **KHÔNG rebase** trên shared branches

---

## Quy ước code

### GDScript Style Guide

```gdscript
# ✅ snake_case cho biến và hàm
var player_speed: float = 200.0
var is_jumping: bool = false

func move_player(delta: float) -> void:
    pass

# ✅ PascalCase cho class
class_name PlayerController
extends CharacterBody2D

# ✅ SCREAMING_SNAKE_CASE cho constants
const MAX_JUMP_HEIGHT: int = 150

# ✅ Luôn khai báo type
var health: int = 100
@export var speed: float = 200.0

# ✅ Setter export phải tự áp dụng (bug cũ: đổi giá trị không tự refresh)
@export_enum("FOREST", "BRIGHT") var background: String = "FOREST":
    set(value):
        background = value
        if is_inside_tree():
            apply_background()
```

### Scene / Node naming

- Nodes: PascalCase (`PlayerSprite`, `EnergyGate`)
- Scene files: `snake_case.tscn` (`level_01.tscn`, `level_editor.tscn`)
- Script files: `snake_case.gd` (`player.gd`, `energy_gate.gd`)

---

## Tools & MCP

### Test &协作

| Tool | Cách dùng |
|---|---|
| `tools/run_tests.ps1` | Chạy toàn bộ suite headless |
| `tools/claim.ps1` | Đăng ký claim file vào `.agents/ownership.json` |
| `tools/build_tileset.ps1` | Build tileset neon |

### Asset pipeline (Python)

`tools/generate_*.py`, `pixellab_client.py`, `pixellab_mcp_server.py`, `process_ai_assets.py` — sinh/ xử lý pixel-art.

### Live-play MCP (chơi thử thật)

Harness trong `tools/mcp/` — inject input vào cửa sổ Godot đang chạy, chụp ảnh từng frame, đọc lỗi runtime, ghi evidence vào `tools/mcp/runs/`:

```bash
# Server: leftos/godot-mcp (.NET 10) — cấu hình ở .agents/mcp_config.json (entry godot-live)
node tools/mcp/godot_mcp_client.mjs --play res://levels/e2e_gallery.tscn --frames 840
node tools/mcp/play_runner.mjs --level 1        # playthrough 1 màn, ghi evidence
```

Chi tiết: `tools/mcp/README.md`.

---

## Packaging / Release

```powershell
# Export Windows (2 preset trong export_presets.cfg):
#   - "Windows Desktop"
#   - "Windows Desktop (AES-256 Engine PCK)"  ← bản bảo vệ bằng AssetVault

# Installer Inno Setup (OS-aware):
iscc packaging\gdxv2_installer.iss      # → GDXv2 1.0.0
```

- Secret/credential **không bao giờ** nằm trong repo: `resources/eos_credentials.cfg`, `packaging/secrets/`, `*.key/*.pem` đều bị `.gitignore`.
- Test bao gồm guard: `tests/test_packaging_eac_vault.gd`.

---

## License

*Chưa xác định — cập nhật sau*

---

*Cập nhật lần cuối: 2026-12-03 · Repo: https://github.com/PhuocBuaChuoi/gdxv2*
