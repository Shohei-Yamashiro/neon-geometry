extends CanvasLayer

signal resume_requested
signal library_requested
signal title_requested

const ButtonCursor := preload("res://scripts/ui/button_cursor.gd")

var cursor: ButtonCursor


func _ready() -> void:
	$Root/Resume.pressed.connect(resume_requested.emit)
	$Root/Library.pressed.connect(library_requested.emit)
	$Root/ToTitle.pressed.connect(title_requested.emit)
	var settings = $Root/Settings
	var buttons: Array[Button] = [$Root/Resume, $Root/Library, $Root/ToTitle,
		settings.language_button, settings.bgm_button, settings.sfx_button]
	cursor = ButtonCursor.new(buttons)


func open() -> void:
	cursor.close()
	cursor.open()
	visible = true
