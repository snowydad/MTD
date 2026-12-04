class_name UnitChargeButton
extends Button

## Кнопка-заряд: серая подложка + цветной прогресс снизу вверх.
## Цифра: серая = ещё копится, белая = можно жать.
## Иконка: ч/б шейдер пока не готов, цветная когда charge >= cost.

@onready var bar: TextureProgressBar = $Bar
@onready var cost_label: Label = $CostLabel
## Icon или legacy BtnArcherIcon
@onready var unit_icon: CanvasItem = _resolve_icon()
@onready var btn_glow: Sprite2D = $BtnGlow


func _resolve_icon() -> CanvasItem:
	var n := get_node_or_null("Icon")
	if n is CanvasItem:
		return n as CanvasItem
	n = get_node_or_null("BtnArcherIcon")
	if n is CanvasItem:
		return n as CanvasItem
	return null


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
	if unit_icon == null:
		unit_icon = _resolve_icon()
	if bar:
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.fill_mode = TextureProgressBar.FILL_BOTTOM_TO_TOP
	if cost_label:
		cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_charge_state(filled: float, cost: int, bar_max: int = -1) -> void:
	## filled — общий charge; cost — цена этого юнита.
	## Бар и доступность: заполненность относительно cost (кнопка готова ⇔ бар полный).
	## bar_max оставлен для совместимости вызова, на шкалу кнопки не влияет.
	var c := maxi(cost, 1)
	var cur := int(floor(filled + 1e-6))
	var ready := filled + 1e-6 >= float(c)
	if bar != null:
		bar.max_value = float(c)
		bar.value = clampf(filled, 0.0, float(c))
	if cost_label != null:
		cost_label.text = "%d/%d" % [cur, c]
		var col := Color(1, 1, 1, 1) if ready else Color(0.55, 0.55, 0.55, 1)
		cost_label.add_theme_color_override("font_color", col)
	if unit_icon != null and unit_icon.material is ShaderMaterial:
		(unit_icon.material as ShaderMaterial).set_shader_parameter("grayscale", 0.0 if ready else 1.0)
	if btn_glow != null:
		btn_glow.visible = ready
	disabled = not ready
