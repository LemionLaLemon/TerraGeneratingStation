extends Node
# Generic loading progress based on frame times. Attach to any node, point it at your UI.
# Drives a ProgressBar (and optional Label), emits `finished` once frames have settled.

signal finished

@export var bypassLoading: bool = false
@export var bar: ProgressBar
@export var label: Label
@export var hide_when_done: Control # optional: hidden on finish

@export var window: int = 20 # frames in the rolling median
@export var ready_ms: float = 50.0 # median under this = ready (100%)
@export var slow_ms: float = 150.0 # median at/over this = 0%
@export var hold_s: float = 0.25 # must stay ready this long
@export var min_show_s: float = 1.0
@export var timeout_s: float = 30.0 # give up and finish anyway

var progress: float = 0.0 # 0..1, never goes backwards
var _frames: Array[float] = []
var _last_us: int
var _start_us: int
var _held: float = 0.0
var _done: bool = false

func _ready() -> void:
	if bypassLoading and OS.is_debug_build():
		self.queue_free()
	_start_us = Time.get_ticks_usec()
	_last_us = _start_us
	if bar:
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.show_percentage = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _process(_d: float) -> void:
	if _done:
		return
	var now = Time.get_ticks_usec()
	var ms = (now - _last_us) / 1000.0
	var elapsed = (now - _start_us) / 1.0e6
	_last_us = now

	_frames.append(ms)
	if _frames.size() > window:
		_frames.pop_front()
	if _frames.size() < window:
		return

	var s = _frames.duplicate()
	s.sort()
	var med: float = s[s.size() / 2]

	var p = inverse_lerp(log(slow_ms), log(ready_ms), log(maxf(med, 1.0)))
	progress = maxf(progress, clampf(p, 0.1, 0.99))
	if bar:
		bar.value = lerpf(bar.value, progress, 0.2)
	if label:
		label.text = "AWAIT 'Plant Rendering' settle...  %d%%" % int(progress * 100.0)

	if med <= ready_ms and elapsed >= min_show_s:
		_held += ms / 1000.0
	else:
		_held = 0.0

	if _held >= hold_s or elapsed >= timeout_s:
		_finish()

func _finish() -> void:
	_done = true
	progress = 1.0
	if bar:
		bar.value = 1.0
	if hide_when_done:
		hide_when_done.hide()
	$ColorRect/VBoxContainer/Start.disabled = false
	$ColorRect/VBoxContainer/Start.text = "START"
	finished.emit()

func _on_start_pressed() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	self.queue_free()

func _on_settings_pressed() -> void:
	%SettingsMenu.close() if %SettingsMenu.menu_open else %SettingsMenu.open()

func _on_quit_pressed() -> void:
	get_tree().quit()
