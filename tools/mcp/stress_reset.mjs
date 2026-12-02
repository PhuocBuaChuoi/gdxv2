// Respawn edge-state probe for level 1 (real input only: simulate_action +
// inspect_node + take_screenshot; no teleport, no set_property on players).
//
// Checks the states that are easy to corrupt around a checkpoint reset:
//   - a TOGGLE button latched on, then R: must unlatch and its platforms go home
//   - the same button re-pressed afterwards: the level must still be playable
//   - both players stacked/overlapping, then R: must respawn apart and unlocked
//
// Usage: node tools/mcp/stress_reset.mjs
// Evidence: tools/mcp/runs/stress_reset_level01.json, .tmp/mcp/runs/stress_*.png

import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { startServer, REPO } from "./godot_mcp_client.mjs";

const SESSION = "gdx-stress";
const RUNS_DIR = join(REPO, "tools", "mcp", "runs");
const BUTTON_A = "/root/LevelRoot/Mechanisms/ButtonA";
const WALKWAY = "/root/LevelRoot/Mechanisms/WalkwayCyan1";

const server = startServer({ quietStderr: true });
const log = [];
let failed = null;

const call = async (name, args = {}, timeoutMs = 30000) => (await server.callTool(name, { ...args, session: SESSION }, timeoutMs)).data;
const callRaw = async (name, args = {}, timeoutMs = 180000) => (await server.callTool(name, args, timeoutMs)).data;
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
  console.log(`[stress] ${kind} ${JSON.stringify(data)}`);
};

async function player(id) {
  const out = await call("inspect_node", {
    node: `/root/LevelRoot/Players/PlayerP${id}`,
    properties: ["global_position", "form", "control_locked", "velocity"],
  });
  const p = out?.properties ?? {};
  return { x: +(p.global_position?.x ?? 0).toFixed(2), y: +(p.global_position?.y ?? 0).toFixed(2), form: String(p.form ?? ""), locked: !!p.control_locked };
}

const insp = async (path, props) => (await call("inspect_node", { node: path, properties: props }))?.properties ?? {};
const attempts = async () => (await insp("/root/LevelRoot/RespawnCoordinator", ["attempt_count"])).attempt_count ?? 0;
const buttonOn = async () => !!((await insp(BUTTON_A, ["is_on"]))?.is_on);
const walkwayY = async () => +((await insp(WALKWAY, ["global_position"]))?.global_position?.y ?? 0).toFixed(1);

async function shot(name) {
  try {
    await call("take_screenshot", { path: `.tmp/mcp/runs/${name}.png`, responseMode: "path_only", options: { overwrite: true } });
    note("screenshot", { file: `.tmp/mcp/runs/${name}.png` });
  } catch (err) {
    note("shot_failed", { name, error: String(err.message) });
  }
}

// Walk with the stall-jump play_runner uses: the level-1 trench stops a plain
// walk dead against its wall (measured x=745.9, y=457.9), and only a hop gets
// the player out, so a probe without it tests the probe, not the game.
async function walk(id, targetX, { tol = 12, timeoutFrames = 900, sampleEvery = 4 } = {}) {
  const p0 = await player(id);
  const dir = targetX >= p0.x ? `p${id}_right` : `p${id}_left`;
  await press(dir);
  let p = p0;
  let used = 0;
  let lastX = p0.x;
  let stall = 0;
  while (used < timeoutFrames) {
    await frames(sampleEvery);
    used += sampleEvery;
    p = await player(id);
    if (targetX >= p0.x ? p.x >= targetX - tol : p.x <= targetX + tol) break;
    if (p.locked) break;
    if (Math.abs(p.x - lastX) < 1.0) stall += 1;
    else {
      stall = 0;
      lastX = p.x;
    }
    if (stall >= 3) {
      await tap(`p${id}_jump`);
      stall = 0;
    }
  }
  await release(dir);
  return p;
}

const snap = async (tag) => {
  const s = {
    tag,
    p1: await player(1),
    p2: await player(2),
    button_a: await buttonOn(),
    walkway_y: await walkwayY(),
    attempts: await attempts(),
  };
  note("state", s);
  return s;
};

try {
  await server.initialize();
  const launched = await callRaw("run_project", {
    projectPath: REPO,
    scene: "res://levels/level_01.tscn",
    engineArgs: ["--resolution", "960x540"],
    options: { quiet: true, session: SESSION },
  });
  note("launched", { pid: launched?.processId ?? null });
  let ready = false;
  for (let i = 0; i < 40 && !ready; i += 1) {
    await frames(10);
    const p = await player(1);
    ready = p.x !== 0 || p.y !== 0;
  }
  if (!ready) throw new Error("game never became readable");
  const spawn = await snap("spawn");

  // 1) Latch TOGGLE ButtonA and let the cyan walkway travel its 120px.
  await walk(1, 1012, { timeoutFrames: 900 });
  await frames(150);
  const latched = await snap("button_a_latched");

  // 2) R = game_restart_checkpoint while the button is latched: the button must
  //    unlatch, the walkway must return home and the player must be unlocked.
  await tap("game_restart_checkpoint");
  await frames(90);
  const afterReset = await snap("after_r_reset");
  await shot("stress_after_reset");

  // 3) Recovery: the same button must work again after the reset.
  await walk(1, 1012, { timeoutFrames: 900 });
  await frames(120);
  const reLatched = await snap("button_a_relatched");

  // 4) Both players on the same spot (P2 climbs onto P1), then R: they must
  //    respawn apart, unlocked, with the button/platforms reset again.
  await walk(2, 1012, { timeoutFrames: 900 });
  await tap("p2_jump");
  await frames(60);
  const stacked = await snap("players_overlapped");
  await tap("game_restart_checkpoint");
  await frames(90);
  const afterStackReset = await snap("after_r_overlap");
  await shot("stress_after_overlap_reset");

  // Verdicts (state only, no thresholds on timing).
  const checks = [
    ["spawn: button off, walkway home", spawn.button_a === false && Math.abs(spawn.walkway_y - 240) < 1],
    ["latched: button on", latched.button_a === true],
    ["latched: walkway moved 120px", Math.abs(latched.walkway_y - (spawn.walkway_y + 120)) < 6],
    ["reset: button unlatched", afterReset.button_a === false],
    ["reset: walkway back home", Math.abs(afterReset.walkway_y - spawn.walkway_y) < 6],
    ["reset: player unlocked", afterReset.p1.locked === false && afterReset.p2.locked === false],
    ["recovery: button usable again", reLatched.button_a === true],
    ["overlap reset: players apart", Math.abs(afterStackReset.p1.x - afterStackReset.p2.x) > 30],
    ["overlap reset: unlocked", afterStackReset.p1.locked === false && afterStackReset.p2.locked === false],
  ];
  for (const [name, ok] of checks) note(ok ? "PASS" : "FAIL", { check: name });
  const bad = checks.filter(([, ok]) => !ok).map(([name]) => name);
  if (bad.length) throw new Error(`state checks failed: ${bad.join("; ")}`);
} catch (err) {
  failed = String(err.message);
  console.log("[stress] ERROR", failed);
} finally {
  try {
    await call("stop_project", {}, 60000);
  } catch {}
  writeFileSync(join(RUNS_DIR, "stress_reset_level01.json"), JSON.stringify({ level: 1, scene: "res://levels/level_01.tscn", error: failed, log }, null, 2));
  server.stop();
  setTimeout(() => process.exit(failed ? 1 : 0), 800);
}
