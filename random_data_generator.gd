class_name DataGenerator

static func get_random_compound_data(particle_count: int = 100, species_count: int = 4, world_size: float = 100.0, initial_lifetime: float = 10.0) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	
	# 生成位置数据（随机分布在世界范围内）
	var position_data = PackedFloat32Array()
	position_data.resize(particle_count * 2)  # vec2 需要2个float
	
	# 生成速度数据（随机初始速度）
	var velocity_data = PackedFloat32Array()
	velocity_data.resize(particle_count * 2)  # vec2 需要2个float
	
	var species_data = PackedInt32Array()
	species_data.resize(particle_count)

	var lifetime_data = PackedFloat32Array()
	lifetime_data.resize(particle_count)

	var is_exist_data = PackedInt32Array()
	is_exist_data.resize(particle_count)
	
	for i in range(particle_count):
		# 随机位置 (-world_size/2 到 world_size/2)
		position_data[i * 2] = rng.randf_range(-world_size * 0.5, world_size * 0.5)      # x
		position_data[i * 2 + 1] = rng.randf_range(-world_size * 0.5, world_size * 0.5)  # y
		
		# 随机速度 (-1.0 到 1.0)
		velocity_data[i * 2] = 0#rng.randf_range(-1.0, 1.0)      # vx
		velocity_data[i * 2 + 1] = 0#rng.randf_range(-1.0, 1.0)  # vy
	
		if species_count > 0:
			species_data[i] = int(rng.randi() % int(species_count))
		else:
			species_data[i] = 0

		lifetime_data[i] = initial_lifetime
		is_exist_data[i] = 1
	
	return {
		"positions": position_data,
		"velocities": velocity_data,
		"species": species_data,
		"lifetimes": lifetime_data,
		"is_exist": is_exist_data,
		"particle_count": particle_count,
		"species_count": species_count,
	}

static func get_random_basic_data(particle_count: int = 100, species_count: int = 4, world_size: float = 100.0) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	
	# 计算总的数据点数量（每个粒子ID对应多个种类）
	var total_data_count = particle_count * species_count
	
	# 生成位置数据（随机分布在世界范围内）
	var position_data = PackedFloat32Array()
	position_data.resize(total_data_count * 2)  # vec2 需要2个float
	
	# 生成速度数据（随机初始速度）
	var velocity_data = PackedFloat32Array()
	velocity_data.resize(total_data_count * 2)  # vec2 需要2个float

	var is_exist_data = PackedInt32Array()
	is_exist_data.resize(total_data_count)
	
	for i in range(total_data_count):
		# 随机位置 (-world_size/2 到 world_size/2)
		position_data[i * 2] = rng.randf_range(-world_size * 0.5, world_size * 0.5)      # x
		position_data[i * 2 + 1] = rng.randf_range(-world_size * 0.5, world_size * 0.5)  # y
		
		# 随机速度 (-1.0 到 1.0)
		velocity_data[i * 2] = 0#rng.randf_range(-1.0, 1.0)      # vx
		velocity_data[i * 2 + 1] = 0#rng.randf_range(-1.0, 1.0)  # vy
		is_exist_data[i] = 1
	
	return {
		"positions": position_data,
		"velocities": velocity_data,
		"is_exist": is_exist_data,
		"particle_count": particle_count,
		"species_count": species_count,
		"total_count": total_data_count
	}


# 生成一个对称的相互作用矩阵，表示不同种类粒子之间的相互作用强度
static func get_random_symetric_interaction_matrix(species_count: int = 4, min_value : float = 0.01, max_value: float = 0.1) -> PackedFloat32Array:
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	
	# 生成一个对称的相互作用矩阵
	var matrix_size = species_count * species_count
	var interaction_matrix = PackedFloat32Array()
	interaction_matrix.resize(matrix_size)
	
	for i in range(species_count):
		for j in range(i, species_count):
			var value = rng.randf_range(min_value, max_value)  # 随机相互作用强度
			interaction_matrix[i * species_count + j] = value
			interaction_matrix[j * species_count + i] = value  # 保持对称
	
	print("Generated Interaction Matrix:")
	for i in range(species_count):
		var row = []
		for j in range(species_count):
			row.append(str(interaction_matrix[i * species_count + j]))
		print(row)
	return interaction_matrix
