extends TextureRect

var main_rd : RenderingDevice
var texture_rd : Texture2DRD

var empty_img : Image

var fmt : RDTextureFormat
var view : RDTextureView
var texture_id :RID

var shader : RID
var pipeline : RID
var uniform_set : RID

var buffers : Array[RID]
var uniforms : Array[RDUniform]


var basic_particle_count = 2048;
var basic_particle_species_count = 3;
var basic_particle_radius = 5;
var basic_interaction_radius = 50.0;

var compound_particle_max_count = 2048;
var compound_particle_species_count = 2;
var compound_particle_radius = 10;
var compound_interaction_radius = 500.0;
var soften = 0.5;
var damping = 0.8;
var max_force = 1;
var synthesis_radius = 100;
var compound_particle_lifetime = 100;
var initial_compound_alive_count = 604;

func load_matrix_csv(path: String, expected_rows: int, expected_cols: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("无法打开矩阵文件: %s" % path)
		return out

	var text := file.get_as_text()
	var lines := text.split("\n", false)
	var row_count := 0

	for line in lines:
		
		
		
		
		var trimmed := line.strip_edges()
		if trimmed.is_empty():
			continue

		var cells := trimmed.split(",", false)
		if expected_cols > 0 and cells.size() != expected_cols:
			push_warning("矩阵列数不匹配: %s, 期望=%d, 实际=%d, 行=%d" % [path, expected_cols, cells.size(), row_count])
			return PackedFloat32Array()

		for cell in cells:
			out.append(float(cell.strip_edges()))

		row_count += 1

	if expected_rows > 0 and row_count != expected_rows:
		push_warning("矩阵行数不匹配: %s, 期望=%d, 实际=%d" % [path, expected_rows, row_count])
		return PackedFloat32Array()

	return out

func get_default_distance_matrix() -> PackedFloat32Array:
	return PackedFloat32Array(
		[20, 20, 20, 20, 20, 800, 100, 20, 20, 20, 20, 20, 800, 100, 20, 20, 20, 20, 20, 800, 100, 20, 20, 20, 20, 20, 800, 100, 20, 20, 20, 20, 500, 800, 800, 800, 800, 800, 800, 800, 300, 300, 100, 100, 100, 100, 800, 300, 300]
	)

func get_default_force_matrix() -> PackedFloat32Array:
	return PackedFloat32Array(
		[2, 2, 2, 2, 10, 2, 2, 2, 2, 2, 2, 10, 2, 2, 2, 2, 2, 2, 10, 2, 2, 2, 2, 2, 2, 10, 2, 2, 10, 10, 10, 10, 20, 2, 2, 2, 2, 2, 2, 2, 5, 25, 2, 2, 2, 2, 2, 25, 25]
	)

func print_matrix(name: String, matrix: PackedFloat32Array, rows: int, cols: int) -> void:
	if matrix.is_empty():
		push_warning("矩阵为空: %s" % name)
		return

	print("\n========== %s (大小: %d × %d) ==========" % [name, rows, cols])
	for r in range(rows):
		var row_str = ""
		for c in range(cols):
			var idx = r * cols + c
			if idx < matrix.size():
				row_str += "%.1f, " % matrix[idx]
			else:
				row_str += "[越界], "
		print("  [%d] %s" % [r, row_str])
	print("================================================")

func create_random_synthesis_matrix() -> PackedInt32Array:
	# matrix[target_compound_species][basic_species] => 1 means required
	var matrix := PackedInt32Array()
	matrix.resize(compound_particle_species_count * basic_particle_species_count)
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	for target in range(compound_particle_species_count):
		if basic_particle_species_count <= 0:
			continue

		# 每个配方至少需要2种不同基础粒子；若基础种类不足2则退化为1
		var max_requirements = min(2, basic_particle_species_count)
		var min_requirements = min(2, basic_particle_species_count)
		var requirements = rng.randi_range(min_requirements, max_requirements)

		var picked := {}
		while picked.size() < requirements:
			var bs = rng.randi_range(0, basic_particle_species_count - 1)
			picked[bs] = true

		for bs in picked.keys():
			matrix[target * basic_particle_species_count + int(bs)] = 1

	return matrix

func create_manual_synthesis_map() -> PackedInt32Array:
	# map[src_compound_species][dst_compound_species] => 1 means allowed
	var synthesis_map := PackedInt32Array()
	synthesis_map.resize(compound_particle_species_count * compound_particle_species_count)

	# 手动指定示例：每个种类可向下一个种类合成（环状）
	for src in range(compound_particle_species_count):
		var dst = (src + 1) % compound_particle_species_count
		synthesis_map[src * compound_particle_species_count + dst] = 1

	return synthesis_map

func create_compound_initial_velocity() -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(compound_particle_species_count)
	for i in range(compound_particle_species_count):
		v[i] = 6.0 + float(i) * 0.5
	return v

func create_compound_max_lifetime() -> PackedFloat32Array:
	var lifetimes := PackedFloat32Array()
	lifetimes.resize(compound_particle_species_count)
	for i in range(compound_particle_species_count):
		# 以统一寿命为基准，为不同类型提供不同最大寿命
		lifetimes[i] = compound_particle_lifetime * (0.8 + 0.2 * float(i))
	return lifetimes

func create_compound_species_ratio() -> PackedFloat32Array:
	var ratios := PackedFloat32Array()
	ratios.resize(compound_particle_species_count)
	if compound_particle_species_count <= 0:
		return ratios

	# 默认均匀分配各类型复合粒子的数量上限比例
	var equal_ratio := 1.0 / float(compound_particle_species_count)
	for i in range(compound_particle_species_count):
		ratios[i] = equal_ratio
	return ratios

func print_synthesis_data(synthesis_matrix: PackedInt32Array, synthesis_map: PackedInt32Array, compound_initial_velocity: PackedFloat32Array, compound_max_lifetime: PackedFloat32Array):
	# 打印合成关系矩阵
	print("\n========== 合成关系矩阵 (Synthesis Matrix) ==========")
	print("说明: [化合物种类][基础粒子种类] => 1表示需要该基础粒子")
	for target in range(compound_particle_species_count):
		var row = []
		for basic in range(basic_particle_species_count):
			var val = synthesis_matrix[target * basic_particle_species_count + basic]
			row.append(str(val))
		print("  化合物类型 %d 需要: [%s]" % [target, ", ".join(row)])
	
	# 打印合成映射关系
	print("\n========== 合成映射图 (Synthesis Map) ==========")
	print("说明: [源化合物种类][目标化合物种类] => 1表示允许该合成")
	for src in range(compound_particle_species_count):
		var row = []
		for dst in range(compound_particle_species_count):
			var val = synthesis_map[src * compound_particle_species_count + dst]
			row.append(str(val))
		print("  源类型 %d -> 目标 [%s]" % [src, ", ".join(row)])
	
	# 打印化合物初始速度
	print("\n========== 化合物初始速度 (Compound Initial Velocity) ==========")
	for i in range(compound_particle_species_count):
		print("  化合物类型 %d: 速度 = %.2f" % [i, compound_initial_velocity[i]])

	# 打印按类型最大寿命
	print("\n========== 化合物最大寿命 (Compound Max Lifetime By Species) ==========")
	for i in range(compound_particle_species_count):
		print("  化合物类型 %d: 最大寿命 = %.2f" % [i, compound_max_lifetime[i]])
	
	# 打印参数摘要
	print("\n========== 仿真参数摘要 (Simulation Parameters Summary) ==========")
	print("  基础粒子数: %d, 种类数: %d" % [basic_particle_count, basic_particle_species_count])
	print("  化合物粒子数: %d, 种类数: %d" % [compound_particle_max_count, compound_particle_species_count])
	print("  基础粒子交互半径: %.1f" % [basic_interaction_radius])
	print("  化合物交互半径: %.1f" % [compound_interaction_radius])
	print("  力软化参数 soften: %.3f" % [soften])
	print("  阻尼参数 damping: %.3f" % [damping])
	print("  力限幅参数 max_force: %.3f" % [max_force])
	print("  合成搜索半径: %.1f" % [synthesis_radius])
	print("  化合物生命周期: %.0f 帧" % [compound_particle_lifetime])
	print("  初始活跃化合物数: %d / %d" % [initial_compound_alive_count, compound_particle_max_count])
	print("================================================\n")

func init_buffers_uniforms():
	
	#storage part - generate random particle data (匹配run_simulation中的参数)
	var random_data = DataGenerator.get_random_basic_data(basic_particle_count, basic_particle_species_count, 5000.0)
	var random_data2 = DataGenerator.get_random_compound_data(compound_particle_max_count, compound_particle_species_count, 5000.0, compound_particle_lifetime)
	var compound_max_lifetime = create_compound_max_lifetime()
	var init_rng := RandomNumberGenerator.new()
	init_rng.randomize()
	for i in range(compound_particle_max_count):
		if i >= initial_compound_alive_count:
			random_data2.is_exist[i] = 0
			random_data2.lifetimes[i] = 0.0
			random_data2.species[i] = -1
		else:
			var species = random_data2.species[i]
			if species >= 0 and species < compound_particle_species_count:
				var species_max_lifetime = compound_max_lifetime[species]
				random_data2.lifetimes[i] = init_rng.randf_range(species_max_lifetime * 0.5, species_max_lifetime)
			else:
				random_data2.lifetimes[i] = init_rng.randf_range(compound_particle_lifetime * 0.5, compound_particle_lifetime)
	var synthesis_matrix = create_random_synthesis_matrix()
	var synthesis_map = create_manual_synthesis_map()
	var compound_initial_velocity = create_compound_initial_velocity()
	var compound_species_ratio = create_compound_species_ratio()

	# ===== 手动指定合成参数示例（按需取消注释） =====
	# 用法：将下面需要的行取消注释，并按你的种类数填写数据。
	# 注意：长度必须严格匹配，否则会导致GPU读取错位。
	#
	# 1) 手动设置合成搜索半径
	# synthesis_radius = 120.0
	#
	# 2) 手动设置合成配方矩阵 synthesis_matrix[target_species * basic_species_count + basic_species]
	# 示例（compound=2, basic=2）：
	# target 0 需要 basic0 + basic1；target 1 仅需要 basic1
		#1, 1,
		#0, 1,
	synthesis_matrix = PackedInt32Array([
		1, 1, 0,
		1, 0, 1,
	])
	#
	# 3) 手动设置合成映射 synthesis_map[src_species * compound_species_count + dst_species]
	# 示例：0可合成到0和1，1可合成到1
		#1, 1,
		#0, 0,
	synthesis_map = PackedInt32Array([
		1, 1, 
		0, 0, 
	])		
	#
	# 4) 手动设置各类型初速度（长度 = compound_particle_species_count）
	# compound_initial_velocity = PackedFloat32Array([6.0, 8.0])
	#
	# 5) 手动设置各类型最大生命值（长度 = compound_particle_species_count）
	compound_max_lifetime = PackedFloat32Array([80.0, 20.0])
	#
	# 6) 手动设置各类型数量占比（长度 = compound_particle_species_count）
	# 说明：shader 会按该比例和 compound_particle_max_count 计算每种最大上限
	compound_species_ratio = PackedFloat32Array([2, 3])
	

	# ============================================

	# 打印生成的随机数据
	print_synthesis_data(synthesis_matrix, synthesis_map, compound_initial_velocity, compound_max_lifetime)

	var compound_component_data := PackedInt32Array()
	compound_component_data.resize(compound_particle_max_count * basic_particle_species_count)
	for i in range(compound_component_data.size()):
		compound_component_data[i] = -1
	
	# var interaction_materix = DataGenerator.get_random_symetric_interaction_matrix(basic_particle_species_count + compound_particle_species_count,1, 1000)
	# var interaction_materix2 = DataGenerator.get_random_symetric_interaction_matrix(basic_particle_species_count + compound_particle_species_count,0.1,10.0)

	var total_species_count: int = int(basic_particle_species_count + compound_particle_species_count)
	var interaction_materix := load_matrix_csv("res://data/distance.csv", total_species_count, total_species_count)
	if interaction_materix.is_empty():
		push_warning("distance.csv 加载失败，回退到内置 distance 矩阵")
		interaction_materix = get_default_distance_matrix()

	var interaction_materix2 := load_matrix_csv("res://data/force.csv", total_species_count, total_species_count)
	if interaction_materix2.is_empty():
		push_warning("force.csv 加载失败，回退到内置 force 矩阵")
		interaction_materix2 = get_default_force_matrix()

	# 打印加载的交互矩阵用于调试
	print_matrix("距离交互矩阵 (Distance Matrix) - interaction_materix", interaction_materix, total_species_count, total_species_count)
	print_matrix("力交互矩阵 (Force Matrix) - interaction_materix2", interaction_materix2, total_species_count, total_species_count)
	#
	var inputs = [
		random_data.positions,
		random_data.velocities,
		random_data2.positions,
		random_data2.velocities,
		random_data2.species,
		random_data2.lifetimes,
		random_data2.is_exist,
		interaction_materix,
		interaction_materix2,
		random_data.is_exist,
		compound_component_data,
		synthesis_matrix,
		synthesis_map,
		compound_initial_velocity,
		compound_max_lifetime,
		compound_species_ratio,
	]
	for input in inputs:
		var input_bytes = input.to_byte_array()
		var buffer = main_rd.storage_buffer_create(input_bytes.size(), input_bytes)
		buffers.append(buffer)
	
	for buffer in buffers:
		var uniform = RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		uniform.binding = buffers.find(buffer)
		uniform.add_id(buffer)
		uniforms.append(uniform)
		
	#texture part
	var texture_uniform = RDUniform.new()
	texture_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	texture_uniform.binding = buffers.size()
	texture_uniform.add_id(texture_id)
	uniforms.append(texture_uniform)
	pass
	

func init_shader_pipeline_uniform_set():
	var shader_file := load("res://autopoietic_particle_life_compute.glsl") as RDShaderFile
	var shader_spirv : RDShaderSPIRV = shader_file.get_spirv()
	shader = main_rd.shader_create_from_spirv(shader_spirv)
	pipeline = main_rd.compute_pipeline_create(shader)
	uniform_set = main_rd.uniform_set_create(uniforms, shader,0)
	pass

func init_rd_texture():
	texture_rd = texture as Texture2DRD
	fmt = RDTextureFormat.new()
	fmt.width = size.x
	fmt.height = size.y
	fmt.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT \
					| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
					| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT \
					| RenderingDevice.TEXTURE_USAGE_CPU_READ_BIT \
					| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	view = RDTextureView.new()
	var output_img := Image.create(size.x, size.y, false, Image.FORMAT_RGBAF)
	texture_id = main_rd.texture_create(fmt, view, [output_img.get_data()])
	texture_rd.texture_rd_rid = texture_id
	
	empty_img = Image.create(size.x,size.y,false,Image.FORMAT_RGBAF)
	empty_img.fill(Color(0.1, 0.1, 0.1, 1.0))
	pass

func refresh_buffers_and_uniforms():
	buffers.clear()
	uniforms.clear()
	

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	main_rd = RenderingServer.get_rendering_device()

	init_rd_texture()
	init_buffers_uniforms()
	init_shader_pipeline_uniform_set()
	
	
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	RenderingServer.call_on_render_thread(run)
	pass

func run():
	if(mode == 0):
		main_rd.texture_update(texture_id, 0, empty_img.get_data())
	run_simulation();

var mode = 0

func run_simulation():
	var compute_list := main_rd.compute_list_begin()
	main_rd.compute_list_bind_compute_pipeline(compute_list, pipeline)
	main_rd.compute_list_bind_uniform_set(compute_list, uniform_set, 0)
	

	mode = mode + 1
	mode %= 2
	#print(mode)
		
		
	
	var params := PackedFloat32Array([
		mode,                           # mode
		camera_center.x,                # camera_center_x
		camera_center.y,                # camera_center_y
		zoom,                           # zoom
		basic_particle_count,           # basic_particle_count
		basic_particle_species_count,   # basic_particle_species_count
		basic_particle_radius,          # basic_particle_radius
		float(size.x),                  # image_size
		compound_particle_max_count,    # compound_particle_max_count
		compound_particle_species_count,# compound_particle_species_count
		compound_particle_radius,       # compound_particle_radius
		synthesis_radius,               # synthesis_radius
		soften,                         # soften
		damping,                        # damping
		compound_interaction_radius,    # compound_interaction_radius
		basic_interaction_radius,       # basic_interaction_radius
		max_force,                      # max_force
		0.0,                            # padding_0 (16-byte 对齐)
		0.0,                            # padding_1
		0.0,                            # padding_2
	])
	var params_bytes := PackedByteArray()
	params_bytes.append_array(params.to_byte_array())

	main_rd.compute_list_set_push_constant(compute_list, params_bytes, params_bytes.size())
	
	# 根据最大粒子数量计算dispatch参数（shader里 local_size_x = 4）
	# 向上取整: ceil(max(basic_particle_count, compound_particle_max_count) / 4)
	var total_sim_particles: int = max(basic_particle_count, compound_particle_max_count)
	var dispatch_groups: int = int((total_sim_particles + 3) / 4)
	main_rd.compute_list_dispatch(compute_list, dispatch_groups, 1, 1)
	main_rd.compute_list_end()
	pass
	
	
# CAMERA
var camera_center : Vector2 = Vector2.ZERO
var zoom : float = 0.25 # 0.52 # 0.16 # 0.24 #0.16 # 0.34 # 0.21 # 0.6
const MIN_ZOOM := 0.1
const MAX_ZOOM := 10.0

var dragging := false
var last_mouse_pos := Vector2()
func _gui_input(event):
	if event is InputEventMouseButton:
		# Handle zoom
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clamp(zoom * 1.05, MIN_ZOOM, MAX_ZOOM)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clamp(zoom / 1.05, MIN_ZOOM, MAX_ZOOM)

		# Start/stop panning with right mouse button
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
			last_mouse_pos = event.position

	elif event is InputEventMouseMotion and dragging:
		# Convert drag delta to world space based on zoom
		var delta :Vector2= (event.position - last_mouse_pos) / zoom
		last_mouse_pos = event.position
		camera_center -= delta
