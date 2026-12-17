extends "res://scripts/WatchWorld.gd"
## Present existing location events without altering discovery, saves, or travel.
const DiscoveryBanner = preload("res://scripts/VeiraDiscoveryBanner.gd")
var discovery_banner: Control

func notice(text: String, duration: float = 4.0) -> void:
	const KIND_PREFIX := "Открыто: "
	if not text.begins_with(KIND_PREFIX) or not is_instance_valid(battle) or not is_instance_valid(battle.hud):
		super.notice(text, duration)
		return
	var lines := text.trim_prefix(KIND_PREFIX).split("\n", false, 1)
	if lines.is_empty() or lines[0].strip_edges().is_empty():
		super.notice(text, duration)
		return
	if not is_instance_valid(discovery_banner):
		discovery_banner = DiscoveryBanner.new()
		discovery_banner.setup(land, battle)
	var site: Dictionary = {}
	if is_instance_valid(land.frontier):
		for candidate: Dictionary in land.frontier.sites:
			if candidate.title == lines[0]:
				site = candidate
				break
	discovery_banner.announce(lines[0], lines[1] if lines.size() > 1 else "", site, duration)

# Attach the optional LAN launcher outside the campaign. No network socket is
# created by booting the game; both host and guest explicitly opt in.
func _ready() -> void:
	super._ready()
	_veira_attach_lan.call_deferred()

func _veira_attach_lan() -> void:
	if not is_inside_tree() or get_tree().current_scene != land:
		return
	if get_tree().root.get_node_or_null("VeiraLAN") != null:
		return
	var room = preload("res://scripts/VeiraLan.gd").new()
	room.name = "VeiraLAN"
	room.solo = land
	get_tree().root.add_child(room)
	tree_exiting.connect(room.queue_free, CONNECT_ONE_SHOT)
