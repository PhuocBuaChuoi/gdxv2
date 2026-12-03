// Custom-level promo run: open the in-game Level Editor, build the gauntlet
// through the editor's own API (visible on screen), press F5, then play the
// playtest with REAL injected keyboard input for both players and record it
// with MCP record_mark (real-time window capture, game audio).
//
// Usage:
//   node tools/mcp/custom_gauntlet.mjs --record artifacts/promo --resolution 1280x720
//   node tools/mcp/custom_gauntlet.mjs --dry            # no capture, still plays
//
// Evidence: tools/mcp/runs/custom_gauntlet.json

import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { startServer, REPO } from "./godot_mcp_client.mjs";

const RUNS_DIR = join(REPO, "tools", "mcp", "runs");
const LEVEL_PATH = join(REPO, "levels", "custom", "gdxv2_gauntlet.gdx.json");
const BUILD_SCRIPT = readFileSync(join(REPO, "tools", "mcp", "custom_editor_build.gd"), "utf8");
const REC_DIR = arg("--record", null);
const RESOLUTION = arg("--resolution", "1280x720");
const SESSION = "gdx-custom";

if (REC_DIR && !process.env.FFMPEG_PATH) {
  try {
    const ff = execFileSync(
      "python",
      ["-c", "import imageio_ffmpeg;print(imageio_ffmpeg.get_ffmpeg_exe())"],
      { encoding: "utf8" }
    ).trim();
    if (ff) process.env.FFMPEG_PATH = ff;
  } catch {
    // record_mark will report the missing ffmpeg
  }
}

function arg(flag, dflt) {
  const i = process.argv.indexOf(flag);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : dflt;
}

// ---------------------------------------------------------------------------
// Level: 72x14, four acts. Everything is a real .gdx.json object of the editor.
// ---------------------------------------------------------------------------
const COLS = 80;
const ROWS = 14;
const TYPE_TO_CONTAINER = {
  SpikeHazard: "Hazards",
  LaserHazard: "Hazards",
  FormPortal: "Portals",
  GravityPortal: "Portals",
  JumpPad: "Mechanisms",
  JumpOrb: "Mechanisms",
  DashOrb: "Mechanisms",
  PressureButton: "Mechanisms",
  MechanizedPlatform: "Mechanisms",
  EnergyGate: "Mechanisms",
  BreakableDashBlock: "Mechanisms",
  CoopBox: "Mechanisms",
  BalancedFloatPair: "Mechanisms",
  RestorePoint: "Checkpoints",
  DualExitGate: "Mechanisms",
  DecoProp: "Decorations",
  ControlSign: "Root",
};

