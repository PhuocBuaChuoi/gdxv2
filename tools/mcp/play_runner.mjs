// Live playthrough driver: REAL injected input via leftos/godot-mcp.
// No teleports, no set_property on players: only simulate_action (keyboard),
// inspect_node (read state) and wait_for (frame clock).
//
// Usage:
//   node tools/mcp/play_runner.mjs --level 1
//   node tools/mcp/play_runner.mjs --all
//   node tools/mcp/play_runner.mjs --level 2 --shots 75   # live frames while it plays
//
// Evidence: tools/mcp/runs/level_0N.json (positions over time, attempts,
// exit-gate is_done, runtime errors, screenshots).

import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { startServer, REPO } from "./godot_mcp_client.mjs";

const RUNS_DIR = join(REPO, "tools", "mcp", "runs");
const SHOTS_DIR = join(REPO, ".tmp", "mcp", "runs");
// --record <dir> turns on the MCP recorder (record_mark, real-time capture):
// each level's run is written straight to <dir>/level_0N.mp4, with the game's
// own audio. No screenshots, no ffmpeg, no external screen grabber.
const REC_DIR = arg("--record", null);
const RESOLUTION = arg("--resolution", "960x540");

// record_mark (real-time) pipes the frames to ffmpeg, so it needs FFMPEG_PATH.
// Fall back to the binary imageio-ffmpeg ships (full build with libx264/aac).
if (REC_DIR && !process.env.FFMPEG_PATH) {
  try {
    const ff = execFileSync(
      "python",
      ["-c", "import imageio_ffmpeg;print(imageio_ffmpeg.get_ffmpeg_exe())"],
      { encoding: "utf8" }
    ).trim();
    if (ff) process.env.FFMPEG_PATH = ff;
  } catch {
    // no ffmpeg on this machine: record_mark will say so
  }
}

function arg(flag, dflt) {
  const i = process.argv.indexOf(flag);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : dflt;
}

const LEVELS = {
  1: { scene: "res://levels/level_01.tscn", play: playLevel1 },
  2: { scene: "res://levels/level_02.tscn", play: playLevel2 },
  3: { scene: "res://levels/level_03.tscn", play: playLevel3 },
  4: { scene: "res://levels/level_04.tscn", play: playLevel4 },
  5: { scene: "res://levels/level_05.tscn", play: playLevel5 },
  6: { scene: "res://levels/level_06.tscn", play: playLevel6 },
};

class Run {
  constructor(server, level, session) {
    this.server = server;
    this.level = level;
    this.session = session;
    this.steps = [];
    this.marks = [];
    // --shots N: grab a frame every N game frames so a human can watch the
    // scripted run while it plays (files land in .tmp/mcp/runs/live_<lvl>_NN.png).
    // Shots are only taken while no key is held: a capture costs ~0.4s of wall
    // time in which the game keeps simulating, so shooting mid-press lengthens
    // that press and pushes physics-sensitive steps (L2 crate) straight past
    // their target (measured: box ended at x=780.6 instead of 1050.8).
    this.shotEvery = 0;
    this.shotClock = 0;
    this.shotIndex = 0;
    this.held = new Set();
  }

  async call(name, args = {}, timeoutMs = 25000) {
    const out = await this.server.callTool(name, { ...args, session: this.session }, timeoutMs);
    return out.data;
  }

  async callRaw(name, args = {}, timeoutMs = 60000) {
    const out = await this.server.callTool(name, args, timeoutMs);
    return out.data;
  }

  note(kind, data = {}) {
    this.steps.push({ t: new Date().toISOString(), kind, ...data });
    console.log(`[L${this.level}] ${kind} ${data.id ? "p" + data.id + " " : ""}${data.targetX ?? ""} ${data.reached ? data.reached.x.toFixed(0) + "," + data.reached.y.toFixed(0) : ""} ${data.reached ? "" : JSON.stringify(data).slice(0, 160)}`);
  }

  async frames(n) {
    await this.call("wait_for", { condition: { frames: n } });
    if (this.shotEvery > 0) {
      this.shotClock += n;
      await this.maybeShot();
    }
  }

  // Defer a due capture until the keyboard is idle, then take it.
  async maybeShot() {
    if (this.shotEvery <= 0 || this.held.size > 0 || this.shotClock < this.shotEvery) return;
    this.shotClock = 0;
    await this.shot(`live_${this.level}_${String(this.shotIndex).padStart(2, "0")}`);
    this.shotIndex += 1;
  }

  async press(action) {
    this.held.add(action);
    await this.call("simulate_action", { action, options: { mode: "press" } });
  }

  async release(action) {
    this.held.delete(action);
    await this.call("simulate_action", { action, options: { mode: "release" } });
    await this.maybeShot();
  }

  // A "tap" must last at least one physics tick, otherwise Input polling can
  // miss it entirely (Cube jump reads is_jump_pressed in _physics_process).
  // Drop every movement key; a stale held key makes axis=0 (vx=0) and silently
  // breaks pushing/walking later in the run.
  async clearInputs() {
    for (const action of ["p1_left", "p1_right", "p1_jump", "p1_action", "p2_left", "p2_right", "p2_jump", "p2_action"]) {
      try {
        await this.release(action);
      } catch {
        // action may not exist in a stripped build; ignore
      }
    }
    await this.frames(6);
  }

  // UFO only hops on a fresh press: repeated presses make it descend steadily
  // (used to duck under ceiling spikes without touching them).
  async hopBurst(id, count = 3) {
    for (let i = 0; i < count; i += 1) {
      await this.tap(`p${id}_jump`);
      await this.frames(2);
    }
    this.note("hop_burst", { id, count, at: await this.player(id) });
  }

  async tap(action) {
    await this.press(action);
    await this.frames(3);
    await this.release(action);
  }

  // The engine returns an empty property map when the game is not running;
  // walking a phantom player for minutes hides the real failure.
  async waitReady(id = 1, tries = 24) {
    for (let i = 0; i < tries; i += 1) {
      const p = await this.player(id);
      if (p.x !== 0 || p.y !== 0) return p;
      await this.frames(10);
    }
    return null;
  }

