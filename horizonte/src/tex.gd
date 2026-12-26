class_name Tex
extends Object
## Loads the packed meshes, and the ETC1S-compressed textures, which it hands them to the GPU in its own compressed format.
static var _cache := {}
static var skip := 0                           # levels to drop on weak devices

static func image(path: String, drop := 0) -> Image:
	var i := Image.new(); var b := FileAccess.get_file_as_bytes(path)
	if b.is_empty() or i.load_ktx_from_buffer(b) != OK: push_error("cannot read texture " + path); return null
	while drop > 0 and i.has_mipmaps() and i.get_width() > 64 and i.get_height() > 64:
		var o := i.get_mipmap_offset(1); i = Image.create_from_data(maxi(i.get_width() / 2, 1), maxi(i.get_height() / 2, 1), true, i.get_format(), i.get_data().slice(o)); drop -= 1
	return i

## a mesh written by tools/godot/meshes.gd: all its surfaces as one block of zstd behind their size
static func mesh(path: String) -> ArrayMesh:
	if _cache.has(path) and _cache[path].get_ref(): return _cache[path].get_ref()
	var b := FileAccess.get_file_as_bytes(path + ".mz")
	if b.is_empty(): push_error("cannot read mesh " + path); return null
	var m := ArrayMesh.new(); m.set("_surfaces", bytes_to_var(b.slice(4).decompress(b.decode_u32(0), FileAccess.COMPRESSION_ZSTD))); _cache[path] = weakref(m); return m

static func load2d(path: String, drop := -1) -> Texture2D:
	if _cache.has(path) and _cache[path].get_ref(): return _cache[path].get_ref()
	var i := image(path, skip if drop < 0 else drop)
	if i == null: return null
	var t := ImageTexture.create_from_image(i); _cache[path] = weakref(t); return t

static func array(paths: Array, drop := -1) -> Texture2DArray:
	var im: Array[Image] = []
	for p: String in paths: im.append(image(p, skip if drop < 0 else drop))
	var t := Texture2DArray.new(); t.create_from_images(im); return t
