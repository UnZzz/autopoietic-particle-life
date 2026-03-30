#[compute]
#version 450

// Invocations in the (x, y, z) dimension
layout(local_size_x = 4, local_size_y = 1, local_size_z = 1) in;

struct MyVec2 { vec2 v; };

// A binding to the buffer we create in our script
layout(set = 0, binding = 0, std430) buffer BasicParticlePosBuffer {
    MyVec2 data[];
}
basic_particle_pos_buffer; // Stores basic particle positions. Indexing depends on basic_particle_species_count and basic_particle_count: index = particle_id * basic_particle_species_count + species_id

// A binding to the buffer we create in our script
layout(set = 0, binding = 1, std430) buffer BasicParticleVelBuffer {
    MyVec2 data[];
}
basic_particle_vel_buffer; // Stores basic particle velocities. Indexing depends on basic_particle_species_count and basic_particle_count: index = particle_id * basic_particle_species_count + species_id

layout(set = 0, binding = 9, std430) buffer BasicParticleIsExistBuffer {
    int data[];
}
basic_particle_is_exist_buffer; // 0 = not exist, 1 = exist




layout(set = 0, binding = 2, std430) buffer CompoundParticlePosBuffer {
    MyVec2 data[];
}
compound_particle_pos_buffer;

// A binding to the buffer we create in our script
layout(set = 0, binding = 3, std430) buffer CompoundParticleVelBuffer {
    MyVec2 data[];
}
compound_particle_vel_buffer;

layout(set = 0, binding = 4, std430) buffer CompoundSpeciesBuffer { int data[]; }   
compound_species_buffer;

layout(set = 0, binding = 5, std430) buffer CompoundParticleLifeTimeBuffer {
    float data[];
}
compound_particle_lifetime_buffer; 
// // Stores how long each compound particle has existed, used to control compound lifetime.
// // The unit can be simulation steps or seconds, depending on simulation parameters.
// // index = compound_id (0 to compound_particle_count-1)
// // When lifetime reaches zero, set the corresponding exist_buffer value to 0,
// // and restore exist_buffer values for the basic particles that formed this compound.
// // Their position and velocity are set based on the current component basic particles.


layout(set = 0, binding = 6, std430) buffer CompoundParticleIsExistBuffer {
    int data[];
} // 0 = not exist, 1 = exist
compound_particle_is_exist_buffer; 
// // Stores whether each compound particle exists: 0 = not exist, 1 = exist.
// // index = compound_id (0 to compound_particle_count-1)

layout(set = 0, binding = 10, std430) buffer CompoundParticleComponentBuffer {
    int data[];
}
compound_particle_component_buffer;
// // Stores which exact indexed basic particles each compound particle is composed of.
// // index = compound_id * basic_particle_species_count + species_slot
// // species_slot ranges from 0 to (basic_particle_species_count-1)
// // -1 means no basic particle is present in this species_slot.
// // Assume at most one slot per basic species is used to form a compound,
// // so each compound particle uses basic_particle_species_count int values.



layout(set = 0, binding = 11, std430) buffer SynthesisMatrixBuffer {
    int data[];
} // Synthesis recipe data: 1 means the corresponding basic species is required for synthesis, 0 means not required. Each recipe uses basic_particle_species_count int values, and recipe count equals compound_particle_species_count.
synthesis_matrix_buffer; // [i][j]: i is compound species, j is basic species. value=1 means this basic species must exist to synthesize that compound species; value=0 means not required.

layout(set = 0, binding = 12, std430) buffer SynthesisMapBuffer {
    int data[];
}
synthesis_map_buffer; // Records which compound species can synthesize which target compound species.
// A compound particle may not be able to synthesize, or it may synthesize more than one target species.
// // When all required basic particles are within synthesis range of the compound,
// // randomly choose a nearby position and direction in that range to spawn a new compound particle.
// // Then mark the original basic particles as not existing (set is_exist_buffer entries to 0),
// // and store their original indices in compound_particle_component_buffer.