function buildLevel() {
  const grid = Array.from({ length: ROWS }, () => Array(COLS).fill(" "));
  // floor + deep fill, except the 4-cell spike chasm (cols 57..60)
  for (let x = 0; x < COLS; x += 1) {
    if (x >= 57 && x <= 60) continue;
    grid[12][x] = "=";
    grid[13][x] = "#";
  }
  // floating stair blocks (1200-1296 / 1296-1392 / 1392-1488), then ledge2
  for (const [row, a, b] of [[11, 25, 26], [10, 27, 28], [9, 29, 30], [8, 31, 34]]) {
    for (let x = a; x <= b; x += 1) grid[row][x] = "=";
  }
  // upper ledges (row 8 -> surface y=384)
  for (const [a, b] of [[48, 56], [61, 79]]) {
    for (let x = a; x <= b; x += 1) grid[8][x] = "=";
  }

  const o = (uid, type, pos, props, container) => ({
    uid,
    type,
    container: container ?? TYPE_TO_CONTAINER[type],
    pos,
    props,
  });
  const objects = [
    o("sign_start", "ControlSign", [96, 494], { text: "TỰ TẠO • 2 NGƯỜI CHƠI", font_size: 22 }),
    o("cp0", "RestorePoint", [300, 540], { checkpoint_order: 0, require_both_players: false }),
    o("deco_pylon", "DecoProp", [430, 520], { prop_type: 0, flip_h: false }),
    o("sign_lift", "ControlSign", [360, 466], { text: "P1 MỞ CỔNG → P2 ĐI TRƯỚC", font_size: 15 }),
    o("btn_lift", "PressureButton", [600, 566], { mode: 1, activator: 1, pair_window: 0.5, paired_uid: "", rotation_deg: 0 }),
    o("gate_one", "EnergyGate", [816, 312], {
      gate_size: [2, 3], require_all: true, open_time: 0.18, linked_uids: ["btn_lift"],
    }),
    o("deco_foliage", "DecoProp", [744, 520], { prop_type: 2, flip_h: false }),
    o("btn_bridge", "PressureButton", [990, 566], { mode: 1, activator: 2, pair_window: 0.5, paired_uid: "", rotation_deg: 0 }),
    o("gate_two", "EnergyGate", [1120, 312], {
      gate_size: [2, 3], require_all: true, open_time: 0.18, linked_uids: ["btn_bridge"],
    }),
    o("cp1", "RestorePoint", [1520, 350], { checkpoint_order: 1, require_both_players: false }),
    o("portal_ship", "FormPortal", [1640, 330], { target_form: "SHIP", allowed_player: "BOTH", rotation_deg: 0 }),
    o("sign_fly", "ControlSign", [1712, 250], { text: "BAY QUA BÃI GAI", font_size: 16 }),
    o("laser_a", "LaserHazard", [1900, 440], { hazard_type: 0, period: 2.6, duty: 0.4, start_on: true, rotation_deg: 0 }),
    o("laser_b", "LaserHazard", [2130, 440], { hazard_type: 2, period: 2.1, duty: 0.45, start_on: false, rotation_deg: 0 }),
    o("deco_crystals", "DecoProp", [1616, 300], { prop_type: 1, flip_h: false }),
    o("deco_arrow", "DecoProp", [2250, 344], { prop_type: 5, flip_h: false }),
    o("portal_dash", "FormPortal", [2360, 330], { target_form: "DASH", allowed_player: "BOTH", rotation_deg: 0 }),
    o("sign_dash", "ControlSign", [2230, 246], { text: "DASH ĐỒNG THỜI!", font_size: 16 }),
    o("dash_wall", "BreakableDashBlock", [2470, 312], { block_size: [1, 3] }),
    o("deco_terminal", "DecoProp", [2630, 344], { prop_type: 4, flip_h: false }),
    o("deco_vine", "DecoProp", [2900, 344], { prop_type: 3, flip_h: true }),
    o("cp2", "RestorePoint", [3040, 350], { checkpoint_order: 2, require_both_players: false }),
    o("btn_c", "PressureButton", [3120, 374], { mode: 1, activator: 1, pair_window: 0.5, paired_uid: "", rotation_deg: 0 }),
    o("sign_gate", "ControlSign", [3076, 298], { text: "2 NÚT → CỔNG MỞ", font_size: 14 }),
    o("btn_d", "PressureButton", [3220, 374], { mode: 1, activator: 2, pair_window: 0.5, paired_uid: "", rotation_deg: 0 }),
    o("gate_exit", "EnergyGate", [3320, 312], {
      gate_size: [2, 3], require_all: true, open_time: 0.18, linked_uids: ["btn_c", "btn_d"],
    }),
    o("goal", "DualExitGate", [3460, 327], { hold_time: 0.45 }),
  ];
  // spikes across the flight pit (y=552, two 48px tiles each)
  for (let x = 1704; x <= 2280; x += 96) {
    objects.push(o(`spike_pit_${x}`, "SpikeHazard", [x, 552], { hazard_type: 0, tile_count: 2, orientation: 0 }));
  }
  // spikes at the bottom of the chasm (no floor there)
  for (const x of [2784, 2880]) {
    objects.push(o(`spike_gap_${x}`, "SpikeHazard", [x, 640], { hazard_type: 0, tile_count: 2, orientation: 0 }));
  }
  objects.sort((a, b) => a.pos[0] - b.pos[0] || a.pos[1] - b.pos[1]);

  return {
    format: "gdxv2-level",
    version: 1,
    id: "custom_gauntlet_v1",
    name: "TỰ TẠO — Gauntlet 4 tầng",
    author: "GDXV2",
    background: "FOREST",
    dim: 0.55,
    start_form_p1: "CUBE",
    start_form_p2: "CUBE",
    grid_cols: COLS,
    grid_rows: ROWS,
    ascii_map: grid.map((row) => row.join("")),
    spawn_p1: [120, 528],
    spawn_p2: [190, 528],
    objects,
  };
}

