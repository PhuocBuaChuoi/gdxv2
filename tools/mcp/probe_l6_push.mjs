// Live diagnosis for the level 6 crate push: what does the player actually see at
// the stall? Real input only; state read with inspect_node + run_script.
import { startServer, REPO } from "./godot_mcp_client.mjs";

const session = "gdx-probe-push";
const server = startServer({ quietStderr: true });
const call = async (name, args = {}, t = 60000) => (await server.callTool(name, { ...args, session }, t)).data;
const raw = async (name, args = {}, t = 60000) => (await server.callTool(name, args, t)).data;
const frames = (n) => call("wait_for", { condition: { frames: n } });

const STATE = `extends RefCounted

func execute(tree: SceneTree) -> Variant:
	var p: Node2D = tree.root.get_node_or_null("LevelRoot/Players/PlayerP2")
	var box: Node2D = tree.root.get_node_or_null("LevelRoot/Mechanisms/CoopBox")
	if p == null or box == null:
		return {"error": "missing player/box"}
	var out := {}
	out["player"] = {
		"pos": p.global_position,
		"vel": p.velocity,
		"axis": p.get_move_axis() if p.has_method("get_move_axis") else null,
		"locked": p.control_locked if "control_locked" in p else null,
		"slides": p.get_slide_collision_count(),
		"on_floor": p.is_on_floor(),
	}
	var names: Array = []
	for i in range(p.get_slide_collision_count()):
		var c: Object = p.get_slide_collision(i).get_collider()
		names.append(str(c.get_path()) if c is Node else str(c))
	out["slide_colliders"] = names
	out["box"] = {
		"pos": box.global_position,
		"sleeping": box.sleeping,
		"can_sleep": box.can_sleep,
		"vel": box.linear_velocity,
		"force": box.constant_force,
		"layer": box.collision_layer,
		"mask": box.collision_mask,
	}
	var space: PhysicsDirectSpaceState2D = p.get_world_2d().direct_space_state
	var shape := RectangleShape2D.new()
	shape.size = Vector2(8.0, 36.0)
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.collision_mask = 1 << 7
	q.collide_with_areas = false
	q.collide_with_bodies = true
	var probes := []
	for dx in [22, 26, 30, 34, 40]:
		q.transform = Transform2D(0.0, p.global_position + Vector2(dx, 0))
		var hits: Array = space.intersect_shape(q, 4)
		var hn: Array = []
		for h in hits:
			var c: Object = h.get("collider")
			hn.append(str(c.get_path()) if c is Node else str(c))
		probes.append({"dx": dx, "hits": hn})
	out["probes"] = probes
	out["gap_to_box_edge"] = (box.global_position.x - 20.0) - (p.global_position.x + 22.0)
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
  await call("simulate_action", { action: "p2_right", options: { mode: "press" } });
  for (let i = 0; i < 30; i += 1) {
    await frames(10);
    const st = await call("inspect_node", { node: "/root/LevelRoot/Mechanisms/CoopBox", properties: ["global_position"] });
    if (i % 3 === 0) console.log("tick", i, "box.x =", +st.properties.global_position.x.toFixed(1));
  }
  console.log("still pressing; dumping state");
  const res = await server.callTool("run_script", { script: STATE, session }, 30000);
  console.log("STATE:", JSON.stringify(res.data?.value ?? res.text, null, 1));
  // second sample while still holding the key
  await frames(20);
  const res2 = await server.callTool("run_script", { script: STATE, session }, 30000);
  console.log("STATE2:", JSON.stringify(res2.data?.value ?? res2.text, null, 1));
  await call("simulate_action", { action: "p2_right", options: { mode: "release" } });
} catch (err) {
  console.error("PROBE ERROR:", err.message);
  console.error(server.stderr().slice(-1500));
} finally {
  try {
    await raw("stop_project", {}, 30000);
  } catch {}
  server.stop();
  setTimeout(() => process.exit(0), 1000);
}