  // Closed-loop lane flight for the inverted UFO: every step reads the real
  // altitude and only taps when the body has drifted too close to the ceiling
  // (a tap sets vy away from the ceiling, inverted gravity lifts it back), so the
  // centre stays inside the safe band instead of a fixed-duration hop. If x stops
  // advancing the body is nudged down over a lip and the measured trail shows it.
  async flyLane(id, targetX, { yLow = 178, yHigh = 214, timeoutFrames = 1200 } = {}) {
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    const jump = `p${id}_jump`;
    await this.press(dir);
    let p = p0;
    let used = 0;
    let taps = 0;
    let stuck = 0;
    let lastX = p0.x;
    const trail = [];
    const at0 = await this.attempts();
    while (used < timeoutFrames) {
      p = await this.player(id);
      if (dirRight ? p.x >= targetX : p.x <= targetX) break;
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      if (trail.length < 60) trail.push([Math.round(p.x), Math.round(p.y)]);
      if (p.y < yLow) {
        await this.tap(jump);
        taps += 1;
        used += 3;
        continue;
      }
      if (Math.abs(p.x - lastX) < 1.0) stuck += 1;
      else {
        stuck = 0;
        lastX = p.x;
      }
      if (stuck >= 4) {
        await this.tap(jump);
        taps += 1;
        stuck = 0;
      }
      await this.frames(2);
      used += 2;
    }
    await this.release(dir);
    this.note("fly_lane", {
      id,
      targetX,
      band: [yLow, yHigh],
      from: { x: +p0.x.toFixed(1), y: +p0.y.toFixed(1) },
      reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form },
      frames: used,
      taps,
      dead: (await this.attempts()) > at0,
      trail,
    });
    return p;
  }

  // SHIP: hold thrust (a tap only nudges vy) while staying put until the hull
  // clears a horizontal obstacle overhead. Used to rise above the 120px-tall
  // laser beam (300..420) before flying across, instead of racing its dark phase.
  async thrustClimb(id, yTarget, { timeoutFrames = 400 } = {}) {
    let p = await this.player(id);
    const jump = `p${id}_jump`;
    const at0 = await this.attempts();
    let used = 0;
    await this.press(jump);
    while (used < timeoutFrames && p.y > yTarget) {
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      await this.frames(2);
      used += 2;
      p = await this.player(id);
    }
    await this.release(jump);
    this.note("thrust_climb", {
      id,
      yTarget,
      reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form },
      frames: used,
      dead: (await this.attempts()) > at0,
    });
    return p;
  }

  // UFO + inverted gravity: each tap sets vy = +HOP (away from the ceiling) and
  // gravity pulls it back up, so altitude is held Flappy-Bird style by tapping
  // only when the body drifts too close to the ceiling. Used to duck the 30px
  // ceiling spike that hangs into the 144px top corridor.
  async hopHold(id, targetX, { yNear = 172, yFar = 214, timeoutFrames = 900, sampleEvery = 2 } = {}) {
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    const jump = `p${id}_jump`;
    await this.press(dir);
    let p = p0;
    let used = 0;
    let taps = 0;
    const trail = [];
    const attempts0 = await this.attempts();
    while (used < timeoutFrames) {
      p = await this.player(id);
      if (dirRight ? p.x >= targetX : p.x <= targetX) break;
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      if (trail.length < 40) trail.push([+p.x.toFixed(0), +p.y.toFixed(0)]);
      if (p.y < yNear) {
        await this.tap(jump);
        taps += 1;
      }
      await this.frames(sampleEvery);
      used += sampleEvery;
    }
    await this.release(dir);
    this.note("hop_hold", {
      id,
      targetX,
      from: { x: +p0.x.toFixed(1), y: +p0.y.toFixed(1) },
      reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form },
      frames: used,
      taps,
      dead: (await this.attempts()) > attempts0,
      trail,
    });
    return p;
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
    const out = await this.call("inspect_node", {
      node: "/root/LevelRoot/RespawnCoordinator",
      properties: ["attempt_count"],
    });
    return out?.properties?.attempt_count ?? 0;
  }

  async gateDone() {
    const out = await this.call("inspect_node", {
      node: "/root/LevelRoot/Mechanisms/DualExitGate",
      properties: ["_done"],
    });
    return !!out?.properties?._done;
  }

  async errors() {
    const out = await this.call("get_errors", {});
    return out?.errors ?? [];
  }

  async shot(name) {
    try {
      await this.call("take_screenshot", {
        path: `.tmp/mcp/runs/${name}.png`,
        responseMode: "path_only",
        options: { overwrite: true },
      });
      this.note("screenshot", { file: `.tmp/mcp/runs/${name}.png` });
    } catch (err) {
      this.note("screenshot_failed", { name, error: String(err.message) });
    }
  }

  // Walk toward targetX using only held direction keys. Jumps are tapped at
  // explicit world-x triggers (`jumpAt`) or when the player stalls against a
  // step (stallJump). Never sets position.
  async walk(id, targetX, opts = {}) {
    const {
      tol = 12,
      timeoutFrames = 700,
      sampleEvery = 4,
      jumpAt = [],
      stallJump = true,
      jumpHoldFrames = 2,
    } = opts;
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    const jump = `p${id}_jump`;
    const pending = [...jumpAt];
    await this.press(dir);
    let p = p0;
    let used = 0;
    let lastX = p0.x;
    let stallMs = 0;
    let jumps = 0;
    let maxStep = 0;
    const jumpXs = [];
    const trail = [];
    const attempts0 = await this.attempts();
    while (used < timeoutFrames) {
      await this.frames(sampleEvery);
      used += sampleEvery;
      p = await this.player(id);
      if (trail.length < 60) trail.push([+p.x.toFixed(0), +p.y.toFixed(0), p.form[0]]);
      // Stop on crossing (not on a window): polling steps can be wider than tol.
      const crossed = dirRight ? p.x >= targetX - tol : p.x <= targetX + tol;
      if (crossed) break;
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      // Explicit jump triggers: fire when we cross them in the travel direction.
      while (pending.length) {
        const trigger = pending[0];
        const crossed = dirRight ? p.x >= trigger : p.x <= trigger;
        if (!crossed) break;
        pending.shift();
        jumpXs.push({ trigger, at: +p.x.toFixed(1) });
        await this.tap(jump);
        jumps += 1;
        await this.frames(jumpHoldFrames);
      }
      const moved = Math.abs(p.x - lastX);
      maxStep = Math.max(maxStep, moved);
      lastX = p.x;
      stallMs = moved < 1.5 ? stallMs + sampleEvery * (1000 / 120) : 0;
      if (stallJump && stallMs > 260) {
        await this.tap(jump);
        jumps += 1;
        stallMs = 0;
        await this.frames(8);
      }
    }
    await this.release(dir);
    await this.frames(4);
    p = await this.player(id);
    // Brake correction: kill leftover overshoot with short counter-taps.
    for (let i = 0; i < 4 && Math.abs(p.x - targetX) > tol * 2; i += 1) {
      const back = p.x > targetX ? `p${id}_left` : `p${id}_right`;
      await this.press(back);
      await this.frames(2);
      await this.release(back);
      await this.frames(4);
      p = await this.player(id);
    }
    const att = await this.attempts();
    this.note("walk", {
      id,
      targetX,
      from: { x: +p0.x.toFixed(1), y: +p0.y.toFixed(1) },
      reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form, gravity: p.gravity },
      frames: used,
      jumps,
      jumpXs,
      maxStep: +maxStep.toFixed(1),
      attempts: att,
      died: att > attempts0,
      trail,
    });
    return p;
  }

  // Ship altitude-hold flight: jump = thrust up, action = dive down, neutral = hover.
  // Never writes position.
  async fly(id, targetX, { yTarget = 385, yMin = 352, yMax = 418, timeoutFrames = 900, sampleEvery = 3, holdJump = true } = {}) {
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    const jump = `p${id}_jump`;
    const action = `p${id}_action`;
    await this.press(dir);
    let p = p0;
    let used = 0;
    let jumping = false;
    let diving = false;
    const trail = [];
    while (used < timeoutFrames) {
      p = await this.player(id);
      const crossed = dirRight ? p.x >= targetX : p.x <= targetX;
      if (crossed) break;
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      if (trail.length < 60) trail.push([+p.x.toFixed(0), +p.y.toFixed(0)]);
      const wantThrust = holdJump && (
        p.y > yTarget + 6 && p.vy > -110
        || p.y >= yMin && p.y <= yTarget + 6 && p.vy > 60
      );
      const wantDive = holdJump && !wantThrust && (
        p.y < yTarget - 6 && p.vy < 110
        || p.y <= yMax && p.y >= yTarget - 6 && p.vy < -60
      );
      if (wantThrust && !jumping) {
        if (diving) {
          await this.release(action);
          diving = false;
        }
        await this.press(jump);
        jumping = true;
      } else if ((!wantThrust || p.y < yMin) && jumping) {
        await this.release(jump);
        jumping = false;
      }
      if (wantDive && !diving && !jumping) {
        await this.press(action);
        diving = true;
      } else if ((!wantDive || p.y > yMax) && diving) {
        await this.release(action);
        diving = false;
      }
      await this.frames(sampleEvery);
      used += sampleEvery;
    }
    if (jumping) await this.release(jump);
    if (diving) await this.release(action);
    await this.release(dir);
    this.note("fly", {
      id,
      targetX,
      from: { x: +p0.x.toFixed(1), y: +p0.y.toFixed(1) },
      reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form },
      frames: used,
      trail,
      attempts: await this.attempts(),
    });
    return p;
  }

  // Push a rigid body left by walking into it, stopping when `done()` is true.
  async pushLeft(id, done, { timeoutFrames = 700, sampleEvery = 3, boxPath = null } = {}) {
    const left = `p${id}_left`;
    await this.clearInputs();
    const boxNow = async () => (boxPath ? await this.inspect(boxPath, ["global_position", "constant_force"]) : null);
    await this.press(left);
    let used = 0;
    let state = null;
    const trail = [];
    while (used < timeoutFrames) {
      await this.frames(sampleEvery);
      used += sampleEvery;
      state = await done();
      const pp = await this.player(id);
      if (trail.length < 40) trail.push({ x: +pp.x.toFixed(1), y: +pp.y.toFixed(1), vx: +pp.vx.toFixed(0), box: (await boxNow())?.global_position?.x, force: (await boxNow())?.constant_force?.x });
      if (state) break;
    }
    await this.release(left);
    await this.frames(10);
    this.note("push_left", { id, frames: used, done: !!state, attempts: await this.attempts(), trail, boxEnd: await boxNow() });
    return state;
  }

  // Normal-gravity UFO climb: tap only while below the target height.
  async hopClimb(id, yTarget, { timeoutFrames = 500 } = {}) {
    let p = await this.player(id);
    let used = 0;
    let taps = 0;
    while (used < timeoutFrames && p.y > yTarget) {
      if (p.locked) break;
      await this.tap(`p${id}_jump`);
      taps += 1;
      used += 3;
      p = await this.player(id);
    }
    this.note("hop_climb", { id, yTarget, reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1) }, taps });
    return p;
  }

  // Normal-gravity UFO hover while travelling: tap whenever the body sinks.
  async hopAlt(id, targetX, { yMax = 165, timeoutFrames = 500, sampleEvery = 2 } = {}) {
    const p0 = await this.player(id);
    const dirRight = targetX >= p0.x;
    const dir = dirRight ? `p${id}_right` : `p${id}_left`;
    await this.press(dir);
    let p = p0;
    let used = 0;
    let taps = 0;
    while (used < timeoutFrames) {
      p = await this.player(id);
      if (dirRight ? p.x >= targetX : p.x <= targetX) break;
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      if (p.y > yMax) {
        await this.tap(`p${id}_jump`);
        taps += 1;
      }
      await this.frames(sampleEvery);
      used += sampleEvery;
    }
    await this.release(dir);
    this.note("hop_alt", { id, targetX, reached: { x: +p.x.toFixed(1), y: +p.y.toFixed(1) }, taps });
    return p;
  }

  // Wait for a FRESH dark phase: polling for `off` alone can return at the tail of
  // a window (a 1.8s/0.5 laser has only 0.9s dark), so the first crossing step
  // happens right as the beam re-arms. Waiting for ON then OFF lands at the start.
  async waitCycle(nodePath, { timeoutFrames = 900, property = "is_on" } = {}) {
    let used = 0;
    while (used < timeoutFrames) {
      if ((await this.inspect(nodePath, [property]))[property]) break;
      await this.frames(6);
      used += 6;
    }
    return this.waitOff(nodePath, { timeoutFrames, property });
  }

  // Poll a blinking hazard until it is dark; walking into an `is_on` beam is a kill.
  async waitOff(nodePath, { timeoutFrames = 600, property = "is_on" } = {}) {
    let used = 0;
    while (used < timeoutFrames) {
      const props = await this.inspect(nodePath, [property]);
      if (!props[property]) return true;
      await this.frames(6);
      used += 6;
    }
    return false;
  }

  // Jump toward a spot and stop driving once the body crosses targetX, so it can
  // land on a narrow stepping stone (floating boxes, lift deck) instead of
  // overshooting the full ~300px jump arc.
  async jumpTo(id, targetX, { timeoutFrames = 240, settleFrames = 45 } = {}) {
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
      if (p.locked) {
        this.note("death_at", { id, x: +p.x.toFixed(1), y: +p.y.toFixed(1), form: p.form });
        break;
      }
      await this.frames(2);
      used += 2;
    }
    await this.release(dir);
    await this.frames(settleFrames);
    const q = await this.player(id);
    this.note("jump_to", {
      id,
      targetX,
      from: { x: +p0.x.toFixed(0), y: +p0.y.toFixed(0) },
      reached: { x: +q.x.toFixed(0), y: +q.y.toFixed(0), form: q.form },
    });
    return q;
  }

  // Jump straight up, then drift left near the apex: the mirror of hopUpRight,
  // for a ledge that sits to the left of the clear jump column.
  async hopUpLeft(id, dirFrames = 15, { riseFrames = 14, settleFrames = 45 } = {}) {
    const p0 = await this.player(id);
    await this.tap(`p${id}_jump`);
    await this.frames(riseFrames);
    await this.press(`p${id}_left`);
    await this.frames(dirFrames);
    await this.release(`p${id}_left`);
    await this.frames(settleFrames);
    const q = await this.player(id);
    this.note("hop_up_left", { id, from: { x: +p0.x.toFixed(0), y: +p0.y.toFixed(0) }, reached: { x: +q.x.toFixed(0), y: +q.y.toFixed(0) } });
    return q;
  }

  // Jump straight up, then drift sideways near the apex: used to clear a ledge
  // whose side face would otherwise block a rising jump.
  async hopUpRight(id, dirFrames = 16, { riseFrames = 18, settleFrames = 40 } = {}) {
    const p0 = await this.player(id);
    await this.tap(`p${id}_jump`);
    await this.frames(riseFrames);
    await this.press(`p${id}_right`);
    await this.frames(dirFrames);
    await this.release(`p${id}_right`);
    await this.frames(settleFrames);
    const q = await this.player(id);
    this.note("hop_up_right", {
      id,
      from: { x: +p0.x.toFixed(0), y: +p0.y.toFixed(0) },
      reached: { x: +q.x.toFixed(0), y: +q.y.toFixed(0) },
    });
    return q;
  }

  // Push a rigid body right by walking into it, stopping when `done()` is true.
  async pushRight(id, done, { timeoutFrames = 900, sampleEvery = 3, boxPath = null } = {}) {
    await this.clearInputs();
    const right = `p${id}_right`;
    const boxNow = async () => (boxPath ? await this.inspect(boxPath, ["global_position"]) : null);
    await this.press(right);
    let used = 0;
    let state = null;
    const trail = [];
    while (used < timeoutFrames) {
      await this.frames(sampleEvery);
      used += sampleEvery;
      state = await done();
      if (trail.length < 24) {
        const pp = await this.player(id);
        trail.push({ x: +pp.x.toFixed(0), box: +((await boxNow())?.global_position?.x ?? 0).toFixed(0) });
      }
      if (state) break;
    }
    await this.release(right);
    await this.frames(10);
    this.note("push_right", { id, frames: used, done: !!state, trail, boxEnd: await boxNow() });
    return state;
  }

  // Wait until the player's y stops changing (landed / standing on a platform).
  async waitGrounded(id, { timeoutFrames = 240, sampleEvery = 4 } = {}) {
    let prev = await this.player(id);
    let stable = 0;
    let used = 0;
    while (used < timeoutFrames) {
      await this.frames(sampleEvery);
      used += sampleEvery;
      const p = await this.player(id);
      if (Math.abs(p.y - prev.y) < 0.6) stable += sampleEvery;
      else stable = 0;
      prev = p;
      if (stable >= 12) return p;
    }
    return prev;
  }

  // Retry a walk until it lands near the target (deaths respawn at checkpoints,
  // so one leg may need to be replayed from further back).
  async walkRetry(id, targetX, opts = {}) {
    let p = null;
    for (let attempt = 0; attempt < 3; attempt += 1) {
      p = await this.walk(id, targetX, opts);
      if (Math.abs(p.x - targetX) <= 40) return p;
      await this.frames(60);
      p = await this.player(id);
      if (Math.abs(p.x - targetX) <= 40) return p;
    }
    return p;
  }

  async waitForX(id, targetX, { tol = 12, timeoutFrames = 400, sampleEvery = 5 } = {}) {
    let p = await this.player(id);
    let used = 0;
    while (used < timeoutFrames && Math.abs(p.x - targetX) > tol) {
      await this.frames(sampleEvery);
      used += sampleEvery;
      p = await this.player(id);
    }
    return p;
  }

  async stand(id, ms) {
    await this.frames(Math.round(ms / 8.33));
  }

  async jumpHeld(id, frames) {
    await this.press(`p${id}_jump`);
    await this.frames(frames);
    await this.release(`p${id}_jump`);
  }
}

