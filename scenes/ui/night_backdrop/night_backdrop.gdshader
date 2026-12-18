shader_type canvas_item;

// The night hall: one dark room, a bank of three lamps above, a soft pool
// of light where the title sits, and corners that fall into shadow.
// UV space is aspect-corrected so the pools stay round at 16:9.
void fragment() {
	vec2 p = UV * vec2(1.7778, 1.0);
	vec3 night = vec3(0.0392, 0.0353, 0.0314);
	vec3 lamp = vec3(0.9098, 0.8510, 0.6902);
	vec3 col = night;
	// The lamp bank: one soft pool under each shade.
	col += lamp * 0.13 * smoothstep(0.30, 0.0, distance(p, vec2(0.5926, 0.13)));
	col += lamp * 0.13 * smoothstep(0.30, 0.0, distance(p, vec2(0.8889, 0.13)));
	col += lamp * 0.13 * smoothstep(0.30, 0.0, distance(p, vec2(1.1852, 0.13)));
	// The title pool: warmer and wider, centered on the menu column.
	col += lamp * 0.085 * smoothstep(0.55, 0.0, distance(p, vec2(0.8889, 0.35)));
	float d_edge = distance(UV, vec2(0.5));
	col *= 1.0 - 0.38 * smoothstep(0.42, 0.98, d_edge);
	COLOR = vec4(col, 1.0);
}