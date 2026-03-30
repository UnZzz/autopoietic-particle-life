class_name DataGenerator

static func get_random_compound_data(particle_count: int = 100, species_count: int = 4, world_size: float = 100.0, initial_lifetime: float = 10.0) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	
	# Generate position data (randomly distributed within world bounds)
	var position_data = PackedFloat32Array()
	position_data.resize(particle_count * 2)  # vec2 requires 2 floats
	
	# Generate velocity data (random initial velocity)
	var velocity_data = PackedFloat32Array()
	velocity_data.resize(particle_count * 2)  # vec2 requires 2 floats
	
	var species_data = PackedInt32Array()
	species_data.resize(particle_count)

	var lifetime_data = PackedFloat32Array()
	lifetime_data.resize(particle_count)

	var is_exist_data = PackedInt32Array()
	is_exist_data.resize(particle_count)
	
	for i in range(particle_count):
		# Random position (-world_size/2 to world_size/2)
		position_data[i * 2] = rng.randf_range(-world_size * 0.5, world_size * 0.5)      # x
		position_data[i * 2 + 1] = rng.randf_range(-world_size * 0.5, world_size * 0.5)  # y
		
		# Random velocity (-1.0 to 1.0)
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
	
	# Compute total data points (each particle ID corresponds to multiple species)
	var total_data_count = particle_count * species_count
	
	# Generate position data (randomly distributed within world bounds)
	var position_data = PackedFloat32Array()
	position_data.resize(total_data_count * 2)  # vec2 requires 2 floats
	
	# Generate velocity data (random initial velocity)
	var velocity_data = PackedFloat32Array()
	velocity_data.resize(total_data_count * 2)  # vec2 requires 2 floats

	var is_exist_data = PackedInt32Array()
	is_exist_data.resize(total_data_count)
	
	for i in range(total_data_count):
		# Random position (-world_size/2 to world_size/2)
		position_data[i * 2] = rng.randf_range(-world_size * 0.5, world_size * 0.5)      # x
		position_data[i * 2 + 1] = rng.randf_range(-world_size * 0.5, world_size * 0.5)  # y
		
		# Random velocity (-1.0 to 1.0)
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


# Generate a symmetric interaction matrix representing interaction strength between particle species
static func get_random_symetric_interaction_matrix(species_count: int = 4, min_value : float = 0.01, max_value: float = 0.1) -> PackedFloat32Array:
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	
	# Generate a symmetric interaction matrix
	var matrix_size = species_count * species_count
	var interaction_matrix = PackedFloat32Array()
	interaction_matrix.resize(matrix_size)
	
	for i in range(species_count):
		for j in range(i, species_count):
			var value = rng.randf_range(min_value, max_value)  # Random interaction strength
			interaction_matrix[i * species_count + j] = value
			interaction_matrix[j * species_count + i] = value  # Keep symmetric
	
	print("Generated Interaction Matrix:")
	for i in range(species_count):
		var row = []
		for j in range(species_count):
			row.append(str(interaction_matrix[i * species_count + j]))
		print(row)
	return interaction_matrix

static func create_random_synthesis_matrix(compound_species_count: int, basic_species_count: int) -> PackedInt32Array:
	# matrix[target_compound_species][basic_species] => 1 means required
	var matrix := PackedInt32Array()
	matrix.resize(compound_species_count * basic_species_count)
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	for target in range(compound_species_count):
		if basic_species_count <= 0:
			continue

		# Each recipe requires at least 2 different basic species; if fewer than 2 exist, fall back to 1.
		var max_requirements = min(2, basic_species_count)
		var min_requirements = min(2, basic_species_count)
		var requirements = rng.randi_range(min_requirements, max_requirements)

		var picked := {}
		while picked.size() < requirements:
			var bs = rng.randi_range(0, basic_species_count - 1)
			picked[bs] = true

		for bs in picked.keys():
			matrix[target * basic_species_count + int(bs)] = 1

	return matrix

static func create_manual_synthesis_map(compound_species_count: int) -> PackedInt32Array:
	# map[src_compound_species][dst_compound_species] => 1 means allowed
	var synthesis_map := PackedInt32Array()
	synthesis_map.resize(compound_species_count * compound_species_count)

	# Manual example: each species can synthesize into the next species (cyclic).
	for src in range(compound_species_count):
		var dst = (src + 1) % compound_species_count
		synthesis_map[src * compound_species_count + dst] = 1

	return synthesis_map

static func create_compound_initial_velocity(compound_species_count: int, base_speed: float = 6.0, speed_step: float = 0.5) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(compound_species_count)
	for i in range(compound_species_count):
		v[i] = base_speed + float(i) * speed_step
	return v

static func create_compound_max_lifetime(compound_species_count: int, base_lifetime: float) -> PackedFloat32Array:
	var lifetimes := PackedFloat32Array()
	lifetimes.resize(compound_species_count)
	for i in range(compound_species_count):
		# Use a unified baseline lifetime and assign different max lifetimes by species.
		lifetimes[i] = base_lifetime * (0.8 + 0.2 * float(i))
	return lifetimes

static func create_compound_species_ratio(compound_species_count: int) -> PackedFloat32Array:
	var ratios := PackedFloat32Array()
	ratios.resize(compound_species_count)
	if compound_species_count <= 0:
		return ratios

	# Default to uniform allocation of per-species compound count caps.
	var equal_ratio := 1.0 / float(compound_species_count)
	for i in range(compound_species_count):
		ratios[i] = equal_ratio
	return ratios