// ---------------------------------------------------------------------------
// Routes. Each one only uses keyboard input; all positioning is done by walking.
// ---------------------------------------------------------------------------

async function playLevel1(r) {
  // P1 crosses by walking through the cyan trench (spikes safe for P1).
  const p1To = (x, extra = {}) => r.walkRetry(1, x, { jumpAt: [1075], timeoutFrames: 900, ...extra });
  // P2 only crosses the cyan trench over the lowered walkway (jump at x=400).
  const p2To = (x, extra = {}) => r.walkRetry(2, x, { jumpAt: [400], timeoutFrames: 900, ...extra });

  // 1) P1 latches ButtonA (TOGGLE) -> cyan walkway lowers for P2.
  await p1To(1012);
  await r.frames(140); // let the walkway finish its 120px travel
  r.note("button_a", await r.player(1));
  // 2) P2 jumps onto the lowered cyan walkway and walks across to the island.
  await p2To(1012);
  // 3) P2 walks through the orange trench (safe for P2) to ButtonB.
  await p2To(1588);
  await r.frames(140);
  r.note("button_b", await r.player(2));
  // 4) P1 jumps onto the lowered orange walkway and crosses.
  await p1To(1588);
  await r.shot("level_01_mid");
  // 5) Both reach the lift deck at the plateau wall (x=1920).
  await p1To(1886);
  await p2To(1886);
  await r.frames(30);
  r.note("pre_stack", { p1: await r.player(1), p2: await r.player(2) });
  // 6) P2 hops onto P1's head, waits to land, then jumps right onto the plateau.
  await r.tap("p2_jump");
  const onHead = await r.waitGrounded(2);
  r.note("on_head", onHead);
  if (onHead.y < 395) {
    await r.press("p2_right");
    await r.tap("p2_jump");
    await r.frames(90);
    await r.release("p2_right");
    await r.frames(20);
    r.note("after_stack", { p1: await r.player(1), p2: await r.player(2) });
  }
  // 7) P1 must stand ON ButtonC (HOLD) so the lift carries P2 up from 1898.
  //    A plain walk can stop ~24px past the plate (measured x=2076 while the
  //    plate ends at ~2052): the button reads off, the lift never rises and P2
  //    is stranded below the wall, so verify is_on and step back until it holds.
  const BTN_C = "/root/LevelRoot/Mechanisms/ButtonC";
  const btnCOn = async () => !!(await r.inspect(BTN_C, ["is_on"])).is_on;
  await r.walkRetry(2, 2016, { tol: 10, timeoutFrames: 400 });
  await r.frames(170);
  r.note("p1_after_lift", await r.player(1));
  await r.walkRetry(1, 2060, { timeoutFrames: 400 });
  for (let i = 0; i < 10 && !(await btnCOn()); i += 1) {
    await r.press("p1_left");
    await r.frames(6);
    await r.release("p1_left");
    await r.frames(14);
  }
  r.note("button_c", { is_on: await btnCOn(), p1: await r.player(1) });
  await r.frames(40);
  // 8) Both enter the dual exit gate.
  await r.walkRetry(2, 2218, { timeoutFrames: 400 });
  await r.walkRetry(1, 2218, { timeoutFrames: 400 });
  await r.frames(120);
}