// ---------------------------------------------------------------------------
// Driver: only simulate_action (keyboard), inspect_node and wait_for.
// ---------------------------------------------------------------------------
class Run {
  constructor(server) {
    this.server = server;
    this.steps = [];
    this.held = new Set();
  }

  async call(name, args = {}, timeoutMs = 30000) {
    const out = await this.server.callTool(name, { ...args, session: SESSION }, timeoutMs);
    return out.data;
  }

  async callRaw(name, args = {}, timeoutMs = 120000) {
    const out = await this.server.callTool(name, args, timeoutMs);
    return out.data;
  }

  note(kind, data = {}) {
    this.steps.push({ t: new Date().toISOString(), kind, ...data });
    const bits = [];
    if (data.id) bits.push(`p${data.id}`);
    if (data.targetX !== undefined) bits.push(`→${data.targetX}`);
    if (data.reached) bits.push(`${data.reached.x.toFixed(0)},${data.reached.y.toFixed(0)}`);
    if (data.note) bits.push(data.note);
    console.log(`[custom] ${kind} ${bits.join(" ")}`);
  }

  async frames(n) {
    await this.call("wait_for", { condition: { frames: n } });
  }

  async press(action) {
    this.held.add(action);
    await this.call("simulate_action", { action, options: { mode: "press" } });
  }

  async release(action) {
    this.held.delete(action);
    await this.call("simulate_action", { action, options: { mode: "release" } });
  }

  async clearInputs() {
    for (const action of ["p1_left", "p1_right", "p1_jump", "p1_action", "p2_left", "p2_right", "p2_jump", "p2_action"]) {
      try {
        await this.release(action);
      } catch {
        // ignore actions a stripped build may not have
      }
    }
    await this.frames(6);
  }

  async tap(action) {
    await this.press(action);
    await this.frames(3);
    await this.release(action);
  }

  async player(id) {
    const out = await this.call("inspect_node", {
      node: `/root/LevelRoot/Players/PlayerP${id}`,
      properties: ["global_position", "form", "gravity_direction", "control_locked", "velocity", "last_facing_dir"],
    });
    const p = out?.properties ?? {};
    return {
      x: p.global_position?.x ?? 0,
      y: p.global_position?.y ?? 0,
      vx: p.velocity?.x ?? 0,
      vy: p.velocity?.y ?? 0,
      form: String(p.form ?? ""),
      gravity: p.gravity_direction ?? 1,
      locked: !!p.control_locked,
      face: p.last_facing_dir ?? 0,
    };
  }

  async inspect(path, properties) {
    const out = await this.call("inspect_node", { node: path, properties });
    return out?.properties ?? {};
  }

  async attempts() {
    const out = await this.inspect("/root/LevelRoot/RespawnCoordinator", ["attempt_count"]);
    return out?.attempt_count ?? 0;
  }

  async gateDone() {
    const out = await this.inspect("/root/LevelRoot/Mechanisms/goal", ["_done", "both_inside"]);
    return !!out?._done;
  }

  async errors() {
    const out = await this.call("get_errors", {});
    return out?.errors ?? [];
  }

  async shot(name) {
    await this.call("take_screenshot", {
      path: `.tmp/mcp/runs/${name}.png`,
      responseMode: "path_only",
      options: { overwrite: true },
    });
  }

  // Raw events dispatched inside the game with exact waits: no per-event MCP
  // round trip, so a held key covers the distance it was timed for.
  async timed(events) {
    await this.call("simulate_input", { events }, 120000);
  }

  timedHold(actions, ms) {
    return [
      ...actions.map((action) => ({ type: "action", action, pressed: true })),
      { type: "wait", ms },
      ...actions.map((action) => ({ type: "action", action, pressed: false })),
    ];
  }

