shader_type canvas_item;

// The night-photo grade: a soft vignette into near-black green corners and a
// faint animated film grain. Pure overlay — it darkens toward the edges and
// never touches the table centre, and it lives on a layer under the HUD.

uniform float vignette_strength : hint_range(0.0, 1.0, 0.5) = 0.5;
uniform float grain_amount : hint_range(0.0, 0.2, 0.05) = 0.05;
uniform vec3 vignette_color = vec3(0.004, 0.010, 0.009);
uniform vec3 grain_tint = vec3(0.55, 0.62, 0.58);

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 c = (UV - 0.5) * vec2(1.7778, 1.0);
	float d = length(c);
	float a_v = smoothstep(0.42, 0.98, d) * vignette_strength;
	float g = hash21(UV * vec2(1733.0, 977.0) + fract(TIME) * vec2(61.7, 43.1)) - 0.5;
	float a_g = abs(g) * grain_amount * 2.0;
	float a = clamp(a_v + a_g, 0.0, 1.0);
	vec3 col = (vignette_color * a_v + grain_tint * a_g) / max(a, 0.0001);
	COLOR = vec4(col, a);
}