async function playLevel2(r) {
  const BUTTON = "/root/LevelRoot/Mechanisms/PressureButton";
  const BOX = "/root/LevelRoot/Mechanisms/CoopBox";
  const buttonOn = async () => !!(await r.inspect(BUTTON, ["is_on"])).is_on;
  const boxX = async () => (await r.inspect(BOX, ["global_position"])).global_position.x;

  // 1) P1 takes the SHIP portal; P2 climbs on the ship's back platform.
  await r.walkRetry(1, 340, { timeoutFrames: 400 });
  await r.walkRetry(2, 340, { timeoutFrames: 400 });
  await r.tap("p2_jump");
  r.note("p2_on_ship", await r.waitGrounded(2));
  // 2) Ship carries P2 over the 7-tile pit, under the ceiling spike.
  await r.fly(1, 900, { yTarget: 385, yMin: 356, yMax: 420, timeoutFrames: 500 });
  await r.frames(60);
  r.note("after_flight", { p1: await r.player(1), p2: await r.player(2) });
  // 3) Ship hops OVER the box (bottom 372 clears box top 392) and lands to its right.
  await r.fly(1, 1180, { yTarget: 348, yMin: 330, yMax: 386, timeoutFrames: 600 });
  await r.frames(70);
  r.note("after_hop", { p1: await r.player(1), p2: await r.player(2), box_x: await boxX() });
  // 4) P2 steps off to the right of the box, then gently nudges it LEFT onto the HOLD button (at ~1000).
  await r.walkRetry(2, 1215, { timeoutFrames: 300 });
  const btnPos = await r.inspect(BUTTON, ["global_position"]);
  const btnX = btnPos?.global_position?.x ?? 1000;
  for (let i = 0; i < 14; i += 1) {
    if (await buttonOn()) break;
    const bx = await boxX();
    if (bx <= btnX + 20) break;
    // Walk up gently until P2 touches the box, then stop and let damping settle it.
    await r.press("p2_left");
    await r.frames(bx - btnX > 90 ? 5 : 3);
    await r.release("p2_left");
    await r.frames(36);
  }
  await r.walkRetry(2, 1215, { timeoutFrames: 200 });
  await r.frames(25);
  r.note("button_state", { is_on: await buttonOn(), box_x: await boxX(), btn_x: btnX });
  await r.shot("level_02_box");
  if (!(await buttonOn())) throw new Error(`box never rested on the pressure button (box x=${(await boxX()).toFixed(1)})`);
  // 5) Ship flies through the open gate lane (y band 336..432) over the orange pit.
  await r.fly(1, 1800, { yTarget: 392, yMin: 372, yMax: 420, timeoutFrames: 900 });
  await r.frames(60);
  r.note("p1_past_orange", await r.player(1));
  // 6) P2 follows on foot through the gate and the orange pit (safe for P2).
  await r.walkRetry(2, 1760, { timeoutFrames: 900 });
  r.note("p2_past_orange", await r.player(2));
  r.note("button_after_p2", { is_on: await buttonOn(), box_x: await boxX() });
  // 7) CUBE portal at 1840 turns the ship back into a cube; then both enter the exit gate.
  await r.walkRetry(1, 1860, { timeoutFrames: 500 });
  r.note("p1_after_cube_portal", await r.player(1));
  await r.walkRetry(2, 2170, { timeoutFrames: 700 });
  await r.walkRetry(1, 2170, { timeoutFrames: 700 });
  await r.frames(120);
}

