extends Control

const META := "res://src/scenes/ui/meta_map.tscn"

const PACKS := [
	{"title": "Gold 50", "gold": 50, "gems": 0},
	{"title": "Gold 200", "gold": 200, "gems": 0},
	{"title": "Gold 1000", "gold": 1000, "gems": 0},
	{"title": "Gems 10", "gold": 0, "gems": 10},
	{"title": "Gems 50", "gold": 0, "gems": 50},
	{"title": "Gems 100", "gold": 0, "gems": 100},
]

@onready var list: VBoxContainer = $Safe/Scroll/List
@onready var frame: CanvasLayer = $UIFrame


func _ready() -> void:
	frame.back_pressed.connect(func(): get_tree().change_scene_to_file(META))
	for pack in PACKS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 80)
		b.add_theme_font_size_override("font_size", 42)
		b.text = "%s  (cheat)" % pack["title"]
		var gold_amt: int = int(pack.get("gold", 0))
		var gems_amt: int = int(pack.get("gems", 0))
		b.pressed.connect(func():
			if gold_amt > 0:
				ProgressData.add_gold(gold_amt)
				print("Shop cheat +", gold_amt, " gold=", ProgressData.gold)
			if gems_amt > 0:
				ProgressData.add_gems(gems_amt)
				print("Shop cheat +", gems_amt, " gems=", ProgressData.gems)
		)
		list.add_child(b)