  async walk(id, targetX, { tol = 14, timeoutFrames = 800, sampleEvery = 4, jumpAt = [], stallJump = true } = {}) {
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    const jump = `p${id}_jump`;
    const pending = [...jumpAt];
    const at0 = await this.attempts();
    await this.press(dir);
    let p = p0;
    let used = 0;
    let lastX = p0.x;
    let stall = 0;
    let jumps = 0;
    while (used < timeoutFrames) {
      await this.frames(sampleEvery);
      used += sampleEvery;
      p = await this.player(id);
      const crossed = dirRight ? p.x >= targetX - tol : p.x <= targetX + tol;
      if (crossed) break;
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      while (pending.length) {
        const trigger = pending[0];
        if (!(dirRight ? p.x >= trigger : p.x <= trigger)) break;
        pending.shift();
        await this.tap(jump);
        jumps += 1;
        await this.frames(6);
      }
      if (Math.abs(p.x - lastX) < 1.2) stall += sampleEvery;
      else stall = 0;
      lastX = p.x;
      if (stallJump && stall > 260) {
        await this.tap(jump);
        jumps += 1;
        stall = 0;
        await this.frames(8);
      }
    }
    await this.release(dir);
    await this.frames(5);
    p = await this.player(id);
    this.note("walk", {
      id,
      targetX,
      from: { x: +p0.x.toFixed(0), y: +p0.y.toFixed(0) },
      reached: { x: +p.x.toFixed(0), y: +p.y.toFixed(0), form: p.form },
      frames: used,
      jumps,
      died: (await this.attempts()) > at0,
    });
    return p;
  }

  async jumpTo(id, targetX, { timeoutFrames = 260, settleFrames = 50 } = {}) {
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    await this.tap(`p${id}_jump`);
    await this.press(dir);
    let p = p0;
    let used = 0;
    while (used < timeoutFrames) {
      p = await this.player(id);
      if (dirRight ? p.x >= targetX : p.x <= targetX) break;
      if (p.locked) break;
      await this.frames(2);
      used += 2;
    }
    await this.release(dir);
    await this.frames(settleFrames);
    p = await this.player(id);
    this.note("jump_to", {
      id,
      targetX,
      from: { x: +p0.x.toFixed(0), y: +p0.y.toFixed(0) },
      reached: { x: +p.x.toFixed(0), y: +p.y.toFixed(0), form: p.form },
    });
    return p;
  }

  // Both ships: hold right, two short thrust pulses into the safe lane, then
  // cruise (hover keeps altitude) and trim only if the body leaves the band.
  async flyBoth(targetX, { yTarget = 334 } = {}) {
    const at0 = await this.attempts();
    await this.press("p1_right");
    await this.press("p2_right");
    await this.frames(14);
    for (let i = 0; i < 2; i += 1) {
      await this.press("p1_jump");
      await this.press("p2_jump");
      await this.frames(7);
      await this.release("p1_jump");
      await this.release("p2_jump");
      await this.frames(12);
    }
    let p1 = await this.player(1);
    let p2 = await this.player(2);
    let guard = 0;
    while (guard < 70 && (p1.x < targetX || p2.x < targetX)) {
      await this.frames(12);
      guard += 1;
      p1 = await this.player(1);
      p2 = await this.player(2);
      for (const [id, p] of [[1, p1], [2, p2]]) {
        if (p.locked) continue;
        if (p.y > yTarget + 34) {
          await this.press(`p${id}_jump`);
          await this.frames(4);
          await this.release(`p${id}_jump`);
        } else if (p.y < yTarget - 34) {
          await this.press(`p${id}_action`);
          await this.frames(4);
          await this.release(`p${id}_action`);
        }
      }
    }
    await this.release("p1_right");
    await this.release("p2_right");
    await this.release("p1_jump");
    await this.release("p2_jump");
    await this.release("p1_action");
    await this.release("p2_action");
    this.note("fly_both", {
      targetX,
      p1: { x: +p1.x.toFixed(0), y: +p1.y.toFixed(0), form: p1.form },
      p2: { x: +p2.x.toFixed(0), y: +p2.y.toFixed(0), form: p2.form },
      died: (await this.attempts()) > at0,
    });
    return [p1, p2];
  }

