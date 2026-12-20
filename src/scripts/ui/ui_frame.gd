extends CanvasLayer

signal back_pressed

@onready var btn_back: Button = $Root/TopBar/BtnBack
@onready var gold_label: Label = $Root/TopBar/GoldLabel

var gems_label: Label
var gold_icon: TextureRect
var gems_icon: TextureRect


func _ready() -> void:
	if btn_back:
		btn_back.pressed.connect(func(): back_pressed.emit())
	_ensure_currency_nodes()
	_refresh_gold()
	_refresh_gems()
	if ProgressData:
		ProgressData.gold_changed.connect(_on_gold)
		if ProgressData.has_signal("gems_changed"):
			ProgressData.gems_changed.connect(_on_gems)


func _ensure_currency_nodes() -> void:
	var top: HBoxContainer = $Root/TopBar as HBoxContainer
	if top == null:
		return

	gold_icon = top.get_node_or_null("GoldIcon") as TextureRect
	gems_icon = top.get_node_or_null("GemsIcon") as TextureRect
	gems_label = top.get_node_or_null("GemsLabel") as Label

	if gold_icon == null and gold_label:
		gold_icon = TextureRect.new()
		gold_icon.name = "GoldIcon"
		gold_icon.custom_minimum_size = Vector2(40, 40)
		gold_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		gold_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		gold_icon.texture = load("res://assets/sprites/ui/gold.png") as Texture2D
		top.add_child(gold_icon)
		top.move_child(gold_icon, gold_label.get_index())

	if gems_icon == null:
		gems_icon = TextureRect.new()
		gems_icon.name = "GemsIcon"
		gems_icon.custom_minimum_size = Vector2(40, 40)
		gems_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		gems_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		gems_icon.texture = load("res://assets/sprites/ui/gem.png") as Texture2D
		top.add_child(gems_icon)

	if gems_label == null:
		gems_label = Label.new()
		gems_label.name = "GemsLabel"
		gems_label.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0, 1))
		gems_label.add_theme_font_size_override("font_size", 42)
		gems_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		gems_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		gems_label.text = "0"
		top.add_child(gems_label)

	if gold_label:
		gold_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _on_gold(v: int) -> void:
	if gold_label:
		gold_label.text = str(v)


func _on_gems(v: int) -> void:
	if gems_label:
		gems_label.text = str(v)


func _refresh_gold() -> void:
	if gold_label and ProgressData:
		gold_label.text = str(ProgressData.gold)


func _refresh_gems() -> void:
	if gems_label and ProgressData:
		gems_label.text = str(ProgressData.gems)


func set_back_visible(v: bool) -> void:
	if btn_back:
		btn_back.visible = v
