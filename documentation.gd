extends Control

const PAGES_ROOT := "res://_pages/"
const PAGES_INDEX := "res://_pages/index.json"
const RENDER_SCALE := 1.5 # keep in sync with addons/pdf_prerender/export_plugin.gd

var menu_open: bool = false
var pinned: bool = false
var prerendered := {} # relative pdf path -> page count, only in exported builds

@onready var DocumentTree = $Tree
@onready var Document = $Document

func _ready():
	$Document/ScrollContainer.resized.connect(fit_pages)
	DocumentTree.hide_root = true
	var root = DocumentTree.create_item()
	# Exported builds have no PDFium: the export plugin renders the PDFs to PNG pages instead.
	if FileAccess.file_exists(PAGES_INDEX):
		prerendered = JSON.parse_string(FileAccess.get_file_as_string(PAGES_INDEX))
		_add_from_index(root)
	else:
		_add_folder(root, "res://Documents")
	DocumentTree.item_edited.connect(_on_item_edited)
	
	get_viewport().size_changed.connect(func():
		await get_tree().process_frame
		fit_pages()
	)

func open(ignore_tree: bool = false):
	menu_open = true
	if not ignore_tree:
		var treeTween = create_tween()
		DocumentTree.position = Vector2(-DocumentTree.size.x, DocumentTree.position.y)
		DocumentTree.visible = true
		treeTween.tween_property(DocumentTree, "position", Vector2(0, DocumentTree.position.y), 0.15)
		treeTween.set_trans(Tween.TRANS_CUBIC)
		treeTween.set_ease(Tween.EASE_OUT)
	var DocumentTween = create_tween()
	Document.visible = true
	DocumentTween.tween_property(Document, "position", Vector2(0.0 if ignore_tree else DocumentTree.size.x, DocumentTree.position.y), 0.15)
	DocumentTween.set_trans(Tween.TRANS_CUBIC)
	DocumentTween.set_ease(Tween.EASE_OUT)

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

func _add_from_index(root: TreeItem):
	var folders := {}
	var keys = prerendered.keys()
	keys.sort()
	for rel in keys:
		var parent = root
		var dir := ""
		for part in rel.get_base_dir().split("/", false):
			dir = dir.path_join(part)
			if not folders.has(dir):
				var folder = DocumentTree.create_item(parent)
				folder.set_text(0, part)
				folder.set_selectable(0, false)
				folders[dir] = folder
			parent = folders[dir]
		var item = DocumentTree.create_item(parent)
		item.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		item.set_text(0, rel.get_file().get_basename())
		item.set_checked(0, false)
		item.set_editable(0, true)
		item.set_metadata(0, "res://Documents/" + rel)
		item.set_selectable(0, false)

func _load_pages(path: String) -> Array[Image]:
	var images: Array[Image] = []
	if not prerendered.is_empty():
		var rel = path.trim_prefix("res://Documents/")
		for i in int(prerendered.get(rel, 0)):
			var img = Image.new()
			img.load_png_from_buffer(FileAccess.get_file_as_bytes(PAGES_ROOT + rel + "/%03d.png" % i))
			images.append(img)
		return images
	var doc = load(path)
	for i in doc.get_page_count():
		images.append(doc.get_page(i).render_to_image(RENDER_SCALE))
	return images

func fit_pages():
	var w = $Document/ScrollContainer.size.x - $Document/ScrollContainer.get_v_scroll_bar().size.x
	for rect in $Document/ScrollContainer/VBoxContainer.get_children():
		rect.custom_minimum_size = Vector2(0, w * rect.get_meta("aspect"))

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
	for img in _load_pages(item.get_metadata(0)):
		var rect = TextureRect.new()
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture = ImageTexture.create_from_image(img)
		rect.set_meta("aspect", float(img.get_height()) / img.get_width())
		documetContainer.add_child(rect)
	fit_pages()
	$Document.visible = true

func _on_close_pressed() -> void:
	$Document.visible = false

func _on_pin_toggled(toggled_on: bool) -> void:
	pinned = toggled_on

func toggle_pin_document():
	pinned = not pinned
	Document.get_node("TopBar/MarginContainer/HBoxContainer/Pin").button_pressed = pinned
	if not pinned:
		close()
