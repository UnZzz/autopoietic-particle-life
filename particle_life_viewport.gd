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


var basic_particle_count = 256
var basic_particle_species_count = 4
var basic_interaction_radius = 800.0;

var compound_particle_max_count = 512;
var compound_particle_species_count = 5;
var compound_particle_radius = 20;
var compound_interaction_radius = 800.0;
var synthesis_radius = 10;
var compound_particle_lifetime = 500;

func init_buffers_uniforms():
	
	#storage part - generate random particle data (匹配run_simulation中的参数)
	var random_data = DataGenerator.get_random_basic_data(basic_particle_count, basic_particle_species_count, 2000.0)
	var random_data2 = DataGenerator.get_random_compound_data(compound_particle_max_count, compound_particle_species_count, 2000.0, compound_particle_lifetime)
	
	var interaction_materix = DataGenerator.get_random_symetric_interaction_matrix(basic_particle_species_count + compound_particle_species_count,100, 1000)
	var interaction_materix2 = DataGenerator.get_random_symetric_interaction_matrix(basic_particle_species_count + compound_particle_species_count,0.5,0.9)
	
	#var interaction_materix = PackedFloat32Array([
		#20000, 0.0003, 0.0003, 20000
	#])
	#
	#var interaction_materix2 = PackedFloat32Array([
		#1, 1, 1, 1
	#])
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
		mode,                    # mode
		camera_center.x,        # camera_center_x
		camera_center.y,        # camera_center_y
		zoom,                   # zoom
		basic_particle_count,                  # basic_particle_count
		basic_particle_species_count,                    # basic_particle_species_count (修正为4)
		10.0,                    # basic_particle_radius
		float(size.x),          # image_size (添加缺失的字段)
		compound_particle_max_count,
		compound_particle_species_count,
		compound_particle_radius,
		synthesis_radius,
		compound_particle_lifetime,
		compound_interaction_radius,
		basic_interaction_radius,
		1.2,
		#1.5,
		#1.1,
		#1.74,
		#1.52,
		#0.0 # padding to 4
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
var zoom : float = 0.82 # 0.52 # 0.16 # 0.24 #0.16 # 0.34 # 0.21 # 0.6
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