  async dashBoth() {
    const at0 = await this.attempts();
    await this.press("p1_action");
    await this.press("p2_action");
    await this.frames(6);
    await this.release("p1_action");
    await this.release("p2_action");
    await this.frames(22);
    let p1 = await this.player(1);
    let p2 = await this.player(2);
    this.note("dash_both", {
      p1: { x: +p1.x.toFixed(0), y: +p1.y.toFixed(0), form: p1.form },
      p2: { x: +p2.x.toFixed(0), y: +p2.y.toFixed(0), form: p2.form },
      died: (await this.attempts()) > at0,
    });
    return [p1, p2];
  }

  // Sprint both right, jumping each one at its own edge trigger.
  async leapBoth(triggerX, targetX, { timeoutFrames = 220 } = {}) {
    const at0 = await this.attempts();
    await this.press("p1_right");
    await this.press("p2_right");
    const jumped = { 1: false, 2: false };
    let p1 = await this.player(1);
    let p2 = await this.player(2);
    let used = 0;
    while (used < timeoutFrames && (p1.x < targetX || p2.x < targetX)) {
      await this.frames(2);
      used += 2;
      p1 = await this.player(1);
      p2 = await this.player(2);
      for (const [id, p] of [[1, p1], [2, p2]]) {
        if (!jumped[id] && p.x >= triggerX) {
          await this.tap(`p${id}_jump`);
          jumped[id] = true;
        }
      }
      if (p1.locked && p2.locked) break;
    }
    await this.release("p1_right");
    await this.release("p2_right");
    await this.frames(40);
    p1 = await this.player(1);
    p2 = await this.player(2);
    this.note("leap_both", {
      triggerX,
      targetX,
      jumped,
      p1: { x: +p1.x.toFixed(0), y: +p1.y.toFixed(0), form: p1.form },
      p2: { x: +p2.x.toFixed(0), y: +p2.y.toFixed(0), form: p2.form },
      died: (await this.attempts()) > at0,
    });
    return [p1, p2];
  }

  async walkBoth(targetX, { timeoutFrames = 400 } = {}) {
    await this.press("p1_right");
    await this.press("p2_right");
    let p1 = await this.player(1);
    let p2 = await this.player(2);
    let used = 0;
    while (used < timeoutFrames && p1.x < targetX) {
      await this.frames(4);
      used += 4;
      p1 = await this.player(1);
      p2 = await this.player(2);
    }
    await this.release("p1_right");
    await this.release("p2_right");
    await this.frames(20);
    this.note("walk_both", {
      targetX,
      p1: { x: +p1.x.toFixed(0), y: +p1.y.toFixed(0) },
      p2: { x: +p2.x.toFixed(0), y: +p2.y.toFixed(0) },
    });
    return [p1, p2];
  }
}

