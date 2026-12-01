// Soft-lock hunt: real-input run of level 2 that shoves the CoopBox all the way
// left into the spike pit, then probes whether the level is still winnable
// (button / gate / checkpoint reset). No teleports, no set_property on bodies:
// only simulate_action (keyboard) + inspect_node (read) + take_screenshot.
//
// Usage: node tools/mcp/hunt_box_pit.mjs
// Evidence: tools/mcp/runs/hunt_box_pit.json, .tmp/mcp/runs/box_pit_*.png

import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { startServer, REPO } from "./godot_mcp_client.mjs";

const SESSION = "gdx-boxpit";
const BOX = "/root/LevelRoot/Mechanisms/CoopBox";
const BUTTON = "/root/LevelRoot/Mechanisms/PressureButton";
const DOOR = "/root/LevelRoot/Mechanisms/DoorPlatform";
const GATE = "/root/LevelRoot/Mechanisms/DualExitGate";
const RUNS_DIR = join(REPO, "tools", "mcp", "runs");

const server = startServer({ quietStderr: true });
const log = [];
let failed = null;

const call = async (name, args = {}, timeoutMs = 30000) => (await server.callTool(name, { ...args, session: SESSION }, timeoutMs)).data;
// run_project takes no `session` argument (it creates one); passing one is a
// schema error, so launch without it.
const callRaw = async (name, args = {}, timeoutMs = 120000) => (await server.callTool(name, args, timeoutMs)).data;
const frames = (n) => call("wait_for", { condition: { frames: n } });
const press = (action) => call("simulate_action", { action, options: { mode: "press" } });
const release = (action) => call("simulate_action", { action, options: { mode: "release" } });
const tap = async (action) => {
  await press(action);
  await frames(3);
  await release(action);
};
const note = (kind, data = {}) => {
  log.push({ kind, ...data });
  console.log(`[hunt] ${kind} ${JSON.stringify(data)}`);
};

async function player(id) {
  const out = await call("inspect_node", {
    node: `/root/LevelRoot/Players/PlayerP${id}`,
    properties: ["global_position", "form", "control_locked", "velocity"],
  });
  const p = out?.properties ?? {};
  return { x: p.global_position?.x ?? 0, y: p.global_position?.y ?? 0, vx: p.velocity?.x ?? 0, vy: p.velocity?.y ?? 0, form: String(p.form ?? ""), locked: !!p.control_locked };
}

async function boxState() {
  const out = await call("inspect_node", { node: BOX, properties: ["global_position", "linear_velocity", "sleeping"] });
  const p = out?.properties ?? {};
  return { x: +(p.global_position?.x ?? 0).toFixed(2), y: +(p.global_position?.y ?? 0).toFixed(2), vx: +(p.linear_velocity?.x ?? 0).toFixed(2), sleeping: !!p.sleeping };
}

const buttonOn = async () => !!(await call("inspect_node", { node: BUTTON, properties: ["is_on"] }))?.properties?.is_on;
const doorOpen = async () => !!(await call("inspect_node", { node: DOOR, properties: ["is_open"] }))?.properties?.is_open;
const gateDone = async () => !!(await call("inspect_node", { node: GATE, properties: ["_done"] }))?.properties?._done;
const attempts = async () => (await call("inspect_node", { node: "/root/LevelRoot/RespawnCoordinator", properties: ["attempt_count"] }))?.properties?.attempt_count ?? 0;

async function shot(name) {
  try {
    await call("take_screenshot", { path: `.tmp/mcp/runs/${name}.png`, responseMode: "path_only", options: { overwrite: true } });
    note("screenshot", { file: `.tmp/mcp/runs/${name}.png` });
  } catch (err) {
    note("shot_failed", { name, error: String(err.message) });
  }
}

// Walk by holding a direction until the target x is crossed (same approach as
// play_runner, kept local so this probe stays a single self-contained run).
async function walk(id, targetX, { tol = 12, timeoutFrames = 700, sampleEvery = 4 } = {}) {
  const p0 = await player(id);
  const dir = targetX >= p0.x ? `p${id}_right` : `p${id}_left`;
  await press(dir);
  let p = p0;
  let used = 0;
  while (used < timeoutFrames) {
    await frames(sampleEvery);
    used += sampleEvery;
    p = await player(id);
    if (targetX >= p0.x ? p.x >= targetX - tol : p.x <= targetX + tol) break;
    if (p.locked) break;
  }
  await release(dir);
  return p;
}