async function playLevel3(r) {
  const gateOpen = async (name) => !!(await r.inspect(`/root/LevelRoot/Mechanisms/${name}`, ["is_open"])).is_open;
  const buttonOn = async (name) => !!(await r.inspect(`/root/LevelRoot/Mechanisms/${name}`, ["is_on"])).is_on;

  // 1) P2 walks the floor lane first (a death here respawns P1 too), clearing the
  //    neutral floor spike at x=632..728. Sample every 2 frames (~7px) so the jump
  //    trigger fires well before the hitbox instead of 40px past it.
  await r.walkRetry(2, 1000, { jumpAt: [500], sampleEvery: 2, timeoutFrames: 1200 });
  r.note("p2_at_button", await r.player(2));
  // 2) P1 steps into the gravity portal (280) -> rises under the mid platform.
  await r.walkRetry(1, 288, { timeoutFrames: 400 });
  await r.frames(90);
  r.note("p1_inverted", await r.player(1));
  // 3) Drift right past the platform edge (336) -> rises to the ceiling lane.
  await r.walkRetry(1, 380, { timeoutFrames: 300 });
  await r.frames(120);
  r.note("p1_ceiling", await r.player(1));
  // 4) UFO portal at 440 on the ceiling lane.
  await r.walkRetry(1, 450, { timeoutFrames: 300 });
  await r.frames(40);
  r.note("p1_ufo", await r.player(1));
  // 5) Duck the 30px ceiling spike at 680..? by flying mid-corridor with UFO
  //    taps, then let inverted gravity re-attach to the ceiling past it.
  await r.walkRetry(1, 470, { timeoutFrames: 300 });
  // Tap threshold 196 keeps the hull ~70px below the 102..126 spike hitbox even
  // with one ~25px rise between MCP reads; 780 is still inside the jump shaft, so
  // inverted gravity then carries the UFO back up to the ceiling.
  await r.hopHold(1, 780, { yNear: 196, yFar: 232, timeoutFrames: 700 });
  await r.frames(90);
  await r.walkRetry(1, 1000, { timeoutFrames: 500 });
  r.note("p1_at_button", await r.player(1));
  // 6) SIMULTANEOUS pair (<0.5s window). A plate only fires body_entered on
  //    ENTRY, so both players must stand clear of their plates first: P2 had
  //    parked on the lower plate and P1 was already touching the upper one.
  await r.walkRetry(2, 960, { timeoutFrames: 400 });
  await r.walkRetry(1, 950, { timeoutFrames: 400 });
  await r.press("p1_right");
  await r.press("p2_right");
  await r.frames(26);
  await r.release("p1_right");
  await r.release("p2_right");
  await r.frames(40);
  r.note("buttons_raw", { top: await buttonOn("ButtonTop"), bottom: await buttonOn("ButtonBottom") });
  const latched = { top: await gateOpen("MiddleWall"), bottom: await gateOpen("LowerWall") };
  r.note("buttons_latched", latched);
  await r.shot("level_03_gate");
  if (!latched.top || !latched.bottom) {
    throw new Error(`simultaneous buttons did not open both gates: ${JSON.stringify(latched)}`);
  }
  // 7) P1 crosses to the exit gravity portal on the ceiling and drops to the floor.
  await r.walkRetry(1, 1690, { timeoutFrames: 900 });
  await r.frames(160);
  r.note("p1_back_normal", await r.player(1));
  // 8) P2 follows through the opened gates; both take the CUBE portal then exit.
  await r.walkRetry(2, 1900, { timeoutFrames: 1200 });
  await r.walkRetry(1, 1910, { timeoutFrames: 600 });
  r.note("p1_after_cube_portal", await r.player(1));
  await r.walkRetry(2, 2170, { timeoutFrames: 500 });
  await r.walkRetry(1, 2170, { timeoutFrames: 500 });
  await r.frames(120);
}

