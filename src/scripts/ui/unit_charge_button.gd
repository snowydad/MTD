class_name UnitChargeButton
extends Button

## Кнопка-заряд: серая подложка + цветной прогресс снизу вверх.
## Цифра: серая = ещё копится, белая = можно жать.

@onready var bar: TextureProgressBar = $Bar
@onready var cost_label: Label = $CostLabel
@onready var btn_archer_icon: Sprite2D = $BtnArcherIcon


func _ready() -> void:
	## Без стандартной отрисовки кнопки — только наши текстуры.
	var empty := StyleBoxEmpty.new()
	add_theme_stylebox_override("normal", empty)
	add_theme_stylebox_override("pressed", empty)
	add_theme_stylebox_override("hover", empty)
	add_theme_stylebox_override("disabled", empty)
	add_theme_stylebox_override("focus", empty)
	text = ""
	clip_text = true
	if bar:
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.fill_mode = TextureProgressBar.FILL_BOTTOM_TO_TOP
	if cost_label:
		cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_charge_state(filled: float, cost: int) -> void:
	var c := maxi(cost, 1)
	var ready := filled >= float(c)
	if bar != null:
		bar.max_value = float(c)
		bar.value = clampf(filled, 0.0, float(c))
	if cost_label != null:
		cost_label.text = str(c)
		var col := Color(1, 1, 1, 1) if ready else Color(0.55, 0.55, 0.55, 1)
		cost_label.add_theme_color_override("font_color", col)
	if btn_archer_icon != null and btn_archer_icon.material is ShaderMaterial:
		btn_archer_icon.material.set_shader_parameter("grayscale", 0.0 if ready else 1.0)
	disabled = not ready