layout(set = 0, binding = 13, std430) buffer CompoundInitialVelocityBuffer {
    float data[];
}
compound_initial_velocity_buffer; // Stores the initial speed magnitude for each compound species at spawn; direction can be randomized. One float per compound species.

layout(set = 0, binding = 14, std430) buffer CompoundMaxLifeTimeBySpeciesBuffer {
    float data[];
}
compound_max_lifetime_by_species_buffer; // Maximum lifetime for each compound species.

layout(set = 0, binding = 15, std430) buffer CompoundSpeciesRatioBuffer {
    float data[];
}
compound_species_ratio_buffer; // Target ratio for each compound species (used to derive per-species caps normalized by total compound max count).

layout(set = 0, binding = 7, std430) buffer InteractionMatrixBuffer {
    float data[];
}
particle_interaction_matrix_buffer_1; // Controls stable-distance behavior between two particles (the value is not a direct distance). Compound species are stored after basic species, so index calculations must account for basic_particle_species_count and basic_particle_count.

layout(set = 0, binding = 8, std430) buffer InteractionMatrixBuffer2 {
    float data[];
}
particle_interaction_matrix_buffer_2; // Controls interaction strength between two particles (the classic force term). Compound species are stored after basic species, so index calculations must account for basic_particle_species_count and basic_particle_count.


layout(set = 0, binding = 16, rgba32f) uniform image2D OUTPUT_TEXTURE;

layout(push_constant, std430) uniform Params {
    float mode;
	float camera_center_x;
	float camera_center_y;
	float zoom;

    float basic_particle_count; // Number of basic particles per species.
    float basic_particle_species_count; // Number of basic species; total basic particles = basic_particle_count * basic_particle_species_count.
    float basic_particle_radius;
    float image_size; // Added missing image_size field.

    float compound_particle_max_count; // Maximum total number of compound particles. Note: compounds are stored in one shared pool regardless of species; species info is stored in compound_species_buffer.
    float compound_particle_species_count; // Number of compound species.
    float compound_particle_radius;
    float synthesis_radius; // Maximum distance between a compound and a basic particle for synthesis; beyond this range synthesis is not allowed.

    float soften; // Force softening parameter (prevents near-distance numerical explosion).
    float damping; // Velocity damping factor (velocity decay per step).
    float compound_interaction_radius; // Interaction range for compound particles (max distance participating in force computation).
    float basic_interaction_radius; // Interaction range for basic particles (max distance participating in force computation).
    float max_force; // Force clamp parameter (avoids sudden per-step velocity spikes).
} params;

// Apply a softened and capped force
float apply_force(float stable_distance_ratio, float f, float dist, float softening, float max_force) {
    float PI = 3.14159265;

    // Prevent very small forces from causing numerical instability.
    if (abs(f) < 0.001) return 0.0;

    float interaction_force = -cos(dist * PI * 1.0/(2.0 * stable_distance_ratio)) * f;
    if(dist > stable_distance_ratio * 3){
        interaction_force = 0;
    }

    // Then apply softening and clamping to avoid near-distance numerical explosion (dist * dist + softening * softening).
    float softened_dist = sqrt( softening * dist * dist);
    float force_mag = interaction_force;// / softened_dist;

    return clamp(force_mag, -max_force, max_force);
}

// Simple 2D hash to make a pseudo-random direction from particle IDs
vec2 random_dir(uint a, uint b) {
    uint seed = a * 1664525u + b * 1013904223u; // LCG mix
    float ang = float(seed % 6283u) * 0.001f;   // ~0 to ~2pi
    return vec2(cos(ang), sin(ang));
}

const uint MAX_BASIC_SPECIES = 16u;


