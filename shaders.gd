extends RefCounted
## All shaders live here as strings (no import step needed, nothing to go wrong in CI).

const COMMON := """
float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
// Bump mapping from any height value, no tangents needed (Mikkelsen)
vec3 bump_normal(vec3 n, vec3 p, float h, float s) {
	vec3 dpx = dFdx(p);
	vec3 dpy = dFdy(p);
	float dhx = dFdx(h);
	float dhy = dFdy(h);
	vec3 r1 = cross(dpy, n);
	vec3 r2 = cross(n, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	return normalize(abs(det) * n - s * grad);
}
"""

# ---------------------------------------------------------------- terrain (snow / mud / rock)
const TERRAIN := """
shader_type spatial;
uniform sampler2D noise_a : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_b : repeat_enable, filter_linear_mipmap;
uniform vec3 snow_col : source_color = vec3(0.83, 0.87, 0.94);
uniform vec3 shade_col : source_color = vec3(0.56, 0.62, 0.78);
uniform vec3 dirt_col : source_color = vec3(0.07, 0.058, 0.055);
uniform vec3 rock_col : source_color = vec3(0.12, 0.125, 0.14);
uniform float bump = 0.3;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
//COMMON//
void fragment() {
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	float a1 = texture(noise_a, p * 0.0125).r;
	float a2 = texture(noise_a, p * 0.047 + 11.3).r;
	float a3 = texture(noise_b, p * 0.085).r;
	float a4 = texture(noise_b, p * 0.33 + 4.7).r;
	float dirt = COLOR.r;
	float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
	float rockm = smoothstep(0.30, 0.55, slope + (a2 - 0.5) * 0.3);
	float alt = smoothstep(60.0, 260.0, wpos.y);
	rockm = clamp(rockm - alt * 0.45 * (1.0 - smoothstep(0.5, 0.75, slope)), 0.0, 1.0);
	float dm = smoothstep(0.30, 0.62, dirt + (a3 - 0.5) * 0.55);
	vec3 snow = mix(shade_col, snow_col, smoothstep(0.22, 0.78, a1 * 0.6 + a2 * 0.4));
	snow *= 0.86 + 0.24 * a3 + 0.08 * a4;
	vec3 alb = mix(snow, dirt_col * (0.55 + 1.0 * a3) , dm * 0.94);
	alb = mix(alb, rock_col * (0.5 + 1.1 * a2) * (0.7 + 0.6 * a4), rockm);
	ALBEDO = alb;
	float h = a2 * 0.5 + a3 * 0.38 + a4 * 0.12;
	float fade = 1.0 - smoothstep(25.0, 110.0, dist);
	vec3 n = bump_normal(normalize(wnrm), wpos, h, bump * fade);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = mix(mix(0.62, 0.92, rockm), 0.32, dm * 0.55);
	SPECULAR = mix(0.5, 0.3, rockm);
	// glittering snow crystals
	vec3 V = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float sp = hash21(floor(p * 38.0) + floor(V.xz * 3.0) * 1.7);
	float spark = step(0.9972, sp) * (1.0 - dm) * (1.0 - rockm) * (1.0 - smoothstep(5.0, 30.0, dist));
	EMISSION = vec3(0.85, 0.93, 1.0) * spark * 1.1;
}
"""

