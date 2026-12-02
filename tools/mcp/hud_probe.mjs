// HUD fit probe: runs level_02 at a given window resolution and measures the
// HUD card columns against the card frame (the frame paints 36px per edge), so
// a resolution can be checked instead of eyeballed.
//
// Usage: node tools/mcp/hud_probe.mjs --resolution 1280x720 [--scene res://levels/level_02.tscn]
// Output: JSON { resolution, viewport, insets, labels, fits } + .tmp/mcp/runs/hud_<WxH>.png

import { startServer, REPO } from "./godot_mcp_client.mjs";

const arg = (flag, dflt) => {
  const i = process.argv.indexOf(flag);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : dflt;
};

const resolution = arg("--resolution", "960x540");
const scene = arg("--scene", "res://levels/level_02.tscn");
const session = `gdx-hud-${resolution}`;
const server = startServer({ quietStderr: true });

// Runs inside the game: returns rects, real text widths and the derived insets.
const PROBE = `extends RefCounted

func _info(l: Label) -> Dictionary:
	var f: Font = l.get_theme_font("font")
	var fs: int = l.get_theme_font_size("font_size")
	var rect: Rect2 = l.get_global_rect()
	var size: Vector2 = f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	return {"text": l.text, "rect": rect, "text_width": size.x, "fits": size.x <= rect.size.x}

func execute(tree: SceneTree) -> Variant:
	var hud: Control = tree.current_scene.get_node("LevelHUD/HUD")
	var out: Dictionary = {"viewport": tree.root.size, "hud": hud.get_global_rect()}
	var panels := {}
	var labels := {}
	for p in ["PanelLeft", "PanelRight"]:
		panels[p] = (hud.get_node(p) as Control).get_global_rect()
	for p in ["TopLeft/LevelLabel", "TopLeft/AttemptLabel", "TopRight/TimeLabel", "TopRight/FormsLabel"]:
		var l: Label = hud.get_node(p) as Label
		labels[p] = _info(l)
		if l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			labels[p]["overrun"] = l.text_overrun_behavior
	out["panels"] = panels
	out["labels"] = labels
	out["insets"] = {
		"left": (hud.get_node("TopLeft") as Control).get_global_rect().position.x - panels["PanelLeft"].position.x,
		"right": panels["PanelRight"].end.x - labels["TopRight/FormsLabel"].rect.end.x,
		"right_time": panels["PanelRight"].end.x - labels["TopRight/TimeLabel"].rect.end.x,
	}
	return out
`;

try {
  await server.initialize();
  const launched = await server.callTool(
    "run_project",
    {
      projectPath: REPO,
      scene,
      engineArgs: ["--resolution", resolution],
      options: { quiet: true, session },
    },
    180000
  );
  const pid = launched.data?.processId ?? "?";
  const frames = (n) => server.callTool("wait_for", { condition: { frames: n }, session }, 60000);
  const read = async (tool, args) => (await server.callTool(tool, { ...args, session }, 60000)).data;

  let ready = false;
  for (let i = 0; i < 40 && !ready; i += 1) {
    await frames(10);
    const p = await read("inspect_node", { node: "/root/LevelRoot/Players/PlayerP1", properties: ["global_position"] });
    ready = (p?.properties?.global_position?.x ?? 0) !== 0;
  }
  if (!ready) throw new Error("game never became readable");

  const probe = await read("run_script", { script: PROBE });
  const shotPath = `.tmp/mcp/runs/hud_${resolution}.png`;
  const shot = await read("take_screenshot", { path: shotPath, responseMode: "path_only", options: { overwrite: true } });
  const errors = (await read("get_errors", {})).errors ?? [];

  const v = probe.value;
  const labels = Object.values(v.labels);
  const fits = v.insets.left >= 40 && v.insets.right >= 40 && v.insets.right_time >= 40 && labels.every((l) => l.fits);
  console.log(
    JSON.stringify(
      {
        pid,
        resolution,
        viewport: v.viewport,
        hud: v.hud,
        insets: v.insets,
        labels: v.labels,
        widestText: Math.max(...labels.map((l) => +l.text_width.toFixed(1))),
        fits,
        screenshot: shotPath,
        errors,
      },
      null,
      2
    )
  );
  if (!fits) process.exitCode = 1;
} catch (err) {
  console.error("PROBE ERROR:", err.message);
  process.exitCode = 2;
} finally {
  try {
    await server.callTool("stop_project", { session }, 60000);
  } catch {}
  server.stop();
  setTimeout(() => process.exit(process.exitCode ?? 0), 800);
}