// SHIP flight with closed-loop altitude (thrust/dive) copied from play_runner's
// fly(): it is the only way over the 336px spike pit without a teleport.
async function fly(id, targetX, { yTarget = 385, yMin = 352, yMax = 418, timeoutFrames = 900, sampleEvery = 3 } = {}) {
  const p0 = await player(id);
  const dirRight = targetX >= p0.x;
  const dir = dirRight ? `p${id}_right` : `p${id}_left`;
  const jump = `p${id}_jump`;
  const action = `p${id}_action`;
  await press(dir);
  let p = p0;
  let used = 0;
  let jumping = false;
  let diving = false;
  while (used < timeoutFrames) {
    p = await player(id);
    if (dirRight ? p.x >= targetX : p.x <= targetX) break;
    if (p.locked) break;
    const wantThrust = (p.y > yTarget + 6 && p.vy > -110) || (p.y >= yMin && p.y <= yTarget + 6 && p.vy > 60);
    const wantDive = !wantThrust && ((p.y < yTarget - 6 && p.vy < 110) || (p.y <= yMax && p.y >= yTarget - 6 && p.vy < -60));
    if (wantThrust && !jumping) {
      if (diving) {
        await release(action);
        diving = false;
      }
      await press(jump);
      jumping = true;
    } else if ((!wantThrust || p.y < yMin) && jumping) {
      await release(jump);
      jumping = false;
    }
    if (wantDive && !diving && !jumping) {
      await press(action);
      diving = true;
    } else if ((!wantDive || p.y > yMax) && diving) {
      await release(action);
      diving = false;
    }
    await frames(sampleEvery);
    used += sampleEvery;
  }
  if (jumping) await release(jump);
  if (diving) await release(action);
  await release(dir);
  note("fly", { targetX, reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form }, frames: used });
  return p;
}

async function waitGrounded(id, { timeoutFrames = 240, sampleEvery = 4 } = {}) {
  let prev = await player(id);
  let stable = 0;
  let used = 0;
  while (used < timeoutFrames) {
    await frames(sampleEvery);
    used += sampleEvery;
    const p = await player(id);
    if (Math.abs(p.y - prev.y) < 0.6) stable += sampleEvery;
    else stable = 0;
    prev = p;
    if (stable >= 12) return p;
  }
  return prev;
}

