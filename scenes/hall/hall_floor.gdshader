shader_type spatial;

// Parquet floor with explicit tiling — the plane's 0..1 UVs are scaled by the
// room size so one baked tile lands at a constant real-world scale.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec2 tiling = vec2(7.0, 5.7);
uniform float roughness_val : hint_range(0.0, 1.0) = 0.55;

void fragment() {
	ALBEDO = texture(albedo_tex, UV * tiling).rgb;
	ROUGHNESS = roughness_val;
	METALLIC = 0.0;
}