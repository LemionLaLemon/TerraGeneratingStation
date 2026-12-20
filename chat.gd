extends Control
signal chat_received

const MAX_MESSAGES = 100 # oldest lines are dropped past this
const BOTTOM_MARGIN = 48.0 # px from the end that still counts as being at the bottom (about two lines)
const FADE_DELAY = 3.0 # s the log stays up after the last message or interaction
const FADE_OUT = 1.5 # s to fade away
const FADE_IN = 0.15 # s to come back
const IDLE_INPUT_ALPHA = 0.0 # how visible the input row stays when idle (0 = hidden along with the log; pointing at it brings it back)
const SYSTEM_COLOR = Color(1.0, 0.85, 0.4)

@onready var message = %MessageItem
@onready var scroll: ScrollContainer = $Control/VBoxContainer/ScrollContainer
@onready var inputRow: Control = $Control/VBoxContainer/HBoxContainer
var _template: Label # untouched copy of the line to clone, the original is just the first message and gets trimmed like any other
var _alpha: float = 1.0
var _lastActivity: float = 0.0

func _ready() -> void:
	chat_received.connect(append_chat)
	%Message.gui_input.connect(_on_message_gui_input)
	if not Net.chat_received.is_connected(append_chat):
		Net.chat_received.connect(append_chat)
	%Messages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART # long lines wrap, there is no horizontal scrolling
	_template = message.duplicate()
	_lastActivity = _now()
	_scrollToBottom()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("Chat") and not %Message.has_focus():
		get_viewport().set_input_as_handled() # so the key that opens the chat is not typed into it
		%Message.grab_focus() # the keyboard does not need the cursor, you can type with the mouse still locked for looking
		_lastActivity = _now()

func _on_message_gui_input(event: InputEvent) -> void:
	# Escape leaves the box without sending. Left to the LineEdit it only stops editing and keeps the focus, which then
	# swallows typing and (via the player) walking until you press Enter.
	if event.is_action_pressed("ui_cancel"):
		%Message.accept_event() # so it does not also open the settings menu
		%Message.release_focus()
		%Message.text = ""

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _on_submit_pressed() -> void:
	send_chat()

func _on_message_text_submitted(_new_text: String) -> void:
	send_chat()

func _atBottom() -> bool:
	var bar = scroll.get_v_scroll_bar()
	return bar.max_value - bar.page - scroll.scroll_vertical <= BOTTOM_MARGIN

func append_chat(_sender_id: int, sender_name: String, text: String, is_system: bool):
	var follow = _atBottom() # decided before the new line goes in, so it is judged against where the reader was
	var newMessage = _template.duplicate()
	newMessage.text = text if is_system else sender_name + "> " + text
	if is_system:
		newMessage.add_theme_color_override("font_color", SYSTEM_COLOR)
	%Messages.add_child(newMessage)
	# keep the newest MAX_MESSAGES, remove_child so the count is right straight away
	while %Messages.get_child_count() > MAX_MESSAGES:
		var oldest = %Messages.get_child(0)
		if not follow: # keep a reader who scrolled up on the same line, the content shifts up when the top is trimmed
			scroll.scroll_vertical -= int(oldest.size.y) + int(%Messages.get_theme_constant("separation"))
		%Messages.remove_child(oldest)
		oldest.queue_free()
	_lastActivity = _now()
	if follow:
		_scrollToBottom()

func _scrollToBottom() -> void:
	# the new line has no size until the container has laid out, so wait for it, then go to the very end
	await get_tree().process_frame
	await get_tree().process_frame
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)

func _cursorFree() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE

func _hovered() -> bool:
	# only meaningful with a real cursor; while the mouse is captured for looking around its position is not a pointer
	return _cursorFree() and $Control.get_global_rect().has_point(get_viewport().get_mouse_position())

func _process(dt: float) -> void:
	# fade the log out when nothing is happening; typing in the box or pointing at it brings it back
	var shown = %Message.has_focus() or _hovered() or _now() - _lastActivity < FADE_DELAY
	_alpha = move_toward(_alpha, 1.0 if shown else 0.0, dt / (FADE_IN if shown else FADE_OUT))
	scroll.modulate.a = _alpha
	inputRow.modulate.a = lerpf(IDLE_INPUT_ALPHA, 1.0, _alpha)
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP if _alpha > 0.05 else Control.MOUSE_FILTER_IGNORE # invisible, so don't catch clicks

func send_chat():
	Net.chat(%Message.text)
	%Message.text = ""
	%Message.release_focus() # a LineEdit keeps focus after Enter, which would hold the log open forever
	_lastActivity = _now()
	_scrollToBottom() # sending a message always takes you to the end
