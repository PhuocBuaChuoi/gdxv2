// Live diagnosis for level 6: why does CoopBox stop near x≈750?
// Real input only (simulate_action), state read with inspect_node + run_script.
import { startServer, REPO } from "./godot_mcp_client.mjs";

const session = "gdx-probe-l6";
const server = startServer({ quietStderr: true });

const call = async (name, args = {}, timeoutMs = 60000) =>
  (await server.callTool(name, { ...args, session }, timeoutMs)).data;
const raw = async (name, args = {}, timeoutMs = 60000) =>
  (await server.callTool(name, args, timeoutMs)).data;

const playerX = async (id) =>
  (await call("inspect_node", {
    node: `/root/LevelRoot/Players/PlayerP${id}`,
    properties: ["global_position", "velocity"],
  })).properties.global_position.x;

const crateX = async () =>
  (await call("inspect_node", {
    node: "/root/LevelRoot/Mechanisms/CoopBox",
    properties: ["global_position"],
  })).properties.global_position.x;

const frames = (n) => call("wait_for", { condition: { frames: n } });

const PROBE = `extends RefCounted

func execute(tree: SceneTree) -> Variant:
	var crate: Node2D = tree.root.get_node_or_null("LevelRoot/Mechanisms/CoopBox")
	if crate == null:
		return {"error": "crate not found"}
	var space: PhysicsDirectSpaceState2D = crate.get_world_2d().direct_space_state
	var out := {}
	out["crate"] = {
		"pos": crate.global_position,
		"rot": crate.rotation,
		"vel": crate.linear_velocity,
		"force": crate.constant_force,
		"sleeping": crate.sleeping,
		"can_sleep": crate.can_sleep,
		"lock_rotation": crate.lock_rotation,
		"gravity_scale": crate.gravity_scale,
		"mask": crate.collision_mask,
	}
	var shape := RectangleShape2D.new()
	shape.size = Vector2(38, 38)
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.collision_mask = 0xFFFFFFFF
	var probes := []
	for dx in [0, 8, 16, 24, 34, 50, 70]:
		q.transform = Transform2D(0.0, crate.global_position + Vector2(dx, 0))
		var hits: Array = space.intersect_shape(q, 12)
		var names: Array = []
		for h in hits:
			var c: Object = h.get("collider")
			if c == null:
				continue
			var path: String = str(c.get_path()) if c is Node else str(c)
			var cls: String = str(c.get_class())
			var layer: int = -1
			if c is CollisionObject2D:
				layer = (c as CollisionObject2D).collision_layer
			names.append("%s|%s|layer=%d" % [path, cls, layer])
		probes.append({"dx": dx, "hits": names})
	out["probes"] = probes
	var tl: Node = tree.root.get_node_or_null("LevelRoot/TerrainLayer")
	if tl != null:
		var layer2d: Node2D = tl as Node2D
		var cell: Vector2i = layer2d.local_to_map(layer2d.to_local(crate.global_position + Vector2(20, 0)))
		out["terrain_cell"] = {"cell": cell, "source": tl.get_cell_source_id(cell), "atlas": tl.get_cell_atlas_coords(cell)}
	var floor_shape := PhysicsShapeQueryParameters2D.new()
	var fs := RectangleShape2D.new()
	fs.size = Vector2(4, 8)
	floor_shape.shape = fs
	floor_shape.collide_with_areas = false
	floor_shape.collide_with_bodies = true
	floor_shape.collision_mask = 1
	floor_shape.transform = Transform2D(0.0, crate.global_position + Vector2(20, 26))
	var fhits: Array = space.intersect_shape(floor_shape, 4)
	var fnames: Array = []
	for h in fhits:
		var c: Object = h.get("collider")
		fnames.append(str(c.get_path()) if c is Node else str(c))
	out["under_right_edge"] = fnames
	return out
`;

try {
  await server.initialize();
  await raw("run_project", {
    projectPath: REPO,
    scene: "res://levels/level_06.tscn",
    engineArgs: ["--resolution", "960x540"],
    options: { quiet: true, session },
  }, 180000);
  await frames(60);
  console.log("spawn p2.x =", await playerX(2));

  // Walk P2 to the crate with real input, then push it to the jam.
  await call("simulate_action", { action: "p2_right", options: { mode: "press" } });
  for (let i = 0; i < 40 && (await playerX(2)) < 632; i += 1) await frames(6);
  console.log("before push p2.x =", await playerX(2), "crate.x =", await crateX());
  const trail = [];
  for (let i = 0; i < 30; i += 1) {
    await frames(10);
    trail.push([+(await playerX(2)).toFixed(1), +(await crateX()).toFixed(1)]);
  }
  await call("simulate_action", { action: "p2_right", options: { mode: "release" } });
  await frames(10);
  console.log("push trail:", JSON.stringify(trail));

  const res = await server.callTool("run_script", { script: PROBE, session }, 30000);
  console.log("PROBE raw:", JSON.stringify(res.raw).slice(0, 3000));
  console.log("PROBE text:", (res.text || "").slice(0, 3000));
  console.log("PROBE data:", JSON.stringify(res.data, null, 1).slice(0, 4000));
} catch (err) {
  console.error("PROBE ERROR:", err.message);
  console.error(server.stderr().slice(-2000));
} finally {
  try {
    await raw("stop_project", {}, 30000);
  } catch {}
  server.stop();
  setTimeout(() => process.exit(0), 1000);
}