async function playRoute(r) {
  // ---- Act 1: two player-filtered TOGGLE gates, then a 4-step climb -----
  await r.walk(1, 600, { timeoutFrames: 500 });
  await r.frames(25); // P1's button opens gate one
  await r.walk(1, 900, { timeoutFrames: 400 }); // step into the gate corridor, clear P2's path
  await r.walk(2, 990, { timeoutFrames: 500 });
  await r.frames(35); // P2's button opens gate two
  r.note("gates", {
    one: await r.inspect("/root/LevelRoot/Mechanisms/gate_one", ["is_open"]),
    two: await r.inspect("/root/LevelRoot/Mechanisms/gate_two", ["is_open"]),
    p1: await r.player(1),
    p2: await r.player(2),
  });
  await r.walk(1, 1150, { timeoutFrames: 600, stallJump: false });
  await r.walk(2, 1150, { timeoutFrames: 500, stallJump: false });
  // Deterministic stair climb: two real jumps (floor -> step2 -> ledge2),
  // extra taps only catch the landing frame; no jump survives past the portal.
  await r.timed([
    { type: "action", action: "p1_right", pressed: true },
    { type: "action", action: "p2_right", pressed: true },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 40 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 470 },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 40 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 70 },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 40 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 70 },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 40 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 580 },
    { type: "action", action: "p1_right", pressed: false },
    { type: "action", action: "p2_right", pressed: false },
  ]);
  await r.frames(30);
  r.note("climbed", { p1: await r.player(1), p2: await r.player(2) });
  await r.walk(1, 1650, { timeoutFrames: 200 });
  await r.walk(2, 1650, { timeoutFrames: 200 });
  r.note("ship_ready", { p1: await r.player(1), p2: await r.player(2) });

  // ---- Act 2: both ships over the spike pit -----------------------------
  // 1705 -> ~2360 at 420px/s, two 70ms thrust pulses to hold y≈330, then the
  // DASH portal converts both and they drop onto the landing ledge.
  await r.timed([
    { type: "action", action: "p1_right", pressed: true },
    { type: "action", action: "p2_right", pressed: true },
    { type: "wait", ms: 20 },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 70 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 140 },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 70 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 1360 },
    { type: "action", action: "p1_right", pressed: false },
    { type: "action", action: "p2_right", pressed: false },
  ]);
  await r.frames(80);
  r.note("portal_dash", { p1: await r.player(1), p2: await r.player(2) });

  // ---- Act 3: simultaneous dash through the cracked wall -----------------
  await r.timed(r.timedHold(["p1_right", "p2_right"], 350));
  await r.frames(15);
  r.note("at_wall", {
    p1: await r.player(1),
    p2: await r.player(2),
    wall: await r.inspect("/root/LevelRoot/Mechanisms/dash_wall", ["visible"]),
  });
  await r.timed([
    { type: "action", action: "p1_action", pressed: true },
    { type: "action", action: "p2_action", pressed: true },
    { type: "wait", ms: 40 },
    { type: "action", action: "p1_action", pressed: false },
    { type: "action", action: "p2_action", pressed: false },
  ]);
  await r.frames(35);
  r.note("wall_after", {
    wall: await r.inspect("/root/LevelRoot/Mechanisms/dash_wall", ["visible"]),
    p1: await r.player(1),
    p2: await r.player(2),
  });

  // ---- Act 3b: both leap the spike chasm ---------------------------------
  await r.timed([
    { type: "action", action: "p1_right", pressed: true },
    { type: "action", action: "p2_right", pressed: true },
    { type: "wait", ms: 80 },
    { type: "action", action: "p1_jump", pressed: true },
    { type: "action", action: "p2_jump", pressed: true },
    { type: "wait", ms: 40 },
    { type: "action", action: "p1_jump", pressed: false },
    { type: "action", action: "p2_jump", pressed: false },
    { type: "wait", ms: 560 },
    { type: "action", action: "p1_right", pressed: false },
    { type: "action", action: "p2_right", pressed: false },
  ]);
  await r.frames(35);
  r.note("after_chasm", { p1: await r.player(1), p2: await r.player(2) });

  // ---- Act 4: two filtered TOGGLE buttons open the gate ------------------
  await r.timed(r.timedHold(["p1_right"], 310));
  await r.timed(r.timedHold(["p2_right"], 510));
  await r.frames(40);
  r.note("buttons", {
    c: await r.inspect("/root/LevelRoot/Mechanisms/btn_c", ["is_on"]),
    d: await r.inspect("/root/LevelRoot/Mechanisms/btn_d", ["is_on"]),
    gate: await r.inspect("/root/LevelRoot/Mechanisms/gate_exit", ["is_open"]),
    p1: await r.player(1),
    p2: await r.player(2),
  });

  // ---- Finish: both stand in the dual exit gate --------------------------
  await r.walk(1, 3480, { timeoutFrames: 300, stallJump: false });
  await r.walk(2, 3480, { timeoutFrames: 300, stallJump: false });
  await r.frames(30);
  await r.shot("custom_at_goal");
  r.note("at_goal", { p1: await r.player(1), p2: await r.player(2), attempts: await r.attempts() });
  await r.frames(90);
  const finish = {
    gate: await r.inspect("/root/LevelRoot/Mechanisms/goal", ["_done"]),
    p1: await r.player(1),
    p2: await r.player(2),
    attempts: await r.attempts(),
  };
  r.note("finish", finish);
  r.goalDone = !!finish.gate?._done;
}

