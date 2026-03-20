extends Node

var rd : RenderingDevice
var shader : RID
var buffer : RID
var buffer2 : RID
var uniform : RDUniform
var uniform2 : RDUniform
var uniform_set : RID
var pipeline : RID
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Create a local rendering device.
	rd = RenderingServer.create_local_rendering_device()
	
	var shader_file := load("res://autopoietic_particle_life_compute.glsl")
	var shader_spirv : RDShaderSPIRV = shader_file.get_spirv()
	shader = rd.shader_create_from_spirv(shader_spirv)
	
	var input := PackedFloat32Array([1,2,3,4,5,6,7,8,9,10])
	var input_bytes := input.to_byte_array()
	# 创建第一个buffer
	buffer = rd.storage_buffer_create(input_bytes.size(), input_bytes)
	
	# 创建第二个buffer（可以初始化为0或者相同数据）
	var input2 := PackedFloat32Array([1,1,4,5,1,4,1,9,1,0])  # 初始化为0
	var input2_bytes := input2.to_byte_array()
	buffer2 = rd.storage_buffer_create(input2_bytes.size(), input2_bytes)
	
	# 创建第一个uniform（binding = 0）
	uniform = RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform.binding = 0
	uniform.add_id(buffer)
	
	# 创建第二个uniform（binding = 1）
	uniform2 = RDUniform.new()
	uniform2.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform2.binding = 1
	uniform2.add_id(buffer2)
	
	# 将两个uniform都加入uniform_set
	uniform_set = rd.uniform_set_create([uniform, uniform2], shader, 0)
	
	pipeline = rd.compute_pipeline_create(shader)
	
	var compute_list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(compute_list, pipeline)
	
	rd.compute_list_bind_uniform_set(compute_list, uniform_set, 0)
	
	rd.compute_list_dispatch(compute_list, 5, 1, 1)
	rd.compute_list_end()

	rd.buffer_get_data_async(buffer, _buffer_get_data_callback)
	rd.buffer_get_data_async(buffer2, _buffer_get_data_callback)
	#rd.sync()
	
	# Read back the data from both buffers
	var output_bytes := rd.buffer_get_data(buffer)
	var output := output_bytes.to_float32_array()
	var output2_bytes := rd.buffer_get_data(buffer2)
	var output2 := output2_bytes.to_float32_array()
	print("Input: ", input)
	print("Buffer1 Output: ", output)
	print("Buffer2 Output: ", output2)
	
	pass # Replace with function body.


func _buffer_get_data_callback(array):
	var value = array.decode_u32(0)
	print(value)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _on_timer_timeout() -> void:
	#var compute_list := rd.compute_list_begin()
	#rd.compute_list_bind_compute_pipeline(compute_list, pipeline)
	#rd.compute_list_bind_uniform_set(compute_list, uniform_set, 0)
	#rd.compute_list_dispatch(compute_list, 5, 1, 1)
	#rd.compute_list_end()
#
	#rd.submit()
	#rd.sync()
	#
	## Read back the data from both buffers
	#var output_bytes := rd.buffer_get_data(buffer)
	#var output := output_bytes.to_float32_array()
	#var output2_bytes := rd.buffer_get_data(buffer2)
	#var output2 := output2_bytes.to_float32_array()
	#print("Buffer1 Output: ", output)
	#print("Buffer2 Output: ", output2)
	pass # Replace with function body.
