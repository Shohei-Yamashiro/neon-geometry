extends CanvasLayer

signal resume_requested
signal library_requested
signal title_requested

const Balance := preload("res://scripts/balance.gd")

# Play-testing only: shows and switches the toughness preset (keys 1-3). Remove before release.
var _tuning: Label


func _ready() -> void:
	$Root/Resume.pressed.connect(resume_requested.emit)
	$Root/Library.pressed.connect(library_requested.emit)
	$Root/ToTitle.pressed.connect(title_requested.emit)
	_tuning = Label.new()
	_tuning.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_tuning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tuning.position = Vector2(240.0, 600.0)
	_tuning.size = Vector2(800.0, 60.0)
	_tuning.add_theme_font_size_override("font_size", 18)
	_tuning.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	_tuning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Root.add_child(_tuning)
	refresh_tuning()


func refresh_tuning() -> void:
	_tuning.text = tr("【確認用】道中の強さ：%s\n1・2・3 キーで切り替え（1 きびしめ／2 中間／3 やさしめ）。次の敵から効きます") % tr(Balance.TOUGH_PRESET_NAMES[Balance.tough_preset])
