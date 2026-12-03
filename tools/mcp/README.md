# Godot MCP live-play harness (real input, real window, real logs)

Bộ này là cách **chơi thật** game qua MCP: inject input vào cửa sổ Godot đang chạy,
chụp ảnh màn hình, đọc `get_errors` / `get_debug_output`, rồi sửa lỗi tìm được.

## Server đang dùng

| | |
|---|---|
| Server | [`leftos/godot-mcp`](https://github.com/leftos/godot-mcp) `0.47.1+8b43bba` (77 tool) |
| Runtime | .NET 10 (`winget install Microsoft.DotNet.SDK.10`, đã test `10.0.15`) |
| Binary | `%LOCALAPPDATA%\godot-mcp\godot-mcp.exe` |
| Engine | repo tự chứa: `godot_engine/Godot_v4.7.2-stable_win64_console.exe` |

Lý do chọn leftos: nó thật sự **inject input** (`simulate_action`, `simulate_input`,
`stress_input`), **chụp màn hình** (`take_screenshot`) và **đọc lỗi runtime**
(`get_errors`, `get_debug_output`) trên tiến trình game đang chạy — khác với
harness in-engine (chỉ chạy kịch bản trong game, không có input thật).

### Cài lại từ đầu (một lần)

```powershell
winget install --id Microsoft.DotNet.SDK.10 -e          # runtime .NET 10
# tải installer của leftos/godot-mcp rồi chạy; nếu thư mục đích đã có
# %LOCALAPPDATA%\godot-mcp\update-check.json thì move nó đi trước (installer từ chối
# thư mục có file lạ):
#   mv "$env:LOCALAPPDATA\godot-mcp\update-check.json" "$env:LOCALAPPDATA\godot-mcp-update-check.bak.json"
```

Cấu hình MCP đã wire sẵn ở `.agents/mcp_config.json` (entry `godot-live`), với
`GODOT_PATH` trỏ engine console trong repo và `GODOT_PROJECT_PATH` trỏ repo.

## Chạy trong một lệnh

Client tự spawn server, tự `run_project`, và tự `stop_project` khi xong:

```bash
# 1) chơi thật: giữ phím chạy + nhảy nhịp đều, chụp ảnh mỗi 120 frame, đọc lỗi
node tools/mcp/godot_mcp_client.mjs --play res://levels/e2e_gallery.tscn --frames 840

# 2) kịch bản có sẵn (laser bật lại khi player đứng trong tia — bug đã fix)
node tools/mcp/godot_mcp_client.mjs --script tools/mcp/session_laser2.json

# 3) xem tool / schema
node tools/mcp/godot_mcp_client.mjs --list
node tools/mcp/godot_mcp_client.mjs --schema take_screenshot
```

`--play` nhận thêm `--jump-every`, `--shot-every`, `--hold p1_left|p1_right`,
`--session`, `--out .tmp/mcp`. Ảnh + log nằm trong `.tmp/mcp/` (đã gitignore).

## Quay video gameplay thật (mp4) — dùng cho promo

`record_mark` của server (real-time capture) ghi thẳng **cửa sổ game** ra H.264 + audio,
không cần OBS, không cần quay màn hình ngoài. Hai điều kiện: `ffmpeg.exe` và cửa sổ game
phải hiện (nên `run_project` chạy với `quiet: false`).

```bash
# ffmpeg: script tự lấy binary của imageio-ffmpeg; hoặc export FFMPEG_PATH=<ffmpeg.exe>
node tools/mcp/play_runner.mjs --all --record artifacts/promo --resolution 1280x720
python tools/movie/build_promo.py    # title card tiếng Việt + ghép 6 clip
```

Kết quả: `artifacts/promo/level_0N.mp4` (mỗi màn, 1280x720, 30 fps, AAC) và
`artifacts/promo/gdxv2_promo.mp4` (bản promo đầy đủ). Mỗi màn vẫn ghi
`tools/mcp/runs/level_0N.json` để kiểm `passed/gateDone/errors`.

## Tự tạo màn trong Level Editor rồi chơi + quay chapter

Harness `custom_gauntlet.mjs` dựng màn **bằng Level Editor thật trong game**
(`tools/mcp/custom_editor_build.gd`: sweep terrain, đặt block/triggers/nút/cổng,
goal + checkpoint, validate rồi save), sau đó F5 playtest và chơi thật 2 người
cùng lúc, cuối cùng dựng chapter video có tiêu đề + badge.

```bash
# 1) chỉ dựng màn + kiểm, không mở cửa sổ (dry)
node tools/mcp/custom_gauntlet.mjs --dry

# 2) dựng màn thật rồi quay: editor -> F5 -> route 2 người -> record_mark
node tools/mcp/custom_gauntlet.mjs --record artifacts/promo --resolution 1280x720

# 3) dựng chapter từ clip vừa quay (intro + gameplay + outro)
python tools/movie/build_custom_chapter.py
```

| File | Dùng để |
|---|---|
| `tools/mcp/custom_gauntlet.mjs` | harness: mở editor, dựng màn, F5, route 2P, record |
| `tools/mcp/custom_editor_build.gd` | script dựng màn trong editor (sweep + object + save) |
| `levels/custom/gdxv2_gauntlet.gdx.json` | level thật 80x14, 36 object, lưu từ editor |
| `tools/mcp/runs/custom_gauntlet.json` | evidence: `gateDone`, `attempts`, `errors`, `clip` |
| `tools/movie/build_custom_chapter.py` | dựng `artifacts/promo/gdxv2_custom_level.mp4` |
| `artifacts/promo/custom_level_info.json` | metadata chapter (độ dài, đoạn cắt) |

Lần chạy thật: `gateDone=true`, `attempts=0`, `errors=[]`, cả 2 vào goal;
clip gốc `artifacts/promo/custom_gauntlet_<timestamp>.mp4` (~32 s), chapter
`artifacts/promo/gdxv2_custom_level.mp4` (~37 s, 1280x720, 30 fps, H.264 + AAC).


## Chơi + xem màn hình live + can thiệp trong lúc chạy

Hai chế độ, cùng một server `leftos/godot-mcp` và cùng đường input thật
(`simulate_action` → cửa sổ Godot đang chạy; không teleport, không `set_position`,
không ghi state).

### A. Chạy kịch bản có sẵn, vừa chạy vừa xem màn hình

```bash
# chạy thật màn 2, ghi runs/level_02.json, đồng thời chụp 1 frame mỗi 75 frame game
node tools/mcp/play_runner.mjs --level 2 --shots 75

# tất cả màn 1..6, kèm frame live
node tools/mcp/play_runner.mjs --all --shots 90
```

- Frame live: `.tmp/mcp/runs/live_<màn>_NN.png` — file được ghi dần **trong lúc run
  đang chạy**, mở bằng trình xem ảnh bất kỳ là thấy màn hình real-time.
- Ảnh chỉ được chụp khi **không phím nào đang giữ**: một lần chụp tốn ~0.4 s thời
  gian thực mà game vẫn mô phỏng, nên chụp giữa lúc giữ phím sẽ kéo dài cú nhấn.
  Đo thật: bản đầu chụp giữa lúc đẩy hộp màn 2 làm hộp trôi quá nút (`x=780.6`,
  `LEVEL 2: ERROR`); sau khi hoãn ảnh tới lúc nhả phím, cùng lệnh cho
  `is_on=true`, hộp `x=1035.97`/`1050.79`, `passed=true`, 11 frame live.
- Ảnh mốc: `level_0N_box.png` (giữa màn) và `level_0N_end.png` (kết thúc).
- Bằng chứng: `tools/mcp/runs/level_0N.json` (`passed`, `gateDone`, `attempts`,
  `errors`, `seconds`, `steps[]`).

Đo thật lượt chạy màn 2 từ HEAD (`c79e8b7`), lệnh trên: **12 ảnh**, **29.9 s**,
`passed=true`, `gateDone=true`, `attempts=0`, `errors=0`, P1=(2198.1, 409.9),
P2=(2192.9, 409.9), hộp giữ nút `is_on=true` tại x=1050.79. Nhìn ảnh: frame 01
(t≈6 s) tàu chở P2 qua hố gai; frame 04 (t≈14.2 s) hộp đã nằm trên bàn nút, cửa
mở; frame 08 (t≈21.7 s) popup “HOÀN THÀNH!” 3 sao, “Số lần chết: 0”.

### B. Tự chơi / tự lái từng phím (real-time)

```bash
# mở game, giữ phải, nhảy theo nhịp, chụp ảnh mỗi 60 frame và đọc lỗi
node tools/mcp/godot_mcp_client.mjs --play res://levels/level_02.tscn \
  --frames 900 --jump-every 45 --shot-every 60 --hold p1_right --out .tmp/mcp
```

Muốn điều khiển từng phím thì gọi thẳng tool MCP (qua `--script <file.json>` có
`${REPO}`/`${GODOT}` thay thế, hoặc qua `startServer()` trong
`tools/mcp/godot_mcp_client.mjs`). Bộ tool dùng để chơi:

| Tool | Dùng để | Ví dụ tham số |
|---|---|---|
| `simulate_action` | nhấn / giữ / nhả phím thật | `{action:"p2_left", options:{mode:"press"}}` (`release`, `tap`) |
| `wait_for` | đồng hồ frame | `{condition:{frames:6}}` |
| `inspect_node` | đọc state, không ghi | `{node:"/root/LevelRoot/Players/PlayerP2", properties:["global_position","velocity","form","control_locked"]}` |
| `take_screenshot` | xem màn hình | `{path:".tmp/mcp/shot.png", responseMode:"path_only", options:{overwrite:true}}` |
| `get_errors` / `get_debug_output` | lỗi runtime + log | `{}` / `{limit:60}` |
| `run_script` | probe trong game (chỉ đọc) | `extends RefCounted` + `func execute(tree: SceneTree) -> Variant` |
| `stop_project` | đóng game | `{session:"gdx-play-2"}` |

Action id: `p1_left|p1_right|p1_jump|p1_action` và bộ `p2_*` tương ứng; `mode`
`press`/`release` để giữ/nhả, `tap` cho một nhịp. Mỗi lệnh nên kèm `session`
(`gdx-play-<màn>`) để trúng đúng tiến trình game. Xem toàn bộ tool bằng
`node tools/mcp/godot_mcp_client.mjs --list` và schema bằng `--schema simulate_action`.

## Recipe có sẵn

| File | Dùng để |
|---|---|
| `session_probe.json` | smoke test level_01: chạy, nhảy, 3 ảnh, đọc lỗi |
| `session_diag.json` | ground truth vị trí/velocity/form của P1 ở level_04 |
| `session_hunt_level04.json` | đi xuyên level_04: portal, dash, laser, respawn |
| `session_hunt2.json` | jump + `switch_form` giữa cú nhảy, chết vì laser, spam input lúc respawn |
| `session_laser2.json` | **hồi quy**: đứng sẵn trong tia lúc TẮT, chờ tia BẬT → phải chết |
| `session_laser3.json` | chẩn đoán: in `get_overlapping_areas()` của `HazardDetector` |
| `session_fuzz_gallery.json` | 500 input ngẫu nhiên trên gallery, đọc lỗi |
| `session_laser_reactivate.json` | bản đầu của phép thử laser (giữ làm lịch sử) |
| `session_gate_blocked.json` | level_03: P1 đi trên trần đâm vào vách ngăn (trước fix: kẹt `x=1225.9`) |
| `session_gate_open.json` | level_03: bấm cả 2 nút đồng thời rồi đi qua cửa (sau fix: `x=1908`) |
| `session_gate_open_06.json` | level_06: bản tương tự (sau fix: `x=1801.9`) |
| `hunt_box_pit.mjs` | soft-lock: chơi thật màn 2, đẩy hộp xuống hố gai rồi thử R / nút HOLD / cổng đích |
| `hud_probe.mjs` | đo HUD ở `--resolution WxH`: inset so với viền thẻ + chữ có tràn label không |
| `stress_reset.mjs` | level_01: bật TOGGLE → R → kiểm nút/bệ/player; hai player chồng nhau → R |

Mẫu một bước trong `--script`:

```json
{ "tool": "simulate_action", "args": { "action": "p1_jump", "options": { "mode": "tap" }, "session": "gdx-hunt" } }
```

`${REPO}` và `${GODOT}` trong JSON được thay bằng đường dẫn thật lúc chạy.

## Bug tìm được bằng vòng live này

**Tia laser bật lại không giết người đứng sẵn trong tia** (level_04, `LaserGate`
tại `x=1150`). Đo live: player đứng trong tia lúc TẮT, chờ `is_on == true`
+ 8 frame → `attempt_count` vẫn `0`, `get_overlapping_areas()` của
`HazardDetector` rỗng dù tia BẬT / `monitorable = true` / layer `8`. Nguyên nhân:
tắt `monitoring`/`monitorable`/layer thì Godot gỡ cặp area nhưng **không dựng lại**
khi bật lại. Fix: giữ tia luôn discoverable, gỡ/ráp `CollisionShape2D` mới là thứ
làm cặp va chạm được tạo lại; player quét lại hazard đang trùng mỗi frame.

Hồi quy: `tests/test_phase6_tools.gd::test_laser_reactivation_stays_discoverable`
(unit) và bước cuối của `levels/e2e_driver.gd` (physics thật).

**Vách ngăn màn 3/6 chôn trong cột đá tĩnh (màn không thể hoàn thành)**. Cả
`level_03` và `level_06` có một cột đá 2x6 nằm đúng chỗ `MiddleWall`/
`LowerWall`, chắn ngang làn trần. Đo live: bấm đủ 2 nút (cả hai `is_on = true`,
cửa đã trượt lên) nhưng P1 đảo trọng lực vẫn kẹt ở `x=1225.9` (level_03) —
cột tĩnh dày 96px chặn đường tới `ExitGravityPortal`. Fix: bỏ cột tĩnh khỏi
`ascii_map`, đặt `MiddleWall` ở `y=118` để nó đóng đúng làn trần và rút hẳn vào
trần khi mở. Hồi quy: `tests/test_phase7_levels.gd::test_gate_is_not_walled_off`
+ 3 session ở bảng trên.

## Kết quả chơi live (input thật, không teleport, không set vị trí)

`node tools/mcp/play_runner.mjs --level N` → `tools/mcp/runs/level_0N.json`
(`gateDone`, `attempts`, `errors`, `steps[]` có `walk`/`jump_to`/`fly`/`fly_lane`/`thrust_climb`/`death_at`).

| Màn | Kết quả | deaths | errors | Bằng chứng |
|---|---|---|---|---|
| 1 | PASSED | 5 | 0 | `runs/level_01.json` |
| 2 | PASSED | 0 | 0 | `runs/level_02.json` (gateDone, p1=2198 p2=2193) |
| 3 | PASSED | 0 | 0 | `runs/level_03.json` |
| 4 | PASSED | 0 | 0 | `runs/level_04.json` |
| 5 | PASSED | 2 | 0 | `runs/level_05.json` (gateDone, p1=2228 p2=2202) |
| 6 | PASSED | 0 | 0 | `runs/level_06.json` (gateDone, p1=2198 p2=2167) |

L3/L5/L6 chơi lại trên code hiện tại: cả ba PASSED (gateDone=true, errors=0) —
`runs/level_03.json`, `runs/level_05.json`, `runs/level_06.json`. L5 có 2 death ở bước
`walk p2 → 1000` (P2 rơi khỏi gờ 829.9), hồi sinh ở Checkpoint1 và route vẫn hoàn tất;
đây là 2 death đã giải thích, không phải softlock.
L4 (harness, cùng code game): PASSED attempts=0 errors=0. Hai lỗi timing cũ đã xử lý:
P1 chết khi poll đường bay vào tia (1150, cao 300..420) nên chuyển sang giữ phím liên
tục trong cửa sổ tối mới (`waitCycle`); P2 chết vì cú giữ phím 14 frame để trọng lực
kéo tụt vào `SpikeFloor` (1202..1298, đỉnh 402) rồi hồi sinh ở marker
`Checkpoint2/SpawnP2` (1424,380). Sửa: SHIP leo thẳng đứng bằng `thrustClimb` (giữ
Jump) từ x≈1012 lên y=214, rồi bay **phía trên** tia laser (đỉnh 300, trần 192) —
không còn đua với cửa sổ 0.8s — hạ xuống sàn sau khi đã qua tia và bãi gai.

L2 (harness, cùng code game): PASSED attempts=0 errors=0, p1=2198 p2=2193. P2 từng
kẹt ở x≈1274 — đó chính là **mặt trái của `DoorPlatform` đang đóng**
(1344 − 96/2 − 44/2), không phải tường/địa hình. Nguyên nhân đo bằng probe live dùng
lại bước đẩy cũ: cú đẩy thô đẩy hộp 1120 → 991 (quán tính còn 0 lực) rồi trôi tiếp
tới **793**, vượt hẳn qua bàn nút 964..1036; `is_on` lúc kiểm tra chỉ đúng vì **P2**
(x≈1056) còn chạm mép bàn nút ~2px. Khi P2 rời đi về phía cửa, nút HOLD nhả, cửa đóng
và P2 đứng chết ở 1274 (probe: `is_on=false`, `door=false`, `box=792.96`). Sửa: đẩy
từng nhịp 3–5 frame, nhả và chờ 36 frame cho hộp tắt quán tính, dừng ngay khi `is_on`
bật, tách P2 ra 1215 rồi kiểm tra lại `is_on` — hộp 1050.79, `button_after_p2` vẫn
true sau khi P2 qua 1744.

## Lỗi gameplay tìm được khi chơi thật

1. `characters/player.gd::_push_blocks` — `move_and_slide` triệt `velocity.x` nên khối
   không hề bị đẩy; lấy hướng theo input khi vận tốc bằng 0.
2. `components/coop_box.tscn` — thiếu ma sát phù hợp + khối lăn khi bị đẩy;
   thêm `PhysicsMaterial friction=0.2` và `lock_rotation`.
3. `components/gravity_portal.gd` — cờ `allowed_player` có trong scene nhưng script
   không đọc: cổng "P1_ONLY" đảo trọng lực cả P2.
4. `components/breakable_dash_block.gd` — chỉ vỡ qua `body_entered`; dash bắt đầu khi
   player đã áp sát tường thì event đã bắn trước đó ⇒ tường không bao giờ vỡ (softlock).
   Sửa: quét `get_overlapping_bodies()` mỗi frame.
5. `characters/player.gd` — air-dash bằng `action` không có tác dụng (code chỉ đọc
   `jump`, trái doc T4.07 "trên không: Jump hoặc Action").
6. `levels/level_03.tscn` — hành lang sàn chỉ 144px (player 44 + nhảy 117) nên đầu đập
   trần, không thể nhảy qua gai 24px; khoét giếng nhảy 432..816. `Checkpoint1` 520→440
   vì respawn cũ (584) chỉ cách mép chết của gai 25px.
7. `levels/level_04.tscn` — `DashPortal` là P1_ONLY nên P2 (cube) không có cách nào
   qua hố gai 192px ⇒ đổi thành BOTH.
8. `components/balanced_float_pair.gd` — target x lấy từ trung điểm hiện tại (tự tham
   chiếu) nên hai hộp bị đẩy ra xa nhau (96→147px) khi có người đè lên; neo về `_home`.

## Vòng 2 — hai lỗi còn lại của L5/L6

9. `components/coop_box.tscn` + `characters/player.gd` — hộp bị đẩy kẹt cứng ở x≈748
   (đo 3 lần, cùng một toạ độ). `run_script` trong phiên live cho thấy hộp
   `sleeping = true`, `vel = 0`, và **không có vật cản nào** phía trước (query
   `intersect_shape` chỉ thấy chính hộp + Area2D gai không chặn, ô đất phía trước rỗng).
   Nguyên nhân: `constant_force` không đánh thức RigidBody2D đang ngủ, nên khi hộp
   chạm đích rồi ngủ thì lực đẩy bị bỏ qua vĩnh viễn. Đã thêm `body.sleeping = false`
   trước khi gán lực; riêng màn 6 vẫn qua được cửa sync mà không cần hộp tới nút
   (đường bay y≈182 lọt giữa gai trần và cầu chưa nâng) — xem mục "còn mở".
10. `components/balanced_float_pair.gd` — implement đúng cơ chế cân bằng theo hint:
    dò người đứng trên từng hộp (shape query layer 2|4) rồi cho hộp đó lún 28px và
    hộp kia dâng đúng 28px (`drop_amount`), neo ngang về `to_local(global_position)`
    (trước đó trộn toạ độ cha/con nên hộp bị kéo lệch 600px), và `can_sleep = false`
    vì hộp ngủ thì cả lò xo lẫn lực đẩy đều mất tác dụng.
11. `levels/level_05.tscn` — bậc thang lên ButtonHigh bất khả thi: tile '-' là slab
    12px một chiều nhưng chặn cả từ dưới, mà cột 816..864 nằm dưới gờ 240 còn
    864..912 nằm dưới slab 144 → không có cột nào trống để nhảy lên. Đã dời gờ 240
    sang 720..816 để có cột trống. (Harness vẫn bỏ qua nhánh bonus này.)

## Vòng 3 — cơ chế đẩy hộp của màn 6 (đã sửa, đã chứng minh)

12. `characters/player.gd` — đẩy hộp không hề có tác dụng dù lực 700N. Chẩn đoán live
    bằng `run_script` tại chỗ hộp đứng yên: `freeze=false`, không có vật cản nào theo
    đúng mask của hộp (`intersect_shape` rỗng), `sleeping` đã tắt, nhưng quét 30 frame
    lực vẫn 0px dịch chuyển; trong khi một `apply_central_impulse(200)` đẩy nó đi 32px.
    Tức `constant_force` và `apply_central_force` không được tích phân ở đây, còn đường
    impulse thì có. Sửa: giữ `constant_force` (hợp đồng của test T6.09) và **thêm
    `apply_central_impulse(F * mass * delta)` mỗi frame** — vẫn là F*dt của một lực đẩy
    thật, không tăng lực, không teleport.
13. `characters/player.gd::_probe_pushable_blocks` — người chơi dừng cách hộp ~0.1-2px
    nên `get_slide_collision()` không còn báo hộp và lực đẩy tắt hẳn. Thêm dải dò mỏng
    8x36px ngay trước mặt (mask layer hộp) để vẫn đánh thức + đẩy hộp khi đang giữ hướng.

Bằng chứng live (`tools/mcp/runs/level_06.json`, step `floor_button`):
hộp **680 → 909.8**, `is_on = true`, P2 đứng ở 810.6 (ngoài bàn nút), tức
chỉ có hộp giữ nút sàn. Nút là HOLD nên trước đó không thể "ăn may": nếu hộp trượt khỏi
864..936 thì `is_on` sai ngay và run fail.

## Vòng 4 — soft-lock hộp rơi xuống hố gai (màn 2, đã sửa)

Chơi thật bằng `node tools/mcp/hunt_box_pit.mjs` (route tàu của L2, P2 xuống đất bên
phải hộp rồi giữ `p2_left`): hộp 1120 → 1080 → 991 (nút) → 901 → 782 → **rơi xuống hố
gai**, dừng ở `x=438.34, y=508.3, sleeping=true`; frame `.tmp/mcp/runs/box_pit.png`.
Đo state ngay sau đó: `is_on=false`, `door.is_open=false`, `gate._done=false`. Trước fix,
bấm R (`game_restart_checkpoint`) chỉ hồi sinh 2 player, hộp **vẫn 438.34/508.3** ⇒ nút
HOLD chỉ mở khi có người đứng đè, mà `DualExitGate` đòi cả 2 player ⇒ **màn không thể
thắng** (chỉ thoát bằng pause → Restart, mất cả màn).

14. `components/floating_box.gd` — hộp không nằm trong nhóm `checkpoint_resettable`
    nên không có đường về. Thêm `_home` lúc `_ready` + `reset_to_checkpoint()` (về chỗ
    cũ, zero velocity, bỏ ngủ); `level_controller` đã sẵn vòng lặp reset nhóm này.
    Sau fix, cùng run: hộp rơi xuống `x=522.06, y=508.3` (P2 còn sống ở gờ 765,
    `attempts=0`), bấm R → hộp **về 1120/412.3**, `attempts=1`; P2 bước lên nút →
    `is_on=true, door=true`, bước ra → `false` (frame `box_pit_after_respawn.png`).
15. `components/pressure_button.gd::reset_to_checkpoint` — xoá sạch `_bodies` khi hồi
    sinh, nhưng vật đang **đứng yên** trên bàn (hộp) không bắn `body_entered` lần nữa,
    nên nút tắt vĩnh viễn dù hộp vẫn nằm trên: đo được hộp `x=989.15` (trong bàn
    964..1036) mà `is_on=false` sau một lần P2 chết. Giờ chỉ reset latch/press_time và
    tính lại `is_on` từ `_bodies`; `body_exited` (do hồi sinh dịch player ra) tự lo phần
    còn lại.

Hồi quy: `tests/test_phase6_tools.gd::test_hold_button_keeps_resting_body_after_respawn`
và `tests/test_phase7_levels.gd::test_level_02_coop_box_returns_home_on_respawn`.

### HUD ở độ phân giải khác 960×540

`node tools/mcp/hud_probe.mjs --resolution 1280x720` (và `1024x768`, `960x540`) — chạy
thật rồi đọc rect trong game:

| Cửa sổ | Viewport | Inset trái/phải | Chữ rộng nhất | Kết quả |
|---|---|---|---|---|
| 960×540 | 1920×1080 | 46 / 46 | 160 ≤ 270 | vừa khung |
| 1280×720 | 1920×1080 | 46 / 46 | 160 ≤ 270 | vừa khung |
| 1024×768 (4:3) | 1920×1440 | 46 / 46 | 160 ≤ 270 | vừa khung |

Inset đo từ mép thẻ, viền thẻ vẽ 36px ⇒ còn 10px nền tối mỗi bên; ảnh
`.tmp/mcp/runs/hud_<WxH>.png`. Không phải sửa anchor: các cột neo theo cạnh phải nên
inset không đổi khi viewport đổi tỉ lệ; assertion `test_phase8_ui.gd` giữ mốc ≥ 40px.

## Vòng 5 — chơi thật màn 1/3/4/5 và các tổ hợp reset

Chơi trọn bằng `play_runner` (input thật):

| Màn | Kết quả | attempts | Ghi chú |
|---|---|---|---|
| 1 | PASSED gateDone | 5 | sau khi sửa route ButtonC (dưới) |
| 3 | PASSED gateDone | 0 | |
| 4 | PASSED gateDone | 0 | phải chạy **không** `--shots` |
| 5 | PASSED gateDone | 2 | 2 death cũ ở bước walk P2 |

**Route màn 1 đứng 24px lệch chỗ** (harness): sau khi stack, P1 leo lên plateau và
dừng ở `x=2076` trong khi bàn `ButtonC` (HOLD) kết thúc ở ~2052 ⇒ `is_on=false`, bệ
`Lift` không bao giờ nâng P2, P2 kẹt dưới chân tường ở `x=1898` và **3 run liên tiếp**
đều `NOT COMPLETED` dù P1 đã ở trên. Sửa: kiểm `ButtonC.is_on`, nếu tắt thì lùi P1
từng nhịp 6 frame đến khi nút bật (đo sau fix: P1 `x=2006`, `is_on=true`, P2 được bệ
đưa lên `2222` rồi cả hai vào cổng → PASSED). Đây là lỗi của route, không phải của màn:
người chơi thật chỉ cần bước lùi lại.

`--shots` vẫn đổi kết quả các route phụ thuộc **thời gian** (laser chu kỳ): L4 với
`--shots 90` chết ở `x=1174, y=349` (DASH) và fail; cùng code chạy không ảnh thì PASSED
`attempts=0`. Ảnh live chỉ hoãn tới lúc nhả phím, nhưng frame trôi thêm vẫn đổi pha laser.

**Tổ hợp reset trên màn 1** (`node tools/mcp/stress_reset.mjs`, 9/9 check PASS):

| Bước | State đo được |
|---|---|
| spawn | `ButtonA=false`, `WalkwayCyan1.y=240` |
| P1 đứng ButtonA (TOGGLE) | `is_on=true`, bệ `y=240→360` |
| bấm R khi nút đang latch | `is_on=false`, bệ về `240`, P1/P2 `(824, 952)` unlocked |
| P1 bấm lại | `is_on=true`, bệ `360` (vẫn chơi được) |
| P2 đứng trên đầu P1 (`x=1037/1071`) rồi R | respawn tách nhau `(824, 952)`, unlocked, nút off |

Không có trạng thái kẹt/cổng mở sai sau các tổ hợp này; state lưu ở
`runs/stress_reset_level01.json`.