// ---------------------------------------------------------------------------
async function main() {
  mkdirSync(RUNS_DIR, { recursive: true });
  if (REC_DIR) mkdirSync(REC_DIR, { recursive: true });
  const level = buildLevel();
  writeFileSync(LEVEL_PATH, JSON.stringify(level, null, "\t") + "\n", "utf8");
  console.log(`[custom] level written: ${LEVEL_PATH} (${level.objects.length} objects)`);

  const server = startServer({ quietStderr: true });
  const r = new Run(server);
  const run = {
    scene: "res://ui/level_editor.tscn",
    level: "levels/custom/gdxv2_gauntlet.gdx.json",
    objects: level.objects.length,
    resolution: RESOLUTION,
    record: REC_DIR,
    steps: r.steps,
    gateDone: false,
    attempts: 0,
    errors: [],
    error: null,
    seconds: 0,
    build: null,
  };
  const started = Date.now();
  let finalClip = null;

  try {
    await server.initialize();
    const launched = await r.callRaw(
      "run_project",
      {
        projectPath: REPO,
        scene: "res://ui/level_editor.tscn",
        engineArgs: ["--resolution", RESOLUTION],
        options: { quiet: false, session: SESSION },
      },
      180000
    );
    console.log("[custom] launched editor:", JSON.stringify(launched?.text ?? launched).slice(0, 200));
    let ready = false;
    for (let i = 0; i < 40 && !ready; i += 1) {
      const ed = await r.inspect("/root/LevelEditor", ["name"]);
      ready = ed?.name === "LevelEditor";
      if (!ready) await r.frames(10);
    }
    if (!ready) throw new Error("LevelEditor never became ready");

    if (REC_DIR) {
      // Fresh file per run: a previous recorder can still hold the old handle.
      const stamp = new Date().toISOString().replace(/[:.]/g, "-");
      const clip = join(REC_DIR, `custom_gauntlet_${stamp}.mp4`);
      finalClip = clip;
      const mark = await r.callRaw(
        "record_mark",
        { mark: "start", options: { fps: 30, maxSeconds: 600, path: clip, overwrite: true } },
        60000
      );
      r.note("record_start", { clip, result: JSON.stringify(mark).slice(0, 400) });
      await r.frames(10);
      if (!existsSync(clip)) console.log("[custom] WARNING recorder file not created yet:", clip);
    }

    const built = await r.callRaw("run_script", { script: BUILD_SCRIPT, timeoutMs: 90000 }, 120000);
    run.build = built?.value ?? built;
    console.log("[custom] editor build:", JSON.stringify(run.build));
    if (!run.build?.ok) throw new Error(`editor build failed: ${JSON.stringify(run.build)}`);
    await r.frames(30);

    await r.call("key", { key: "F5" });
    console.log("[custom] F5 playtest sent");
    let live = false;
    for (let i = 0; i < 60 && !live; i += 1) {
      const p = await r.player(1);
      live = p.x !== 0 || p.y !== 0;
      if (!live) await r.frames(10);
    }
    if (!live) throw new Error("playtest never became live");
    r.note("playtest_spawn", { p1: await r.player(1), p2: await r.player(2) });
    await playRoute(r);

    run.gateDone = r.goalDone ?? (await r.gateDone());
    run.attempts = await r.attempts();
    run.errors = await r.errors();
    run.p1 = await r.player(1);
    run.p2 = await r.player(2);
    if (!run.gateDone) throw new Error("custom level not completed");
  } catch (err) {
    run.error = String(err.message ?? err);
    console.error("[custom] ERROR", run.error);
    try {
      run.errors = await r.errors();
    } catch {
      // server may already be gone
    }
  } finally {
    if (REC_DIR) {
      try {
        const stopped = await r.callRaw("record_mark", { mark: "stop" }, 180000);
        console.log(`[custom] record: ${String(stopped?.text ?? "").slice(0, 400)}`);
        run.clip = finalClip;
      } catch (err) {
        console.error("[custom] record stop failed:", err.message);
      }
    }
    try {
      await r.call("stop_project", {}, 60000);
    } catch {
      // already closed
    }
    run.seconds = +((Date.now() - started) / 1000).toFixed(1);
    writeFileSync(join(RUNS_DIR, "custom_gauntlet.json"), JSON.stringify(run, null, 2), "utf8");
    server.stop();
    setTimeout(() => process.exit(run.error ? 1 : 0), 800);
  }
}

main();