async function playLevel4(r) {
  const LASER = "/root/LevelRoot/Hazards/LaserGate";
  const doorOpen = async () => !!(await r.inspect("/root/LevelRoot/Mechanisms/ExitPlatformDoor", ["is_open"])).is_open;

  // 1) Both take the DASH portal. The portal used to be P1_ONLY, which left P2
  //    (cube) with no way across the 192px spiked pit at 432..624 at all.
  await r.walkRetry(1, 336, { timeoutFrames: 400 });
  await r.walkRetry(2, 336, { timeoutFrames: 500 });
  await r.frames(25);
  r.note("dash_forms", { p1: await r.player(1), p2: await r.player(2) });
  if ((await r.player(2)).form !== "DASH") throw new Error("P2 did not become DASH");

  // 2) Dash in the AIR: a grounded dash only clears the 192px pit from a 17px
  //    window (415..432) — jump first, then dash at ~345px. The dash locks vy=0
  //    and its 209px carry both shatters the wall and crosses the spikes.
  for (const id of [1, 2]) {
    await r.walk(id, 380, { tol: 8, timeoutFrames: 300 });
    await r.tap(`p${id}_jump`);
    await r.frames(7);
    // Hold the direction through the dash so `last_facing_dir` cannot be 0/-1 when
    // activate_dash() reads it (a silent left-dash just throws the player back).
    await r.press(`p${id}_right`);
    await r.frames(2);
    await r.press(`p${id}_action`);
    await r.frames(4);
    await r.release(`p${id}_action`);
    await r.frames(36);
    await r.release(`p${id}_right`);
    await r.frames(6);
    const p = await r.player(id);
    r.note("after_dash", { id, p });
    if (p.x < 630) throw new Error(`P${id} dash did not clear the pit (x=${p.x.toFixed(1)})`);
  }

  // 3) P2 jumps the 1-tile hole at 720..768 and takes the SHIP portal at 920.
  await r.jumpTo(2, 920, { settleFrames: 55 });
  await r.walk(2, 920, { tol: 10, timeoutFrames: 300 });
  await r.frames(20);
  r.note("p2_ship", await r.player(2));

  // 4) P1 jumps the hole and stops WELL clear of the laser: its kill edge is
  //    1138 - 22 = 1116. A death here respawns both players, so P1 goes first.
  await r.jumpTo(1, 1040, { settleFrames: 55 });
  await r.walk(1, 1040, { tol: 8, timeoutFrames: 400 });
  r.note("p1_before_laser", await r.player(1));

  // 5) P1 crosses the laser while dark and jumps the floor spike at 1170, landing
  //    on the UFO portal at 1460.
  if (!(await r.waitCycle(LASER))) throw new Error("laser never switched off");
  r.note("laser_off_p1");
  // Trigger 1100, not 1140: the jumpAt check is evaluated on an MCP read, so the
  // actual launch lands ~28px later; the spike's kill edge is 1202 - 22 = 1180.
  await r.walk(1, 1480, { jumpAt: [1100], sampleEvery: 2, timeoutFrames: 400 });
  r.note("p1_dash_clear", await r.player(1));
  if ((await r.player(1)).form !== "UFO") {
    throw new Error(`P1 never reached the UFO portal (x=${(await r.player(1)).x.toFixed(1)})`);
  }
  // 6) UFO up to the ceiling button at (1600,106), then drop to the floor.
  // The ceiling plate is only 96..116 tall: at y=138 the hull's top (116) just
  // grazes it and the Area2D never overlaps, so hold ~120 instead.
  await r.hopClimb(1, 130, { timeoutFrames: 600 });
  await r.hopAlt(1, 1600, { yMax: 140, timeoutFrames: 400 });
  await r.frames(30);
  r.note("ceiling_button", { p1: await r.player(1), door: await doorOpen() });
  await r.frames(80);
  for (let i = 0; i < 20 && !(await doorOpen()); i += 1) await r.frames(10);
  if (!(await doorOpen())) throw new Error("ExitPlatformDoor never opened");

  // 7) P2 takes the HIGH lane over the beam: the laser is only 120px tall
  //    (300..420) and the ceiling slab over it ends at y=192, so a ship hovering
  //    at ~230 passes above the beam while it is still armed - no race against the
  //    0.8s dark window. The old timed hold crossed while dark but gravity sank
  //    the hull into SpikeFloor (1202..1298, top 402) and the death respawned P2
  //    at Checkpoint2's marker (1424,380).
  await r.fly(2, 960, { yTarget: 352, yMin: 334, yMax: 378, timeoutFrames: 600 });
  // Kill the residual right-drift before climbing: the beam's kill edge is
  // 1138-22 = 1116, and thrusting from 1087 carried the hull into it (measured
  // death at 1116.8 while still at y=350).
  await r.clearInputs();
  await r.thrustClimb(2, 226);
  await r.fly(2, 1370, { yTarget: 226, yMin: 208, yMax: 268, timeoutFrames: 600 });
  r.note("p2_over_laser", await r.player(2));
  if ((await r.player(2)).locked) throw new Error("P2 died in the laser corridor");
  if ((await r.player(2)).x < 1300) throw new Error("P2 could not cross the laser corridor");
  // Drop back to the floor only after the beam and the floor spike are behind,
  // then settle into the 96px door lane (336..432).
  await r.fly(2, 1430, { yTarget: 390, yMin: 378, yMax: 404, timeoutFrames: 500 });
  r.note("p2_floor_past_spike", await r.player(2));
  await r.fly(2, 1650, { yTarget: 392, yMin: 384, yMax: 402, timeoutFrames: 600 });
  r.note("p2_before_door", await r.player(2));

  // 8) Both pass the 96px door lane (336..432) and finish on the exit gate.
  await r.fly(2, 1860, { yTarget: 392, yMin: 374, yMax: 402, timeoutFrames: 700 });
  await r.walkRetry(1, 1860, { timeoutFrames: 600 });
  await r.walkRetry(2, 2000, { timeoutFrames: 600 });
  await r.walkRetry(1, 2000, { timeoutFrames: 600 });
  await r.walkRetry(2, 2150, { timeoutFrames: 400 });
  await r.walkRetry(1, 2150, { timeoutFrames: 400 });
  await r.frames(120);
}

async function playLevel5(r) {
  const midOpen = async () => !!(await r.inspect("/root/LevelRoot/Mechanisms/MidGate", ["is_open"])).is_open;
  const PIT1_LIP = 404;

  // 1) P1 crosses the 336px spiked pit (432..768) on the floating box pair, then
  //    climbs the two one-way ledges (816..912 @336, 768..864 @240) to ButtonHigh.
  //    Full-speed arcs are ~290px long and fly clean over both boxes, so walk to
  //    the lip, stop, then make one short standing jump per stone. Each box is a
  //    40px cube, but a player standing on one is supported while its centre is
  //    within +-22px of the cube's centre, i.e. a ~84px landing window.
  const boxes = async () => ({
    a: +(await r.inspect("/root/LevelRoot/Mechanisms/FloatPair/BoxA", ["global_position"])).global_position.x.toFixed(0),
    b: +(await r.inspect("/root/LevelRoot/Mechanisms/FloatPair/BoxB", ["global_position"])).global_position.x.toFixed(0),
  });
  const crossPit1 = async (id) => {
    r.note("boxes_before", await boxes());
    // A death respawns both players at Checkpoint1 (960), i.e. already past this
    // pit: walking back left would only drop them in the spikes again.
    const start = await r.player(id);
    if (start.x > 800) {
      r.note("already_past_pit1", { id, p: start });
      return;
    }
    // Two-stage approach: a single coarse walk to the lip can sample so late that
    // the player is already over the spikes when the loop breaks.
    await r.walk(id, 320, { tol: 10, timeoutFrames: 300 });
    await r.walk(id, 395, { tol: 3, sampleEvery: 1, timeoutFrames: 200 });
    await r.frames(10);
    await r.jumpTo(id, 505, { settleFrames: 50 });
    r.note("on_box_a", { id, p: await r.player(id), boxes: await boxes() });
    await r.jumpTo(id, 650, { settleFrames: 50 });
    r.note("on_box_b", { id, p: await r.player(id), boxes: await boxes() });
    await r.jumpTo(id, 775, { settleFrames: 55 });
  };
  // P2 goes first: whoever is parked near the gate for a whole phase gets reset
  // to the checkpoint when the other player triggers one, and P2's route passes
  // Checkpoint1 (960) which would drag a waiting P1 back to its spawn.
  await crossPit1(2);
  // The third jump lands on the 336 one-way ledge (816..912), not the floor, so
  // drop off its right end first - ButtonA sits on the floor at 840.
  await r.walk(2, 980, { tol: 10, timeoutFrames: 400 });
  await r.walk(2, 840, { tol: 6, timeoutFrames: 400 });
  await r.frames(40);
  r.note("p2_button_a", { p: await r.player(2), on: (await r.inspect("/root/LevelRoot/Mechanisms/ButtonA", ["is_on"])).is_on });
  // Stop before the cyan spike at 1056 (deadly to P2) and hop it; a coarse walk
  // overshoots past the break point by ~15px.
  await r.walk(2, 1000, { tol: 4, sampleEvery: 2, timeoutFrames: 300 });
  await r.jumpTo(2, 1145, { settleFrames: 45 });
  await r.walk(2, 1258, { tol: 6, timeoutFrames: 400 });
  await r.frames(40);
  r.note("p2_orange", { p: await r.player(2), on: (await r.inspect("/root/LevelRoot/Mechanisms/ButtonOrange", ["is_on"])).is_on });

  // 2) P1 crosses the same 336px pit. The optional ButtonHigh climb (336 -> 240
  //    -> 144) is not taken: it needs two apex-drifts inside 40px windows, which
  //    this harness's tap timing cannot hit reliably. It is a bonus anyway - the
  //    lift at 1536 is a stepping stone at either height (deck 408 down / 348
  //    raised), so pit2 is crossed below. P1 then latches ButtonCyan (1140).
  await crossPit1(1);
  await r.walk(1, 842, { tol: 8, timeoutFrames: 300 });
  r.note("p1_on_low_ledge", await r.player(1));
  // Stop as soon as the button latches: the orange spike at 1176 kills P1 and a
  // coarse walk coasts ~15px past its break point.
  for (const target of [1085, 1105, 1125]) {
    await r.walk(1, target, { tol: 4, sampleEvery: 2, timeoutFrames: 240 });
    await r.frames(20);
    if ((await r.inspect("/root/LevelRoot/Mechanisms/ButtonCyan", ["is_on"])).is_on) break;
  }
  r.note("p1_cyan", { p: await r.player(1), on: (await r.inspect("/root/LevelRoot/Mechanisms/ButtonCyan", ["is_on"])).is_on });
  await r.jumpTo(1, 1245, { settleFrames: 50 });
  r.note("p1_past_orange_spike", await r.player(1));
  await r.frames(40);
  r.note("mid_buttons", { p1: await r.player(1), p2: await r.player(2), open: await midOpen() });
  if (!(await midOpen())) throw new Error("MidGate did not open from both polarised buttons");

  // 4) Both cross the second 336px pit on the lift deck at 1536.
  for (const id of [1, 2]) {
    await r.walk(id, 1360, { tol: 10, timeoutFrames: 700 });
    await r.jumpTo(id, 1510, { settleFrames: 45 });
    await r.jumpTo(id, 1800, { settleFrames: 55 });
    r.note("past_pit2", { id, p: await r.player(id) });
  }
  await r.walkRetry(2, 2200, { timeoutFrames: 700 });
  await r.walkRetry(1, 2200, { timeoutFrames: 700 });
  await r.frames(120);
}

