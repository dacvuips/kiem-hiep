extends SocialWindow
class_name DeleteCharacterDialog
## Popup xác minh trước khi xóa nhân vật online: nhập lại email + mật khẩu tài khoản. Client không tự kiểm đúng / sai — server kiểm.
## on_submit(email, password) (có thể await) trả "" = đã xóa -> đóng popup; trả lý do -> hiện chữ đỏ, giữ popup để nhập lại.
## has_password = false (tài khoản chỉ đăng nhập Google): không có ô mật khẩu.

var email_edit: LineEdit
var password_edit: LineEdit          ## null khi tài khoản không có mật khẩu
var error_label: Label
var ok_button: Button
var _on_submit: Callable

static func open(host: Node, character_name: String, has_password: bool, on_submit: Callable) -> DeleteCharacterDialog:
	var win := DeleteCharacterDialog.new("XÓA NHÂN VẬT", "", 420.0)
	win._build(character_name, has_password, on_submit)
	SocialWindow.present(host, win, &"delete_character", true)
	win.email_edit.grab_focus.call_deferred()
	return win

func _build(character_name: String, has_password: bool, on_submit: Callable) -> void:
	_on_submit = on_submit
	var question := tr("Xóa nhân vật [%s]?") % character_name
	question += "\n" + (tr("Nhập lại email và mật khẩu của tài khoản để xác minh.") if has_password
		else tr("Tài khoản đăng nhập Google chưa có mật khẩu: nhập lại email để xác minh."))
	var note := SocialUi.label(question, SocialUi.TEXT, 14, HORIZONTAL_ALIGNMENT_CENTER)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(note)

	email_edit = SocialUi.line_edit("Email")
	email_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	email_edit.max_length = 254
	body.add_child(email_edit)
	if has_password:
		password_edit = SocialUi.line_edit("Mật khẩu", true)
		password_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
		password_edit.max_length = 64
		body.add_child(password_edit)
		email_edit.text_submitted.connect(func(_t: String) -> void: password_edit.grab_focus())
		password_edit.text_submitted.connect(func(_t: String) -> void: submit())
	else:
		email_edit.text_submitted.connect(func(_t: String) -> void: submit())

	error_label = SocialUi.label("", SocialUi.LABEL_RED, 13, HORIZONTAL_ALIGNMENT_CENTER)
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error_label.visible = false
	body.add_child(error_label)

	var row := add_button_row()
	ok_button = SocialUi.stone_button("Xóa bỏ")
	ok_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok_button.pressed.connect(submit)
	row.add_child(ok_button)
	var cancel := SocialUi.stone_button("Hủy")
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(cancel)

func submit() -> void:
	if ok_button.disabled:
		return
	var email := email_edit.text.strip_edges()
	var password := password_edit.text if password_edit != null else ""
	if email == "":
		_show_error(tr("Vui lòng nhập email"), email_edit)
		return
	if password_edit != null and password == "":
		_show_error(tr("Vui lòng nhập mật khẩu"), password_edit)
		return
	ok_button.disabled = true
	error_label.text = tr("Đang kiểm tra…")
	error_label.visible = true
	var reason: String = str(await _on_submit.call(email, password))
	if not is_inside_tree() or is_queued_for_deletion():
		return
	ok_button.disabled = false
	if reason == "":
		close_requested.emit()
		return
	if password_edit != null:
		password_edit.clear()
	_show_error(reason, password_edit if password_edit != null else email_edit)

func _show_error(text: String, focus: LineEdit) -> void:
	error_label.text = text
	error_label.visible = true
	focus.grab_focus()