try {
  await server.initialize();
  const launched = await callRaw("run_project", { projectPath: REPO, scene: "res://levels/level_02.tscn", engineArgs: ["--resolution", "960x540"], options: { quiet: true, session: SESSION } }, 180000);
  note("launched", launched);
  // The bridge answers empty properties until the game is actually live; a run
  // that reads zeros would "prove" nothing.
  let ready = false;
  for (let i = 0; i < 40 && !ready; i += 1) {
    await frames(10);
    const p = await player(1);
    ready = p.x !== 0 || p.y !== 0;
  }
  if (!ready) throw new Error("game never became readable (player stayed at 0,0)");
  note("spawn", { p1: await player(1), p2: await player(2), box: await boxState(), button: await buttonOn(), door: await doorOpen() });

  // 1) Ride the ship across the pit exactly like the scripted playthrough does.
  await walk(1, 340, { timeoutFrames: 500 });
  await frames(20);
  await walk(2, 340, { timeoutFrames: 500 });
  await tap("p2_jump");
  note("p2_on_ship", await waitGrounded(2));
  await fly(1, 900, { yTarget: 385, yMin: 356, yMax: 420, timeoutFrames: 600 });
  await frames(60);
  note("after_flight", { p1: await player(1), p2: await player(2), box: await boxState() });
  await fly(1, 1180, { yTarget: 348, yMin: 330, yMax: 386, timeoutFrames: 600 });
  await frames(70);
  note("after_hop", { p1: await player(1), p2: await player(2), box: await boxState() });

  // 2) P2 rides the ship's back platform after the hop. Walk it off the
  //    platform's LEFT edge so it lands on the ground at ~x=1200, i.e. to the
  //    right of the crate (right face 1140) - the side you push from.
  //    Walk off the platform's left edge, release the key at ~x=1190 so the
  //    fall stays vertical, and land on the ground right of the crate (x>1140)
  //    instead of overshooting onto/in front of it.
  await press("p2_left");
  let p2ground = await player(2);
  let dropUsed = 0;
  while (dropUsed < 200 && p2ground.x > 1205) {
    await frames(2);
    dropUsed += 2;
    p2ground = await player(2);
  }
  await release("p2_left");
  while (dropUsed < 400 && p2ground.y < 395) {
    await frames(4);
    dropUsed += 4;
    p2ground = await player(2);
  }
  // Landing on the crate's top would let the walk-off glide over it; step off
  // to the right until the feet are on the ground again.
  if (p2ground.y < 400) {
    await walk(2, 1230, { tol: 6, timeoutFrames: 200 });
    let landUsed = 0;
    while (landUsed < 200 && p2ground.y < 400) {
      await frames(4);
      landUsed += 4;
      p2ground = await player(2);
    }
  }
  await frames(20);
  p2ground = await player(2);
  note("p2_grounded", { p2: { ...p2ground, x: +p2ground.x.toFixed(1), y: +p2ground.y.toFixed(1) }, dropFrames: dropUsed, box: await boxState() });
  // 3) P2 keeps walking LEFT well past the HOLD button at x=1000. Nothing
  //    stops the crate at the ledge, so it drops into the spike pit.
  const trail = [];
  await press("p2_left");
  let p2 = await player(2);
  let used = 0;
  let box = await boxState();
  const att0 = await attempts();
  while (used < 1400) {
    await frames(4);
    used += 4;
    p2 = await player(2);
    box = await boxState();
    if (trail.length < 120) trail.push({ f: used, p2: +p2.x.toFixed(0), p2y: +p2.y.toFixed(0), box: box.x, boxY: box.y, on: await buttonOn() });
    // Stop as soon as the crate tips over the ledge: that leaves P2 alive on the
    // edge, i.e. exactly the "crate lost, players fine" state under test.
    if (box.y > 420 || box.x < 770 || p2.locked || (await attempts()) > att0) break;
  }
  await release("p2_left");
  await frames(30);
  p2 = await player(2);
  await frames(150);
  box = await boxState();
  note("crate_pushed", { frames: used, p2: { ...p2, x: +p2.x.toFixed(1), y: +p2.y.toFixed(1) }, box, attempts: await attempts(), trail });
  await shot("box_pit");

  // 3) Is the level still winnable? Crate in the pit + HOLD button + dual exit.
  const before = { box: await boxState(), button: await buttonOn(), door: await doorOpen(), gate: await gateDone() };
  note("stuck_state", before);

  // 3a) In-level reset the game offers to players: R (game_restart_checkpoint).
  await tap("game_restart_checkpoint");
  await frames(90);
  note("after_r_respawn", { p1: await player(1), p2: await player(2), box: await boxState(), button: await buttonOn(), door: await doorOpen(), attempts: await attempts() });
  await shot("box_pit_after_respawn");

  // 3b) A player can hold the button, but the exit gate needs BOTH players.
  const p2now = await player(2);
  await walk(2, 1000, { timeoutFrames: 900 });
  await frames(50);
  note("p2_on_button", { p2: await player(2), button: await buttonOn(), door: await doorOpen(), p2_was: { x: +p2now.x.toFixed(0), y: +p2now.y.toFixed(0) } });
  await walk(2, 1120, { timeoutFrames: 900 });
  await frames(60);
  note("p2_left_button", { button: await buttonOn(), door: await doorOpen(), gate: await gateDone() });
} catch (err) {
  failed = String(err.message);
  console.log("[hunt] ERROR", failed);
} finally {
  try {
    await call("stop_project", {}, 60000);
  } catch {}
  writeFileSync(join(RUNS_DIR, "hunt_box_pit.json"), JSON.stringify({ level: 2, scene: "res://levels/level_02.tscn", error: failed, log }, null, 2));
  server.stop();
  setTimeout(() => process.exit(failed ? 1 : 0), 800);
}
