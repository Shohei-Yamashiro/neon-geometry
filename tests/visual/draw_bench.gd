extends SceneTree
func _initialize() -> void:
	var node := Node2D.new()
	node.set_script(load("res://tests/visual/draw_bench_node.gd"))
	root.add_child(node)
