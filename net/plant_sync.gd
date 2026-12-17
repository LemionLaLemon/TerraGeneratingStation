class_name PlantSync
extends RefCounted
# Replicates Plant state server -> clients by reflection.
#
# Both ends run the same setupPlant(), so both build the same schema: an ordered list of
# (object, property) pairs. The server sends only what changed since the last tick:
#   nums: indexes + float32 values (bool/int/float props; the client casts back to the
#         type the property currently holds)
#   vars: indexes + full Variants (strings, vectors, small plain arrays/dictionaries)
# The schema hash is exchanged in the join handshake so mismatched builds are refused.

const MAX_VAR_BYTES := 4096

var n_objs: Array = []   # Object per num slot
var n_names: Array = []  # StringName per num slot
var v_objs: Array = []
var v_names: Array = []
var last_nums := PackedFloat32Array()
var last_vars: Array = []
var schema_hash := ""
var tags: Array = []     # "tag" for each discovered object (debug)

func _init() -> void:
	build()

static func _plain(v: Variant, depth := 0) -> bool:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_VECTOR2, TYPE_VECTOR3, \
		TYPE_VECTOR2I, TYPE_VECTOR3I, TYPE_COLOR:
			return true
		TYPE_ARRAY:
			if depth > 3 or v.size() > 256:
				return false
			for e in v:
				if not _plain(e, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			if depth > 3 or v.size() > 128:
				return false
			for k in v:
				if not _plain(k, depth + 1) or not _plain(v[k], depth + 1):
					return false
			return true
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			return v.size() <= 256
	return false

func _discover() -> Array:
	# Registered objects, then anything they hold that isn't registered (e.g. BPVA.supply).
	var out: Array = [["_plant", Plant]]
	var seen := {Plant.get_instance_id(): true}
	var reg: Dictionary = Plant.registry
	var keys := reg.keys()
	keys.sort()
	var queue: Array = []
	for k in keys:
		var o = reg[k]
		# Scene nodes (buttons register themselves as "<tag>.btn") only exist where the game scene is
		# loaded; a dedicated server has none. Keep them out so every build derives the same schema.
		if o is Object and not (o is Node) and not seen.has(o.get_instance_id()):
			seen[o.get_instance_id()] = true
			out.append([k, o])
			queue.append([k, o])
	while not queue.is_empty():
		var item = queue.pop_front()
		for p in item[1].get_property_list():
			if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
				continue
			var v = item[1].get(p.name)
			if v is RefCounted and v.get_script() != null and not seen.has(v.get_instance_id()):
				var path: String = v.get_script().resource_path
				if path.begins_with("res://Plant/"):
					seen[v.get_instance_id()] = true
					var tag = "%s.%s" % [item[0], p.name]
					out.append([tag, v])
					queue.append([tag, v])
	return out

func build() -> void:
	n_objs.clear(); n_names.clear(); v_objs.clear(); v_names.clear(); tags.clear()
	var sig := PackedStringArray()
	for item in _discover():
		var tag: String = item[0]
		var obj: Object = item[1]
		tags.append(tag)
		for p in obj.get_property_list():
			if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
				continue
			var name: String = p.name
			if name == "registry" or name == "links":
				continue
			var v = obj.get(name)
			match typeof(v):
				TYPE_BOOL, TYPE_INT, TYPE_FLOAT:
					n_objs.append(obj); n_names.append(StringName(name))
					sig.append("%s.%s:n" % [tag, name])
				TYPE_NIL, TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL:
					pass
				_:
					if _plain(v) and var_to_bytes(v).size() <= MAX_VAR_BYTES:
						v_objs.append(obj); v_names.append(StringName(name))
						sig.append("%s.%s:v" % [tag, name])
	schema_hash = "\n".join(sig).md5_text()
	last_nums.resize(n_objs.size())
	last_nums.fill(NAN)
	last_vars.clear()
	last_vars.resize(v_objs.size())
	last_vars.fill(null)

func slot_count() -> int:
	return n_objs.size() + v_objs.size()

# --- server side ---

func full() -> Array:
	var nums := PackedFloat32Array()
	nums.resize(n_objs.size())
	for i in n_objs.size():
		nums[i] = float(n_objs[i].get(n_names[i]))
	var vars: Array = []
	for i in v_objs.size():
		vars.append(v_objs[i].get(v_names[i]))
	return [nums, vars]

func delta() -> Array:
	# -> [num_idx, num_val, var_idx, var_val] or [] when nothing changed. Updates the baseline.
	var ni := PackedInt32Array()
	var nv := PackedFloat32Array()
	for i in n_objs.size():
		var raw = n_objs[i].get(n_names[i])
		var x := float(raw)
		# compare at wire precision so float64 jitter below float32 resolution isn't resent
		var q := PackedFloat32Array([x])[0]
		var l := last_nums[i]
		if q == l or (is_nan(q) and is_nan(l)):
			continue
		last_nums[i] = q
		ni.append(i)
		nv.append(q)
	var vi := PackedInt32Array()
	var vv: Array = []
	for i in v_objs.size():
		var v = v_objs[i].get(v_names[i])
		if typeof(v) == typeof(last_vars[i]) and v == last_vars[i]:
			continue
		last_vars[i] = _snapshot(v)
		vi.append(i)
		vv.append(v)
	if ni.is_empty() and vi.is_empty():
		return []
	return [ni, nv, vi, vv]

static func _snapshot(v: Variant) -> Variant:
	# Arrays, dictionaries and packed arrays are shared by reference, so the baseline must be a copy
	# or an in-place change on the plant would also change the baseline and never be sent.
	if v is Array or v is Dictionary:
		return v.duplicate(true)
	match typeof(v):
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
		TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, \
		TYPE_PACKED_COLOR_ARRAY:
			return v.duplicate()
	return v

# --- client side ---

func apply_full(nums: PackedFloat32Array, vars: Array) -> void:
	if nums.size() != n_objs.size() or vars.size() != v_objs.size():
		push_error("PlantSync: schema size mismatch (%d/%d vs %d/%d)" % [nums.size(), vars.size(), n_objs.size(), v_objs.size()])
		return
	for i in nums.size():
		_set_num(i, nums[i])
	for i in vars.size():
		v_objs[i].set(v_names[i], vars[i])

func apply_delta(d: Array) -> void:
	if d.size() != 4:
		return
	var ni: PackedInt32Array = d[0]
	var nv: PackedFloat32Array = d[1]
	for k in ni.size():
		if ni[k] >= 0 and ni[k] < n_objs.size():
			_set_num(ni[k], nv[k])
	var vi: PackedInt32Array = d[2]
	var vv: Array = d[3]
	for k in vi.size():
		if vi[k] >= 0 and vi[k] < v_objs.size():
			v_objs[vi[k]].set(v_names[vi[k]], vv[k])

func _set_num(i: int, x: float) -> void:
	var obj: Object = n_objs[i]
	var name: StringName = n_names[i]
	match typeof(obj.get(name)):
		TYPE_BOOL:
			obj.set(name, x != 0.0)
		TYPE_INT:
			obj.set(name, int(x) if x == floorf(x) else x)
		_:
			obj.set(name, x)
