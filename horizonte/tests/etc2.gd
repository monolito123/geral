extends SceneTree
## Checks the block encoder against the engine's own decoder: godot --script res://tests/etc2.gd (needs a real or software Vulkan driver, not --headless)
func _init() -> void:
	await process_frame
	for f: String in ["0_a", "2_a", "6_a"]:
		var a := Image.new(); a.load_webp_from_buffer(FileAccess.get_file_as_bytes("res://data/ground/%s.webp" % f)); a.convert(Image.FORMAT_RGBA8); var h := Image.new(); h.load_webp_from_buffer(FileAccess.get_file_as_bytes("res://data/ground/%s.webp" % f.replace("a", "h"))); h.convert(Image.FORMAT_RGBA8)
		var d := a.get_data(); var e := h.get_data()
		for i in range(3, d.size(), 4): d[i] = e[i - 3]
		var src := Image.create_from_data(a.get_width(), a.get_height(), false, Image.FORMAT_RGBA8, d); src.generate_mipmaps(); var t := Time.get_ticks_msec(); var x := Gpu.etc2(src); var t1 := Time.get_ticks_msec(); var y := Gpu.etc2(src, true); print(f, " ", x.get_format(), " ", x.get_data_size(), " in ", t1 - t, " ms, two channels ", Time.get_ticks_msec() - t1, " ms")
		var two := src.duplicate() as Image; two.clear_mipmaps(); two.convert(Image.FORMAT_RG8); two.convert(Image.FORMAT_RGBA8); two.generate_mipmaps()
		for z: Image in [x, y]: z.decompress(); z.convert(Image.FORMAT_RGBA8); var m := z.compute_image_metrics(src if z == x else two, false); print("  PSNR %.2f max %d" % [m.peak_snr, m.max]); print("  first texel ", z.get_pixel(100, 200), " source ", src.get_pixel(100, 200), "  mip data size ", z.get_data_size(), " ", src.get_data_size())
		x.clear_mipmaps(); x.save_png(OS.get_environment("OUT") + "/etc_%s.png" % f); src.clear_mipmaps(); src.save_png(OS.get_environment("OUT") + "/src_%s.png" % f)
	Gpu.done(); quit()
