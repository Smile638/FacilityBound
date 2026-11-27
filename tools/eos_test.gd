extends SceneTree
## Light EOS check (item 41), no match, no keys needed:
##   godot --headless --path . --script res://tools/eos_test.gd [-- --fake-keys]
## 1) the EOSG GDExtension is loaded (IEOS singleton + EOSGMultiplayerPeer class)
## 2) no keys file -> the graceful "add your Epic keys" message; template values -> same
## 3) --fake-keys: dummy keys -> platform init/create + device login run and fail cleanly
const EosTransport := preload("res://scripts/net/eos_transport.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("EOS plugin loaded: %s  (IEOS=%s, EOSGMultiplayerPeer=%s)" % [EosTransport.plugin_loaded(),
		Engine.has_singleton("IEOS"), ClassDB.class_exists("EOSGMultiplayerPeer")])
	var t := EosTransport.new()
	t.keys_path_override = "user://does_not_exist.cfg"
	print("no keys -> ok=%s msg=%s" % [await t.ensure_ready("Tester"), t.last_error])
	t.keys_path_override = "res://eos_keys.template.cfg"
	print("template -> ok=%s msg=%s" % [await t.ensure_ready("Tester"), t.last_error])
	var h = await t.host_async("Tester", 1)
	print("host with template -> peer=%s msg=%s" % [h, t.last_error])
	if "--fake-keys" in OS.get_cmdline_user_args():
		var f := FileAccess.open("user://eos_fake_keys.cfg", FileAccess.WRITE)
		f.store_string('[eos]\nproduct_id="00000000000000000000000000000000"\nsandbox_id="00000000000000000000000000000000"\ndeployment_id="00000000000000000000000000000000"\nclient_id="xyza0000000000000000000000000000"\nclient_secret="fakefakefakefakefakefakefakefakefakefakefak"\n')
		f.close()
		t.keys_path_override = "user://eos_fake_keys.cfg"
		var hp = await t.host_async("Tester", 1)
		print("fake keys host -> peer=%s msg=%s" % [hp, t.last_error])
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://eos_fake_keys.cfg"))
	quit()
