extends CanvasLayer

signal chosen(index: int)

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const ItemIconScript := preload("res://scripts/item_icon.gd")
const ButtonCursor := preload("res://scripts/ui/button_cursor.gd")

@onready var _buttons: Array[Button] = [$Root/Choice0, $Root/Choice1, $Root/Choice2]

# The dark cover thins out over this long (real seconds), so the enemies behind it do not pop into view.
const CURTAIN_TIME := 0.2

var cursor: ButtonCursor
# A layer of its own: the menu itself goes at once and lets input through.
var _curtain := CanvasLayer.new()
var _curtain_rect := ColorRect.new()
var _curtain_tween: Tween


func _ready() -> void:
	for i in _buttons.size():
		_buttons[i].pressed.connect(chosen.emit.bind(i))
	cursor = ButtonCursor.new([[[_buttons[0]], [_buttons[1]], [_buttons[2]]]], _buttons[0])
	_curtain.layer = layer
	_curtain.visible = false
	add_child(_curtain)
	_curtain_rect.color = $Root/Overlay.color
	_curtain_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.add_child(_curtain_rect)


func close() -> void:
	visible = false
	_lift_curtain()
	_curtain.visible = true
	_curtain_rect.modulate.a = 1.0
	_curtain_tween = create_tween().set_ignore_time_scale(true)
	_curtain_tween.tween_property(_curtain_rect, "modulate:a", 0.0, CURTAIN_TIME)
	_curtain_tween.tween_callback(_lift_curtain)


func _lift_curtain() -> void:
	if _curtain_tween != null:
		_curtain_tween.kill()
	_curtain.visible = false


# choices are "weapon:<id>" / "passive:<id>"; level_of returns the owned stage of a choice.
func show_choices(choices: Array[String], level_of: Callable) -> void:
	cursor.close()
	for i in _buttons.size():
		var button := _buttons[i]
		button.visible = i < choices.size()
		if not button.visible:
			continue
		var icon = button.get_node("Icon")
		var heading: Label = button.get_node("Heading")
		var detail: Label = button.get_node("Detail")
		var id := choices[i]
		var parts := id.split(":")
		var is_weapon := parts[0] == "weapon"
		var data: Dictionary = Balance.WEAPONS[parts[1]] if is_weapon else Balance.PASSIVES[parts[1]]
		var stage: int = level_of.call(id)
		icon.configure(parts[1], is_weapon, stage + 1, true)
		_tint_card(button, ItemIconScript.COLORS.get(parts[1], Color(0.35, 0.95, 1)))
		if is_weapon and stage == Balance.MAX_STAGE:
			heading.text = tr("★ %s  スペシャル：%s") % [tr(data["name"]), tr(data["special"])]
			detail.text = tr(data["special_desc"])
			heading.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		elif is_weapon and stage + 1 == Balance.MILESTONE_STAGE:
			heading.text = tr("◆ %s  強化：%s") % [tr(data["name"]), tr(data["milestone"])]
			detail.text = tr(data["milestone_desc"])
			heading.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
		elif stage == 0:
			heading.text = "%s   NEW" % tr(data["name"])
			detail.text = tr(data["desc"]) if is_weapon else stats_detail(data, 0, 1)
			heading.add_theme_color_override("font_color", Palette.GEM)
		else:
			heading.text = tr(data["name"])
			# Weapon stat arrays start at Lv1, passive arrays at stage 0.
			var offset := 1 if is_weapon else 0
			detail.text = stats_detail(data, stage - offset, stage + 1 - offset)
			heading.add_theme_color_override("font_color", Color(0.96, 0.97, 0.98))
	_lift_curtain()
	cursor.open()
	visible = true


# Edges each card in its item's colour, with a thick left edge like a tab, so the three choices read apart at a glance.
func _tint_card(button: Button, color: Color) -> void:
	for state in ["normal", "hover", "focus", "pressed"]:
		var base := button.get_theme_stylebox(state, "Button")
		if not (base is StyleBoxFlat):
			continue
		var style := (base as StyleBoxFlat).duplicate() as StyleBoxFlat
		var strong: bool = state != "normal"
		style.border_color = Color(color, 1.0 if strong else 0.55)
		style.border_width_left = 6
		if strong:
			style.shadow_color = Color(color, 0.35)
			style.shadow_size = 10
		button.add_theme_stylebox_override(state, style)


# Names only the stats that change between the two indices.
static func stats_detail(data: Dictionary, before_index: int, after_index: int) -> String:
	var parts: Array[String] = []
	for entry: Array in data["stats"]:
		var values: Array = data[entry[0]]
		if values[before_index] != values[after_index]:
			parts.append(str(TranslationServer.translate(entry[1])))
	return str(TranslationServer.translate("・")).join(parts)
