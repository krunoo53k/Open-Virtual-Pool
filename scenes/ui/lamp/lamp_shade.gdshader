shader_type canvas_item;

// One hanging billiard lamp: a canopy and cord at the ceiling, a metal
// shade with a brass rim and a soft sheen, a warm tube bulb with a hot
// core, and the spill of light it throws into the room. Drawn in lamp
// pixels on a 112x110 rect so every lamp is identical and asset-free.

float sd_round_box(vec2 p, vec2 half_size, float radius) {
	vec2 d = abs(p) - half_size + vec2(radius);
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - radius;
}

void fragment() {
	vec2 px = UV * vec2(112.0, 110.0);
	vec3 brass = vec3(0.478, 0.353, 0.204);
	vec3 shade_dark = vec3(0.075, 0.170, 0.122);
	vec3 shade_felt = vec3(0.180, 0.361, 0.263);
	vec3 bulb_warm = vec3(0.9098, 0.8510, 0.6902);

	vec3 acc = vec3(0.0);
	float alpha = 0.0;

	// Light spill: a soft ellipse below the bulb, faded before the edges.
	float spill_d = length((px - vec2(56.0, 86.0)) / vec2(74.0, 32.0));
	float spill_a = 0.20 * (1.0 - smoothstep(0.25, 1.0, spill_d));
	spill_a *= 1.0 - smoothstep(40.0, 55.0, abs(px.x - 56.0));
	spill_a *= 1.0 - smoothstep(96.0, 108.0, px.y);
	acc = mix(acc, bulb_warm, spill_a);
	alpha = spill_a + alpha * (1.0 - spill_a);

	// Canopy plate where the cord meets the ceiling.
	float canopy_a = 1.0 - smoothstep(-0.8, 0.8,
		sd_round_box(px - vec2(56.0, 1.5), vec2(6.0, 1.5), 1.0));
	acc = mix(acc, brass, canopy_a);
	alpha = canopy_a + alpha * (1.0 - canopy_a);

	// Cord down to the shade.
	float cord_a = (1.0 - smoothstep(0.6, 1.6, abs(px.x - 56.0))) * step(px.y, 60.0);
	cord_a *= 0.85;
	acc = mix(acc, brass, cord_a);
	alpha = cord_a + alpha * (1.0 - cord_a);

	// Shade: rounded box, dark at the top, felt-lit at the bottom, with
	// one soft diagonal sheen so the metal reads as metal.
	float shade_sd = sd_round_box(px - vec2(56.0, 68.0), vec2(56.0, 9.0), 6.0);
	float shade_a = 1.0 - smoothstep(-0.8, 0.8, shade_sd);
	float grad = clamp((px.y - 59.0) / 18.0, 0.0, 1.0);
	vec3 shade_col = mix(shade_dark, shade_felt, grad);
	// The bulb washes warm light up the shade's lower half.
	shade_col = mix(shade_col, bulb_warm * 0.38, smoothstep(0.55, 1.0, grad) * 0.55);
	float sheen = 1.0 - smoothstep(0.0, 10.0, abs(px.x - 56.0 - (px.y - 68.0) * 1.2));
	shade_col += vec3(0.04, 0.048, 0.04) * sheen;
	acc = mix(acc, shade_col, shade_a);
	alpha = shade_a + alpha * (1.0 - shade_a);

	// Brass rim along the shade's bottom edge.
	float rim_a = smoothstep(74.6, 75.4, px.y) * (1.0 - smoothstep(76.2, 77.0, px.y));
	rim_a *= shade_a;
	acc = mix(acc, brass * 1.2, rim_a);
	alpha = rim_a + alpha * (1.0 - rim_a);

	// Tube bulb: warm strip with a hot core along its center.
	float bulb_sd = sd_round_box(px - vec2(56.0, 80.5), vec2(42.0, 3.0), 2.5);
	float bulb_a = 1.0 - smoothstep(-0.8, 0.8, bulb_sd);
	vec3 bulb_col = mix(bulb_warm, bulb_warm * 1.25,
		1.0 - smoothstep(0.0, 2.0, abs(px.y - 80.5)));
	acc = mix(acc, bulb_col, bulb_a * 0.95);
	alpha = bulb_a * 0.95 + alpha * (1.0 - bulb_a * 0.95);

	COLOR = vec4(acc, alpha);
}