# ---------------------------------------------------------------- generic prop (wood, stone, bark, needles...) with snow on top
const PROP := """
shader_type spatial;
uniform vec3 base_col : source_color = vec3(0.2, 0.13, 0.08);
uniform vec3 col2 : source_color = vec3(0.07, 0.045, 0.03);
uniform sampler2D tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D tex2 : repeat_enable, filter_linear_mipmap;
uniform vec2 uv_scale = vec2(0.35, 3.0);
uniform float tri = 0.0;
uniform float tri_scale = 0.6;
uniform float snow = 1.0;
uniform float snow_min = 0.55;
uniform vec3 snow_col : source_color = vec3(0.78, 0.85, 0.96);
uniform float rough = 0.88;
uniform float metal = 0.0;
uniform float bump = 0.05;
uniform float sway = 0.0;
uniform float emit = 0.0;
uniform float vcol_mix = 1.0;
varying vec3 wpos;
varying vec3 wnrm;
varying vec3 lpos;
varying vec3 lnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (sway > 0.0) {
		float k = sway * max(VERTEX.y, 0.0);
		VERTEX.x += sin(TIME * 1.3 + wpos.x * 0.45 + wpos.z * 0.3) * k * 0.1;
		VERTEX.z += cos(TIME * 1.1 + wpos.z * 0.4) * k * 0.06;
	}
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	lpos = VERTEX;
	lnrm = NORMAL;
}
//COMMON//
void fragment() {
	float dist = length(VERTEX);
	float t1;
	float t2;
	if (tri > 0.5) {
		vec3 b = abs(lnrm);
		b /= (b.x + b.y + b.z + 0.0001);
		vec3 q = lpos * tri_scale;
		t1 = texture(tex, q.zy).r * b.x + texture(tex, q.xz).r * b.y + texture(tex, q.xy).r * b.z;
		t2 = texture(tex2, q.zy * 2.3).r * b.x + texture(tex2, q.xz * 2.3).r * b.y + texture(tex2, q.xy * 2.3).r * b.z;
	} else {
		vec2 uv = UV * uv_scale;
		t1 = texture(tex, uv).r;
		t2 = texture(tex2, uv * 1.9 + 0.37).r;
	}
	vec3 vc = mix(vec3(1.0), COLOR.rgb, vcol_mix);
	vec3 alb = mix(col2, base_col, smoothstep(0.25, 0.75, t1)) * (0.6 + 0.8 * t2) * vc;
	float ao = COLOR.a;
	float up = normalize(wnrm).y;
	float sn = snow * smoothstep(snow_min - 0.14, snow_min + 0.1, up + (t2 - 0.5) * 0.55 + (t1 - 0.5) * 0.2);
	alb = mix(alb, snow_col * (0.85 + 0.25 * t2), sn);
	ALBEDO = alb * mix(1.0, ao, 0.85);
	float h = t1 * 0.6 + t2 * 0.4;
	float bf = bump * (1.0 - smoothstep(12.0, 45.0, dist)) * (1.0 - sn * 0.8);
	vec3 n = normalize(wnrm);
	if (bf > 0.0001) {
		n = bump_normal(n, wpos, h, bf);
	}
	if (!FRONT_FACING) {
		n = -n;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = mix(rough, 0.82, sn);
	METALLIC = metal * (1.0 - sn);
	SPECULAR = mix(0.45, 0.3, sn);
	EMISSION = base_col * emit * (0.7 + 0.5 * t2);
}
"""

# ---------------------------------------------------------------- blood on the ground
const BLOOD := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D tex : repeat_enable, filter_linear_mipmap;
uniform float seed = 0.0;
uniform float stretch = 1.0;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	p.y /= stretch;
	float n1 = texture(tex, UV * 1.3 + seed).r;
	float n2 = texture(tex, UV * 3.7 + seed * 2.3).r;
	float r = length(p);
	float body = 1.0 - smoothstep(0.35 + n1 * 0.3, 0.75 + n1 * 0.35, r + (n2 - 0.5) * 0.35);
	float drops = step(0.78, texture(tex, UV * 6.0 + seed * 5.0).r) * (1.0 - smoothstep(0.55, 1.0, r)) * 0.9;
	float a = clamp(body + drops, 0.0, 1.0);
	float thick = clamp(body * 1.2 + n2 * 0.3, 0.0, 1.0);
	ALBEDO = mix(vec3(0.16, 0.012, 0.012), vec3(0.06, 0.004, 0.006), thick);
	ALPHA = a * 0.93;
	ROUGHNESS = 0.14;
	SPECULAR = 0.9;
}
"""

# ---------------------------------------------------------------- footprints pressed into the snow
const PRINT := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
float sdf_ell(vec2 p, vec2 c, vec2 r) {
	return length((p - c) / r) - 1.0;
}
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float heel = sdf_ell(p, vec2(0.0, 0.52), vec2(0.5, 0.36));
	float ball = sdf_ell(p, vec2(0.0, -0.28), vec2(0.62, 0.62));
	float d = min(heel, ball);
	float inside = 1.0 - smoothstep(-0.25, 0.08, d);
	float rim = smoothstep(0.0, 0.25, d) * (1.0 - smoothstep(0.25, 0.7, d));
	ALBEDO = mix(vec3(0.62, 0.7, 0.86), vec3(0.2, 0.25, 0.36), inside);
	ALPHA = clamp(inside * 0.7 + rim * 0.22, 0.0, 1.0);
	ROUGHNESS = 0.95;
}
"""