void draw_circle(vec2 center, float radius, vec4 color) {
    ivec2 min_pix = ivec2(floor(center - radius));
    ivec2 max_pix = ivec2(ceil(center + radius));
    
    // Add bounds restriction to prevent out-of-range access.
    int image_size_int = int(params.image_size);
    min_pix = max(min_pix, ivec2(0));
    max_pix = min(max_pix, ivec2(image_size_int - 1));
    
    for (int x = min_pix.x; x <= max_pix.x; x++) {
        for (int y = min_pix.y; y <= max_pix.y; y++) {
            vec2 p = vec2(x, y);
            if (length(p - center) <= radius) {
                // Re-check that coordinates are in range.
                if (x >= 0 && x < image_size_int && y >= 0 && y < image_size_int) {
                    imageStore(OUTPUT_TEXTURE, ivec2(x, y), color);
                }
            }
        }
    }
}

// Get the color for a given species.
vec3 get_species_color(int species) {
    int s = species % 8; // Supports up to 8 different colors.
    if (s == 0) return vec3(1.0, 0.0, 0.0);      // Bright red
    else if (s == 1) return vec3(0.0, 1.0, 0.0); // Bright green
    else if (s == 2) return vec3(0.0, 0.0, 1.0); // Bright blue
    else if (s == 3) return vec3(1.0, 1.0, 0.0); // Yellow
    else if (s == 4) return vec3(1.0, 0.0, 1.0); // Magenta
    else if (s == 5) return vec3(0.0, 1.0, 1.0); // Cyan
    else if (s == 6) return vec3(1.0, 0.5, 0.0); // Orange
    else return vec3(0.5, 0.0, 1.0);             // Purple
}

