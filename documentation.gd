extends Control

var menu_open: bool = true
var pinned: bool = false

@onready var DocumentTree = $Tree
@onready var Document = $Document

func _ready():
	DocumentTree.hide_root = true
	var root = DocumentTree.create_item()
	_add_folder(root, "res://Documents")
	DocumentTree.item_edited.connect(_on_item_edited)

func open():
	var treeTween = create_tween()
	menu_open = true
	DocumentTree.position = Vector2(-DocumentTree.size.x, DocumentTree.position.y)
	DocumentTree.visible = true
	Document.visible = true
	treeTween.tween_property(DocumentTree, "position", Vector2(0, DocumentTree.position.y), 0.15)
	treeTween.tween_property(Document, "position", Vector2(DocumentTree.size.x, DocumentTree.position.y), 0.15)
	treeTween.set_trans(Tween.TRANS_CUBIC)
	treeTween.set_ease(Tween.EASE_OUT)

func close():
	menu_open = false
	var DocumentTween = create_tween()
	DocumentTween.tween_property(Document, "position", Vector2(0.0 if pinned else -Document.size.x, Document.position.y), 0.15)
	DocumentTween.set_trans(Tween.TRANS_CUBIC)
	DocumentTween.set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(0.10).timeout
	var TreeTween = create_tween()
	TreeTween.tween_property(DocumentTree, "position", Vector2(-DocumentTree.size.x, DocumentTree.position.y), 0.15)
	TreeTween.set_trans(Tween.TRANS_CUBIC)
	TreeTween.set_ease(Tween.EASE_OUT)
	await TreeTween.finished
	DocumentTree.visible = false
	if not pinned:
		Document.visible = false

func _add_folder(parent: TreeItem, path: String):
	for dir in DirAccess.get_directories_at(path):
		var item = DocumentTree.create_item(parent)
		item.set_text(0, dir)
		item.set_selectable(0, false)
		_add_folder(item, path.path_join(dir))
	
	var seen = {}
	for file in DirAccess.get_files_at(path):
		# exported builds list "name.pdf.import" / "name.pdf.remap", so strip those
		file = file.trim_suffix(".import").trim_suffix(".remap")
		if file.get_extension().to_lower() != "pdf" or seen.has(file):
			continue
		seen[file] = true
		var item = DocumentTree.create_item(parent)
		item.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		item.set_text(0, file.get_basename())
		item.set_checked(0, false)
		item.set_editable(0, true)
		item.set_metadata(0, path.path_join(file))
		item.set_metadata(0, path.path_join(file))
		item.set_selectable(0, false)

func _on_item_edited():
	var item = DocumentTree.get_edited()
	var documetContainer = $Document/ScrollContainer/VBoxContainer
	for old in documetContainer.get_children():
		old.queue_free()
	if not item.is_checked(0):
		return
	for folder in DocumentTree.get_root().get_children():
		for checkbox in folder.get_children():
			if checkbox != item:
				checkbox.set_checked(0, false)
	var doc = load(item.get_metadata(0))
	for i in doc.get_page_count():
		var rect = TextureRect.new()
		rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var img = doc.get_page(i).render_to_image(1.5)
		rect.texture = ImageTexture.create_from_image(img)
		var w = $Document/ScrollContainer.size.x - $Document/ScrollContainer.get_v_scroll_bar().size.x
		rect.custom_minimum_size = Vector2(0, w * img.get_height() / img.get_width())
		documetContainer.add_child(rect)
	$Document.visible = true

func _on_close_pressed() -> void:
	$Document.visible = false

func _on_pin_toggled(toggled_on: bool) -> void:
	pinned = toggled_on