# ---------------------------------------------------------------- sky (overcast twilight, moon behind clouds, dawn glow)
const SKY := """
shader_type sky;
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform vec3 top_col : source_color = vec3(0.04, 0.055, 0.095);
uniform vec3 mid_col : source_color = vec3(0.13, 0.17, 0.25);
uniform vec3 hor_col : source_color = vec3(0.28, 0.34, 0.43);
uniform vec3 moon_dir = vec3(0.35, 0.42, 0.83);
uniform float dawn = 0.0;
uniform float storm = 0.0;
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 top = mix(top_col, vec3(0.18, 0.27, 0.42), dawn);
	vec3 mid = mix(mid_col, vec3(0.42, 0.48, 0.58), dawn);
	vec3 hor = mix(hor_col, vec3(0.78, 0.60, 0.52), dawn * dawn);
	float up = clamp(h, 0.0, 1.0);
	vec3 col = mix(hor, mid, smoothstep(0.0, 0.32, up));
	col = mix(col, top, smoothstep(0.2, 0.95, up));
	float cov = 0.0;
	if (h > -0.03) {
		vec2 p = d.xz / (max(h, 0.0) + 0.3);
		vec2 w = vec2(TIME * 0.006, TIME * 0.0025);
		float c = texture(clouds, p * 0.2 + w).r * 0.55 + texture(clouds, p * 0.5 + w * 2.0 + 3.1).r * 0.3 + texture(clouds, p * 1.3 + w * 4.0).r * 0.15;
		cov = smoothstep(0.36 - storm * 0.1, 0.74, c) * smoothstep(-0.03, 0.2, h);
		vec3 ccol = mix(col * 0.5, hor * 1.1, smoothstep(0.3, 0.9, c));
		ccol = mix(ccol, mid * 1.4, 0.25);
		col = mix(col, ccol, cov * 0.9);
	}
	float md = max(dot(d, normalize(moon_dir)), 0.0);
	float moon = pow(md, 900.0) * 3.0 + pow(md, 60.0) * 0.18 + pow(md, 6.0) * 0.06;
	col += vec3(0.62, 0.72, 1.0) * moon * (1.0 - cov * 0.8) * (1.0 - dawn);
	if (h < 0.0) {
		col = mix(col, hor, smoothstep(0.0, -0.08, h));
	}
	COLOR = col;
}
"""

# ---------------------------------------------------------------- screen post-process (grade, vignette, grain, frost, damage)
const POST := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float cold = 0.0;
uniform float hurt = 0.0;
uniform float fade = 0.0;
uniform float grain = 0.028;
uniform float vig = 0.55;
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	c.x *= 1.35;
	float r = length(c);
	float ca = 0.0012 + r * 0.0035 + cold * 0.002 + hurt * 0.004;
	vec3 col;
	col.r = texture(screen_tex, uv + (uv - 0.5) * ca).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - (uv - 0.5) * ca).b;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col *= mix(vec3(0.92, 0.98, 1.08), vec3(1.07, 1.0, 0.93), smoothstep(0.18, 0.7, lum));
	float v = 1.0 - smoothstep(0.28, 0.95, r);
	col *= mix(1.0, v, vig);
	// frost creeping in from the edges when freezing
	if (cold > 0.01) {
		float n = vnoise(uv * vec2(14.0, 8.0)) * 0.55 + vnoise(uv * vec2(40.0, 22.0)) * 0.3 + vnoise(uv * 110.0) * 0.15;
		float edge = smoothstep(0.18, 0.75, r + (n - 0.5) * 0.35 - cold * 0.28);
		col = mix(col, vec3(0.72, 0.84, 0.96) * (0.55 + 0.6 * n), clamp(edge * cold * 0.95, 0.0, 0.9));
	}
	if (hurt > 0.01) {
		float e = smoothstep(0.15, 0.85, r);
		col = mix(col, vec3(0.5, 0.02, 0.02), e * hurt * 0.85);
		col *= 1.0 - hurt * 0.15;
	}
	col += (hash(uv * vec2(1280.0, 720.0) + fract(TIME) * 91.7) - 0.5) * grain;
	col = mix(col, vec3(0.0), fade);
	COLOR = vec4(col, 1.0);
}
"""


static func make(src: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = src.replace("//COMMON//", COMMON)
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


static func double_sided(src: String) -> String:
	return src.replace("shader_type spatial;", "shader_type spatial;\nrender_mode cull_disabled;")