void run_sim(){
    // if (params.mode != 0.0) return;

    uint id = gl_GlobalInvocationID.x;
    uint base_count = uint(params.basic_particle_count);
    uint basic_species_count = uint(params.basic_particle_species_count);
    uint compound_count = uint(params.compound_particle_max_count);
    int compound_species_count_i = int(params.compound_particle_species_count);
    uint compound_species_count = compound_species_count_i > 0 ? uint(compound_species_count_i) : 0u;
    uint max_particle_count = max(base_count, compound_count);
    if (id >= max_particle_count) return;

    uint total_basic_particles = base_count * basic_species_count;
    uint total_species_count = basic_species_count + compound_species_count;

    // Default simulation parameters (currently not provided by push constants).
    float dt = 0.5;
    float damping = clamp(params.damping, 0.0, 1.0);
    float basic_interaction_radius = max(params.basic_interaction_radius, 1.0);
    float compound_interaction_radius = max(params.compound_interaction_radius, 1.0);
    float mixed_interaction_radius = max(basic_interaction_radius, compound_interaction_radius);
    float basic_collision_radius = max(params.basic_particle_radius, 0.5);
    float compound_collision_radius = max(params.compound_particle_radius, 0.5);
    float collision_strength = 3.0;
    float force_softening = max(params.soften, 0.0001);
    float max_force = max(params.max_force, 0.0001);
    float basic_max_velocity = max(params.basic_particle_radius * 30.0, 20.0);
    float compound_max_velocity = max(params.compound_particle_radius * 30.0, 20.0);

    if (id < compound_count && compound_particle_is_exist_buffer.data[id] == 1) {
        float remain_life = compound_particle_lifetime_buffer.data[id] - dt;
        compound_particle_lifetime_buffer.data[id] = remain_life;
        if (remain_life <= 0.0) {
            vec2 dead_pos = compound_particle_pos_buffer.data[id].v;
            vec2 dead_vel = compound_particle_vel_buffer.data[id].v;

            for (uint bs = 0u; bs < basic_species_count; bs++) {
                uint component_index = id * basic_species_count + bs;
                int basic_index = compound_particle_component_buffer.data[component_index];
                if (basic_index >= 0 && uint(basic_index) < total_basic_particles) {
                    basic_particle_is_exist_buffer.data[basic_index] = 1;
                    vec2 spawn_offset = random_dir(id, bs) * max(params.basic_particle_radius * 1.2, 1.0);
                    basic_particle_pos_buffer.data[basic_index].v = dead_pos + spawn_offset;
                    basic_particle_vel_buffer.data[basic_index].v = dead_vel;
                }
                compound_particle_component_buffer.data[component_index] = -1;
            }

            compound_particle_is_exist_buffer.data[id] = 0;
            compound_particle_lifetime_buffer.data[id] = 0.0;
        }
    }

    if (id < base_count) {
        for (uint species = 0u; species < basic_species_count; species++) {
            uint index = id * basic_species_count + species;
            if (index >= total_basic_particles) continue;
            if (basic_particle_is_exist_buffer.data[index] == 0) continue;

            vec2 pos = basic_particle_pos_buffer.data[index].v;
            vec2 vel = basic_particle_vel_buffer.data[index].v;
            vec2 force = vec2(0.0);

            // Basic <-> Basic
            for (uint j = 0u; j < total_basic_particles; j++) {
                if (j == index) continue;
                if (basic_particle_is_exist_buffer.data[j] == 0) continue;

                vec2 other_pos = basic_particle_pos_buffer.data[j].v;
                uint other_species = j % basic_species_count;
                vec2 r = other_pos - pos;
                float dist = length(r);

                if (dist > 0.0001) {
                    vec2 dir = r / dist;

                    if (dist < basic_interaction_radius) {
                        uint matrix_idx = species * total_species_count + other_species;
                        float f = particle_interaction_matrix_buffer_2.data[matrix_idx];
                        float distance_ratio = particle_interaction_matrix_buffer_1.data[matrix_idx];
                        force += dir * apply_force(distance_ratio, f, dist, force_softening, max_force);
                    }

                    float min_dist = basic_collision_radius * 2.0;
                    if (dist < min_dist) {
                        float penetration = min_dist - dist;
                        float f = penetration * collision_strength;
                        force -= dir * apply_force(1.0 ,f, dist, force_softening, max_force);
                    }
                } else {
                    vec2 dir = random_dir(index, j);
                    float f = collision_strength * basic_collision_radius;
                    force -= dir * apply_force(1.0 ,f, 0.001, force_softening, max_force);
                }
            }

            // Basic <-> Compound
            for (uint cj = 0u; cj < compound_count; cj++) {
                if (compound_particle_is_exist_buffer.data[cj] == 0) continue;

                int compound_species = compound_species_buffer.data[cj];
                if (compound_species < 0 || uint(compound_species) >= compound_species_count) continue;

                vec2 other_pos = compound_particle_pos_buffer.data[cj].v;
                uint other_global_species = basic_species_count + uint(compound_species);
                vec2 r = other_pos - pos;
                float dist = length(r);

                if (dist > 0.0001) {
                    vec2 dir = r / dist;

                    if (dist < mixed_interaction_radius) {
                        uint matrix_idx = species * total_species_count + other_global_species;
                        float f = particle_interaction_matrix_buffer_2.data[matrix_idx];
                        float distance_ratio = particle_interaction_matrix_buffer_1.data[matrix_idx];
                        force += dir * apply_force(distance_ratio, f, dist, force_softening, max_force);
                    }

                    float min_dist = basic_collision_radius + compound_collision_radius;
                    if (dist < min_dist) {
                        float penetration = min_dist - dist;
                        float f = penetration * collision_strength;
                        force -= dir * apply_force(1.0, f, dist, force_softening, max_force);
                    }
                } else {
                    vec2 dir = random_dir(index, total_basic_particles + cj);
                    float f = collision_strength * (basic_collision_radius + compound_collision_radius) * 0.5;
                    force -= dir * apply_force(1.0, f, 0.001, force_softening, max_force);
                }
            }

            vel += force * dt;
            vel *= damping;

            float speed = length(vel);
            if (speed > basic_max_velocity) {
                vel = vel / speed * basic_max_velocity;
            }

            pos += vel * dt;

            basic_particle_pos_buffer.data[index].v = pos;
            basic_particle_vel_buffer.data[index].v = vel;
        }
    }

    if (id < compound_count && compound_particle_is_exist_buffer.data[id] == 1) {
        int self_compound_species = compound_species_buffer.data[id];
        if (self_compound_species >= 0 && uint(self_compound_species) < compound_species_count) {
            vec2 pos = compound_particle_pos_buffer.data[id].v;
            vec2 vel = compound_particle_vel_buffer.data[id].v;
            vec2 force = vec2(0.0);
            uint self_global_species = basic_species_count + uint(self_compound_species);

            // Compound <-> Basic
            for (uint j = 0u; j < total_basic_particles; j++) {
                if (basic_particle_is_exist_buffer.data[j] == 0) continue;

                vec2 other_pos = basic_particle_pos_buffer.data[j].v;
                uint other_species = j % basic_species_count;
                vec2 r = other_pos - pos;
                float dist = length(r);

                if (dist > 0.0001) {
                    vec2 dir = r / dist;

                    if (dist < mixed_interaction_radius) {
                        uint matrix_idx = self_global_species * total_species_count + other_species;
                        float f = particle_interaction_matrix_buffer_2.data[matrix_idx];
                        float distance_ratio = particle_interaction_matrix_buffer_1.data[matrix_idx];
                        force += dir * apply_force(distance_ratio, f, dist, force_softening, max_force);
                    }

                    float min_dist = basic_collision_radius + compound_collision_radius;
                    if (dist < min_dist) {
                        float penetration = min_dist - dist;
                        float f = penetration * collision_strength;
                        force -= dir * apply_force(1.0, f, dist, force_softening, max_force);
                    }
                } else {
                    vec2 dir = random_dir(total_basic_particles + id, j);
                    float f = collision_strength * (basic_collision_radius + compound_collision_radius) * 0.5;
                    force -= dir * apply_force(1.0, f, 0.001, force_softening, max_force);
                }
            }

            // Compound <-> Compound
            for (uint cj = 0u; cj < compound_count; cj++) {
                if (cj == id) continue;
                if (compound_particle_is_exist_buffer.data[cj] == 0) continue;

                int other_compound_species = compound_species_buffer.data[cj];
                if (other_compound_species < 0 || uint(other_compound_species) >= compound_species_count) continue;

                vec2 other_pos = compound_particle_pos_buffer.data[cj].v;
                uint other_global_species = basic_species_count + uint(other_compound_species);
                vec2 r = other_pos - pos;
                float dist = length(r);

                if (dist > 0.0001) {
                    vec2 dir = r / dist;

                    if (dist < compound_interaction_radius) {
                        uint matrix_idx = self_global_species * total_species_count + other_global_species;
                        float f = particle_interaction_matrix_buffer_2.data[matrix_idx];
                        float distance_ratio = particle_interaction_matrix_buffer_1.data[matrix_idx];
                        force += dir * apply_force(distance_ratio, f, dist, force_softening, max_force);
                    }

                    float min_dist = compound_collision_radius * 2.0;
                    if (dist < min_dist) {
                        float penetration = min_dist - dist;
                        float f = penetration * collision_strength;
                        force -= dir * apply_force(1.0, f, dist, force_softening, max_force);
                    }
                } else {
                    vec2 dir = random_dir(total_basic_particles + id, total_basic_particles + cj);
                    float f = collision_strength * compound_collision_radius;
                    force -= dir * apply_force(1.0, f, 0.001, force_softening, max_force);
                }
            }

            vel += force * dt;
            vel *= damping;

            float speed = length(vel);
            if (speed > compound_max_velocity) {
                vel = vel / speed * compound_max_velocity;
            }

            pos += vel * dt;

            compound_particle_pos_buffer.data[id].v = pos;
            compound_particle_vel_buffer.data[id].v = vel;

            if (basic_species_count > 0u && basic_species_count <= MAX_BASIC_SPECIES && compound_species_count > 0u) {
                float ratio_sum = 0.0;
                for (uint rs = 0u; rs < compound_species_count; rs++) {
                    ratio_sum += max(compound_species_ratio_buffer.data[rs], 0.0);
                }

                for (uint target_species = 0u; target_species < compound_species_count; target_species++) {
                    uint map_index = uint(self_compound_species) * compound_species_count + target_species;
                    if (synthesis_map_buffer.data[map_index] == 0) continue;

                    float target_ratio = max(compound_species_ratio_buffer.data[target_species], 0.0);
                    if (target_ratio <= 0.0) continue;

                    float normalized_sum = max(ratio_sum, 0.0001);
                    uint target_cap = uint(floor(float(compound_count) * target_ratio / normalized_sum));
                    if (target_cap == 0u) {
                        target_cap = 1u;
                    }

                    uint current_target_count = 0u;
                    for (uint ci = 0u; ci < compound_count; ci++) {
                        if (compound_particle_is_exist_buffer.data[ci] == 0) continue;
                        if (compound_species_buffer.data[ci] == int(target_species)) {
                            current_target_count++;
                        }
                    }
                    if (current_target_count >= target_cap) continue;

                    int claimed_basic_indices[MAX_BASIC_SPECIES];
                    for (uint bs = 0u; bs < MAX_BASIC_SPECIES; bs++) {
                        claimed_basic_indices[bs] = -1;
                    }

                    bool can_synthesize = true;
                    bool has_required_basic = false;

                    for (uint bs = 0u; bs < basic_species_count; bs++) {
                        uint recipe_index = target_species * basic_species_count + bs;
                        if (synthesis_matrix_buffer.data[recipe_index] == 0) continue;

                        has_required_basic = true;
                        int found_basic_index = -1;

                        for (uint particle_id = 0u; particle_id < base_count; particle_id++) {
                            uint basic_index = particle_id * basic_species_count + bs;
                            if (basic_particle_is_exist_buffer.data[basic_index] == 0) continue;

                            vec2 basic_pos = basic_particle_pos_buffer.data[basic_index].v;
                            if (length(basic_pos - pos) <= params.synthesis_radius) {
                                found_basic_index = int(basic_index);
                                break;
                            }
                        }

                        if (found_basic_index < 0) {
                            can_synthesize = false;
                            break;
                        }

                        int claim_prev = atomicCompSwap(basic_particle_is_exist_buffer.data[found_basic_index], 1, 0);
                        if (claim_prev != 1) {
                            can_synthesize = false;
                            break;
                        }

                        claimed_basic_indices[bs] = found_basic_index;
                    }

                    if (!can_synthesize || !has_required_basic) {
                        for (uint bs = 0u; bs < basic_species_count; bs++) {
                            int claimed = claimed_basic_indices[bs];
                            if (claimed >= 0) basic_particle_is_exist_buffer.data[claimed] = 1;
                        }
                        continue;
                    }

                    int spawn_slot = -1;
                    for (uint ci = 0u; ci < compound_count; ci++) {
                        int exist_prev = atomicCompSwap(compound_particle_is_exist_buffer.data[ci], 0, 1);
                        if (exist_prev == 0) {
                            spawn_slot = int(ci);
                            break;
                        }
                    }

                    if (spawn_slot < 0) {
                        for (uint bs = 0u; bs < basic_species_count; bs++) {
                            int claimed = claimed_basic_indices[bs];
                            if (claimed >= 0) basic_particle_is_exist_buffer.data[claimed] = 1;
                        }
                        continue;
                    }

                    vec2 spawn_dir = random_dir(id, target_species + 10000u);
                    vec2 spawn_pos = pos + spawn_dir * max(params.compound_particle_radius * 1.5, 1.0);
                    float init_speed = compound_initial_velocity_buffer.data[target_species];
                    float init_lifetime = compound_max_lifetime_by_species_buffer.data[target_species];

                    compound_species_buffer.data[spawn_slot] = int(target_species);
                    compound_particle_pos_buffer.data[spawn_slot].v = spawn_pos;
                    compound_particle_vel_buffer.data[spawn_slot].v = spawn_dir * init_speed;
                    compound_particle_lifetime_buffer.data[spawn_slot] = init_lifetime;

                    for (uint bs = 0u; bs < basic_species_count; bs++) {
                        uint component_index = uint(spawn_slot) * basic_species_count + bs;
                        compound_particle_component_buffer.data[component_index] = claimed_basic_indices[bs];
                    }

                    break;
                }
            }
        }
    }
}