async function playLevel6(r) {
  const LASER_TOP = "/root/LevelRoot/Hazards/LaserTop";
  const BOX = "/root/LevelRoot/Mechanisms/CoopBox";
  const boxX = async () => (await r.inspect(BOX, ["global_position"])).global_position.x;
  const gates = async () => ({
    top: !!(await r.inspect("/root/LevelRoot/Mechanisms/MiddleWall", ["is_open"])).is_open,
    bottom: !!(await r.inspect("/root/LevelRoot/Mechanisms/LowerWall", ["is_open"])).is_open,
  });

  // 1) P2 physically pushes the coop box onto the HOLD floor button at 900 ->
  //    the ceiling bridge rises to 128..152, so the top lane only fits 152..240.
  //    The crate must travel 680 -> 900 by sustained push input; the run fails
  //    loudly if the button never goes on, so a flyover cannot hide a broken push.
  const floorOn = async () => !!(await r.inspect("/root/LevelRoot/Mechanisms/ButtonFloor", ["is_on"])).is_on;
  const boxStart = +(await boxX()).toFixed(1);
  // Closed loop: the coast after a release varies from ~10px to ~170px with the
  // speed the shove built up, so a fixed push length cannot land on the 864..936
  // plate. P2 shoves in short bursts (a sustained shove carries the crate at the
  // player's ~420px/s and it coasts off the HOLD plate) and, if the crate runs
  // past the plate, hops over it (a 40px crate is well under the jump) and shoves
  // it back from the right - the push is symmetric, so this is ordinary play, not
  // a teleport.
  const taps = [];
  let side = "left"; // which side of the crate P2 is standing on
  let prevX = boxStart;
  for (let i = 0; i < 40; i += 1) {
    const x = +(await boxX()).toFixed(1);
    taps.push([x, side]);
    if (x >= 866 && x <= 934) break;
    const need = x > 934 ? "right" : "left";
    if (side !== need) {
      await r.jumpTo(2, need === "right" ? Math.min(x + 95, 1320) : Math.max(x - 95, 200), { settleFrames: 55 });
      side = need;
      prevX = x;
      continue;
    }
    // State-driven shove: a jammed crate (measured stall at x=748.1, where the
    // ground spike at 768 catches its front edge) only moves under a long hard
    // shove, while a crate already rolling must merely be nudged - a sustained
    // shove carries it at the player's 420px/s and it coasts 150px+ off the plate.
    const jammed = Math.abs(x - prevX) < 1.5;
    const shove = jammed ? 22 : x >= 820 ? 6 : 12;
    const settle = jammed ? 2 : x >= 820 ? 22 : 8;
    const key = need === "right" ? "p2_left" : "p2_right";
    await r.press(key);
    await r.frames(shove);
    await r.release(key);
    await r.frames(settle);
    prevX = x;
  }
  await r.frames(50);
  // Step P2 clear of the plate so only the crate can be holding the HOLD button
  // down - otherwise is_on could just mean the pusher is standing on it.
  await r.walk(2, 796, { tol: 8, timeoutFrames: 300 });
  await r.frames(40);
  const boxEnd = +(await boxX()).toFixed(1);
  r.note("floor_button", { box_start: boxStart, box_end: boxEnd, is_on: await floorOn(), taps, p2: await r.player(2) });
  if (!(await floorOn())) throw new Error(`CoopBox failed to press the floor button (box x=${boxEnd})`);
  if (boxEnd < 858 || boxEnd > 942) throw new Error(`CoopBox is not resting on the HOLD button (box x=${boxEnd})`);

  // 2) P1 inverts at 280, rises under the slab, walks through the one-way gap
  //    (384..432) to the ceiling and takes the UFO portal at 400.
  await r.walk(1, 288, { timeoutFrames: 400 });
  await r.frames(90);
  await r.walk(1, 420, { timeoutFrames: 300 });
  await r.frames(130);
  r.note("p1_ufo", await r.player(1));

  // 3) Stop clear of the ceiling laser (kill edge 708 - 22 = 686), wait for the
  //    dark phase, then fly the top lane at y~200: under the raised bridge
  //    (152) and the ceiling spike (126), above the slab (240).
  await r.walk(1, 620, { sampleEvery: 2, timeoutFrames: 400 });
  if (!(await r.waitCycle(LASER_TOP))) throw new Error("ceiling laser never switched off");
  r.note("laser_off_p1");
  // Fly the 152..240 lane (bridge raised) only until past the ceiling spike at
  // 960..1056; climbing to the ceiling before that runs into it (measured death at
  // x=939, y=118). The centre is held in 178..214 by closed-loop taps - a
  // fixed-duration hop stalled at x=687 and then drifted into the spike.
  await r.flyLane(1, 1115, { yLow: 178, yHigh: 214, timeoutFrames: 1200 });
  await r.frames(70);
  r.note("p1_ceiling_again", await r.player(1));

  // 4) P2 walks to the lower sync button; both stand clear, then enter together.
  // P1 stays hovering: a walk with stall-jump while inverted drops the UFO form and
  // it falls to the floor, where the ceiling sync button cannot be reached.
  await r.walkRetry(2, 1210, { timeoutFrames: 900 });
  await r.frames(20);
  r.note("sync_standby", { p1: await r.player(1), p2: await r.player(2) });
  // SIMULTANEOUS buttons at 1250 (plate ~1214..1286). P1 walks the ceiling onto the
  // top one; the bottom one is a raised pad whose side face stops a walking P2 at
  // x~1205, so P2 hops onto it as P1 arrives. The pair window is 0.5s, so the same
  // co-timed press is repeated instead of widening anything.
  let g = { top: false, bottom: false };
  for (let attempt = 0; attempt < 4 && !(g.top && g.bottom); attempt += 1) {
    await r.press("p1_right");
    await r.tap("p2_jump");
    await r.press("p2_right");
    await r.frames(26);
    await r.release("p2_right");
    await r.release("p1_right");
    await r.frames(35);
    g = await gates();
    r.note("sync_attempt", { attempt, gates: g, p1: await r.player(1), p2: await r.player(2) });
    if (!(g.top && g.bottom)) {
      // Re-arm both off their plates without a jump (a jump while inverted drops
      // the UFO form and P1 falls off the ceiling lane).
      await r.press("p1_left");
      await r.press("p2_left");
      await r.frames(10);
      await r.release("p1_left");
      await r.release("p2_left");
      await r.frames(25);
    }
  }
  r.note("sync_result", g);
  if (!g.top || !g.bottom) throw new Error(`sync buttons did not open both gates: ${JSON.stringify(g)}`);

  // 5) P1 back to normal gravity at the ceiling portal, then the cube portal.
  await r.walk(1, 1500, { timeoutFrames: 700 });
  await r.frames(160);
  r.note("p1_back_normal", await r.player(1));
  await r.walkRetry(1, 1600, { timeoutFrames: 400 });
  // 6) P2 takes DASH and dashes through the breakable wall at 1824..1872.
  await r.walkRetry(2, 1700, { timeoutFrames: 700 });
  await r.frames(25);
  await r.walk(2, 1806, { tol: 8, timeoutFrames: 300 });
  await r.press("p2_action");
  await r.frames(4);
  await r.release("p2_action");
  await r.frames(45);
  r.note("after_dash", await r.player(2));
  await r.walkRetry(2, 2000, { timeoutFrames: 500 });
  await r.walkRetry(1, 2000, { timeoutFrames: 500 });
  await r.walkRetry(2, 2180, { timeoutFrames: 500 });
  await r.walkRetry(1, 2180, { timeoutFrames: 500 });
  await r.frames(120);
}

