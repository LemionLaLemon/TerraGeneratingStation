@tool
extends EditorExportPlugin

# Renders every PDF under res://Documents to PNG pages while exporting, adds them to the
# package under res://_pages/, and drops the PDFs themselves. documentation.gd reads the
# pages instead of PDFDocument when res://_pages/index.json exists, so exported builds
# do not need the PDFium extension (or its native libraries) at all.

const DOC_ROOT := "res://Documents"
const PAGES_ROOT := "res://_pages/"
const RENDER_SCALE := 1.5 # keep in sync with documentation.gd

func _get_name() -> String:
	return "PDFPrerender"

func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var index := {}
	for pdf in _find_pdfs(DOC_ROOT):
		var doc = load(pdf)
		if doc == null:
			push_error("PDFPrerender: could not load " + pdf)
			continue
		var rel := pdf.trim_prefix(DOC_ROOT + "/")
		var count: int = doc.get_page_count()
		for i in count:
			var img: Image = doc.get_page(i).render_to_image(RENDER_SCALE)
			add_file(PAGES_ROOT + rel + "/%03d.png" % i, img.save_png_to_buffer(), false)
		index[rel] = count
	add_file(PAGES_ROOT + "index.json", JSON.stringify(index).to_utf8_buffer(), false)

func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if path.get_extension().to_lower() == "pdf":
		skip()

func _find_pdfs(dir: String) -> Array[String]:
	var found: Array[String] = []
	for d in DirAccess.get_directories_at(dir):
		found.append_array(_find_pdfs(dir.path_join(d)))
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() == "pdf":
			found.append(dir.path_join(f))
	return found