void draw_texture() {
    uint id = gl_GlobalInvocationID.x;

    uint stride = gl_NumWorkGroups.x * gl_WorkGroupSize.x;
    if (stride == 0u) return;

    uint basic_count = uint(params.basic_particle_count);
    uint basic_species_count = uint(params.basic_particle_species_count);
    uint total_basic_particles = basic_count * basic_species_count;

    // Basic particle rendering: iterate with invocation stride to avoid depending on fixed dispatch size.
    for (uint particle_id = id; particle_id < basic_count; particle_id += stride) {
        for (uint species = 0u; species < basic_species_count; species++) {
            uint index = particle_id * basic_species_count + species;
            if (index >= total_basic_particles) continue;
            if (basic_particle_is_exist_buffer.data[index] == 0) continue;

            vec2 curr_pos = basic_particle_pos_buffer.data[index].v;
            vec3 color = get_species_color(int(species));

            vec2 rel = curr_pos - vec2(params.camera_center_x, params.camera_center_y);
            rel *= params.zoom;
            vec2 screen_pos = rel + vec2(params.image_size * 0.5);

            float draw_size = max(params.basic_particle_radius * params.zoom, 1.0);
            if (screen_pos.x < -draw_size || screen_pos.x >= params.image_size + draw_size ||
                screen_pos.y < -draw_size || screen_pos.y >= params.image_size + draw_size) {
                continue;
            }

            draw_circle(screen_pos, draw_size, vec4(color, 1.0));
        }
    }

    uint compound_max_count = uint(params.compound_particle_max_count);
    int compound_species_count = int(params.compound_particle_species_count);

    // Compound particle rendering: species comes from compound_species_buffer; skip invalid values.
    for (uint compound_id = id; compound_id < compound_max_count; compound_id += stride) {
        if (compound_particle_is_exist_buffer.data[compound_id] == 0) {
            continue;
        }

        int compound_species = compound_species_buffer.data[compound_id];
        if (compound_species < 0 || compound_species >= compound_species_count) {
            continue;
        }

        vec2 curr_pos = compound_particle_pos_buffer.data[compound_id].v;
        vec3 color = get_species_color(int(compound_species));

        vec2 rel = curr_pos - vec2(params.camera_center_x, params.camera_center_y);
        rel *= params.zoom;
        vec2 screen_pos = rel + vec2(params.image_size * 0.5);

        float draw_size = max(params.compound_particle_radius * params.zoom, 1.0);
        if (screen_pos.x < -draw_size || screen_pos.x >= params.image_size + draw_size ||
            screen_pos.y < -draw_size || screen_pos.y >= params.image_size + draw_size) {
            continue;
        }

        draw_circle(screen_pos, draw_size, vec4(color, 1.0));
    }
}

// The code we want to execute in each invocation
void main() {
    if(params.mode == 0.0){
        run_sim();
        return;
    }
    if(params.mode == 1.0){
        draw_texture();
        return;
    }
}