// ---------------------------------------------------------------------------

async function runLevel(server, num) {
  const spec = LEVELS[num];
  const session = `gdx-play-${num}`;
  const r = new Run(server, num, session);
  r.shotEvery = Number(arg("--shots", "0")) || 0;
  const watchdog = setTimeout(() => {
    console.error(`WATCHDOG level ${num} stuck after 300s`);
    process.exit(4);
  }, 300000);
  mkdirSync(RUNS_DIR, { recursive: true });
  mkdirSync(SHOTS_DIR, { recursive: true });
  const started = Date.now();
  let error = null;
  try {
    // run_project takes the session inside `options` (no top-level session arg).
    await r.callRaw("run_project", {
      projectPath: REPO,
      scene: spec.scene,
      engineArgs: ["--resolution", RESOLUTION],
      // A real-time recording captures the real window, so it cannot run
      // behind the server's hidden desktop: show the window while recording.
      options: { quiet: !REC_DIR, session },
    }, 180000);
    const ready = await r.waitReady(1);
    if (ready == null) {
      const dbg = await r.call("inspect_node", { node: "/root/LevelRoot", properties: ["name"] });
      throw new Error(`game state unreadable after run_project (properties=${JSON.stringify(dbg?.properties ?? null)})`);
    }
    r.note("spawn", { p1: ready, p2: await r.player(2) });
    if (REC_DIR) {
      const clip = `${REC_DIR}/level_0${num}.mp4`;
      const mark = await r.callRaw(
        "record_mark",
        { mark: "start", options: { fps: 30, maxSeconds: 600, path: clip, overwrite: true } },
        60000
      );
      r.note("record_start", { clip, result: String(mark?.text ?? "").slice(0, 300) });
    }
    await spec.play(r);
    await r.frames(90);
    const done = await r.gateDone();
    const p1 = await r.player(1);
    const p2 = await r.player(2);
    const attempts = await r.attempts();
    const errs = await r.errors();
    await r.shot(`level_0${num}_end`);
    const passed = done;
    const report = {
      level: num,
      scene: spec.scene,
      passed,
      gateDone: done,
      p1,
      p2,
      attempts,
      errors: errs,
      seconds: +((Date.now() - started) / 1000).toFixed(1),
      steps: r.steps,
    };
    writeFileSync(join(RUNS_DIR, `level_0${num}.json`), JSON.stringify(report, null, 2));
    console.log(`LEVEL ${num}: ${passed ? "PASSED" : "NOT COMPLETED"} gateDone=${done} attempts=${attempts} p1=${p1.x.toFixed(0)},${p1.y.toFixed(0)}(${p1.form}) p2=${p2.x.toFixed(0)},${p2.y.toFixed(0)}(${p2.form}) errors=${errs.length}`);
    return passed;
  } catch (e) {
    error = String(e.message);
    console.log(`LEVEL ${num}: ERROR ${error}`);
    try {
      const p1 = await r.player(1);
      const p2 = await r.player(2);
      writeFileSync(
        join(RUNS_DIR, `level_0${num}.json`),
        JSON.stringify({ level: num, scene: spec.scene, passed: false, error, p1, p2, steps: r.steps }, null, 2)
      );
    } catch {}
    return false;
  } finally {
    clearTimeout(watchdog);
    // Stop the recorder BEFORE the project goes away, so the clip is finalized.
    if (REC_DIR) {
      try {
        const stopped = await r.callRaw("record_mark", { mark: "stop" }, 180000);
        console.log(`RECORD level ${num}: ${String(stopped?.text ?? "").slice(0, 500)}`);
      } catch (err) {
        console.error(`RECORD level ${num} stop failed: ${err.message}`);
      }
    }
    try {
      await r.call("stop_project", {}, 60000);
    } catch {}
  }
}

const server = startServer({ quietStderr: true });
let ok = true;
try {
  await server.initialize();
  const which = arg("--level", null);
  const nums = which ? [Number(which)] : [1, 2, 3, 4, 5, 6];
  for (const n of nums) {
    const passed = await runLevel(server, n);
    ok = ok && passed;
  }
} catch (err) {
  console.error("RUNNER ERROR:", err.message);
  console.error(server.stderr().slice(-3000));
  ok = false;
} finally {
  server.stop();
  setTimeout(() => process.exit(ok ? 0 : 1), 1000);
}
