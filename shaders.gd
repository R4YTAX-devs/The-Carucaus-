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
	float dirt = COLOR.r;
	float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
	float rockm = smoothstep(0.30, 0.55, slope + (a2 - 0.5) * 0.3);
	float alt = smoothstep(60.0, 260.0, wpos.y);
	rockm = clamp(rockm - alt * 0.45 * (1.0 - smoothstep(0.5, 0.75, slope)), 0.0, 1.0);
	float dm = smoothstep(0.30, 0.62, dirt + (a3 - 0.5) * 0.55);
	vec3 snow = mix(shade_col, snow_col, smoothstep(0.22, 0.78, a1 * 0.6 + a2 * 0.4));
	snow *= 0.88 + 0.26 * a3;
	vec3 alb = mix(snow, dirt_col * (0.55 + 1.0 * a3) , dm * 0.94);
	alb = mix(alb, rock_col * (0.5 + 1.1 * a2) * (0.75 + 0.5 * a3), rockm);
	ALBEDO = alb;
	float h = a2 * 0.55 + a3 * 0.45;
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

# ---------------------------------------------------------------- sky (moonlit snowstorm: layered clouds with silver edges, stars in the gaps, hazy moon)
const SKY := """
shader_type sky;
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform vec3 moon_dir = vec3(0.35, 0.42, 0.83);
uniform float dawn = 0.0;
uniform float storm = 0.5;
float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}
void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	float up = clamp(h, 0.0, 1.0);
	float night = 1.0 - dawn;
	vec3 zen = mix(vec3(0.010, 0.017, 0.042), vec3(0.14, 0.22, 0.36), dawn);
	vec3 mid = mix(vec3(0.045, 0.070, 0.125), vec3(0.36, 0.43, 0.55), dawn);
	vec3 hor = mix(vec3(0.150, 0.195, 0.270), vec3(0.82, 0.64, 0.54), dawn * dawn);
	vec3 col = mix(hor, mid, smoothstep(0.0, 0.30, up));
	col = mix(col, zen, smoothstep(0.18, 0.95, up));
	vec3 md = normalize(moon_dir);
	float mdot = max(dot(d, md), 0.0);
	col += vec3(0.30, 0.40, 0.62) * (pow(mdot, 6.0) * 0.07 + pow(mdot, 28.0) * 0.12) * night;
	if (!AT_CUBEMAP_PASS) {
		float cov = 0.0;
		float dens = 0.0;
		if (h > -0.04) {
			vec2 p = d.xz / (max(h, 0.0) + 0.22);
			vec2 w = vec2(TIME * 0.0045, TIME * 0.0018);
			float c1 = texture(clouds, p * 0.14 + w).r;
			float c2 = texture(clouds, p * 0.38 + w * 1.8 + 3.1).r;
			float c3 = texture(clouds, p * 0.95 + w * 3.2 + 7.7).r;
			float c = c1 * 0.52 + c2 * 0.32 + c3 * 0.16;
			c = clamp((c - 0.5) * 2.1 + 0.5, 0.0, 1.0);
			vec2 toward = normalize(md.xz + vec2(0.0001));
			float c1m = texture(clouds, (p + toward * 0.12) * 0.14 + w).r;
			float lit = clamp((c1 - c1m) * 4.0 + 0.5, 0.0, 1.0);
			dens = smoothstep(0.30 - storm * 0.08, 0.78, c);
			cov = dens * smoothstep(-0.02, 0.16, h);
			vec3 dark = mix(vec3(0.020, 0.030, 0.052), vec3(0.30, 0.30, 0.36), dawn);
			vec3 silver = mix(vec3(0.20, 0.26, 0.38), vec3(0.95, 0.72, 0.58), dawn);
			float edge = (1.0 - dens) * 0.8 + 0.2;
			float k = clamp(lit * (0.25 + 0.75 * edge) * (0.35 + 0.65 * mdot * mdot * night + dawn), 0.0, 1.0);
			vec3 ccol = mix(dark, silver, k);
			ccol = mix(ccol, hor * 0.9, 0.25 * (1.0 - up));
			ccol += vec3(0.45, 0.55, 0.80) * pow(mdot, 16.0) * 0.30 * (1.0 - dens * 0.6) * night;
			col = mix(col, ccol, cov * 0.94);
		}
		float starvis = night * smoothstep(0.02, 0.25, h) * (1.0 - cov);
		if (starvis > 0.01) {
			vec3 sp = d * 110.0;
			vec3 cell = floor(sp);
			vec3 f = fract(sp) - 0.5;
			float r = hash13(cell);
			if (r > 0.975) {
				vec3 o = vec3(hash13(cell + 1.7), hash13(cell + 5.3), hash13(cell + 9.1)) - 0.5;
				float dd = length(f - o * 0.7);
				float st = smoothstep(0.17, 0.0, dd) * (0.35 + 0.65 * fract(r * 71.0));
				st *= 0.75 + 0.25 * sin(TIME * (2.0 + r * 3.0) + r * 40.0);
				col += vec3(0.8, 0.88, 1.0) * st * 1.3 * starvis;
			}
		}
		float disc = smoothstep(0.99975, 0.99985, mdot);
		col += vec3(0.78, 0.86, 1.0) * disc * 3.0 * (1.0 - cov * 0.88) * night;
		col += vec3(0.50, 0.62, 0.90) * pow(mdot, 400.0) * 0.5 * night * (1.0 - cov * 0.6);
	}
	if (h < 0.0) {
		col = mix(col, hor * 0.9, smoothstep(0.0, -0.08, h));
	}
	COLOR = col;
}
"""

# ---------------------------------------------------------------- snowflakes (billboarded, soft, never smaller than ~1.5 px, lit by the fire)
const SNOW := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D flake_tex : filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(0.80, 0.86, 1.0);
uniform float base_size = 0.03;
uniform float alpha = 0.85;
uniform float min_px = 0.0032;
uniform float flutter = 0.14;
uniform float fade_near = 0.35;
uniform float fade_far0 = 14.0;
uniform float fade_far1 = 24.0;
uniform vec3 fire_pos = vec3(0.0, 0.0, 6.0);
uniform float fire_k = 1.0;
varying float v_a;
varying vec3 v_tint;
void vertex() {
	float r = fract(sin(float(INSTANCE_ID) * 12.9898) * 43758.5453);
	float r2 = fract(r * 17.317);
	vec3 wp = MODEL_MATRIX[3].xyz;
	float pscale = length(MODEL_MATRIX[0].xyz);
	float t = TIME * (0.7 + r * 0.9);
	wp += vec3(sin(t * 1.3 + r * 40.0), sin(t * 0.9 + r2 * 30.0) * 0.35, cos(t * 1.1 + r2 * 50.0)) * flutter * (0.3 + r2);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	float dist = length(wp - cam);
	float wsize = base_size * pscale;
	float want = max(wsize, dist * min_px);
	float life = INSTANCE_CUSTOM.y;
	float fade = smoothstep(0.0, 0.07, life) * (1.0 - smoothstep(0.9, 1.0, life));
	float energy = clamp((wsize * wsize) / (want * want), 0.14, 1.0);
	v_a = alpha * energy * fade * smoothstep(fade_near * 0.5, fade_near * 2.2, dist) * (1.0 - smoothstep(fade_far0, fade_far1, dist));
	float fd = length(wp - fire_pos);
	float glow = exp(-fd / 7.5) * fire_k;
	v_tint = mix(tint, vec3(1.0, 0.62, 0.30), clamp(glow * 0.9, 0.0, 0.85)) * (1.0 + glow * 2.6);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(wp, 1.0));
	VERTEX *= want;
}
void fragment() {
	float a = texture(flake_tex, UV).a * v_a;
	ALBEDO = v_tint;
	ALPHA = a;
}
"""

# ---------------------------------------------------------------- screen overlay (vignette, frost, damage, fade). Reads no screen texture, so it is cheap on phones.
const POST := """
shader_type canvas_item;
uniform float cold = 0.0;
uniform float hurt = 0.0;
uniform float fade = 0.0;
uniform float vig = 0.5;
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
vec4 over(vec4 top, vec4 bot) {
	float a = top.a + bot.a * (1.0 - top.a);
	vec3 c = (top.rgb * top.a + bot.rgb * bot.a * (1.0 - top.a)) / max(a, 0.0001);
	return vec4(c, a);
}
void fragment() {
	vec2 uv = UV;
	vec2 c = uv - 0.5;
	c.x *= 1.35;
	float r = length(c);
	vec4 o = vec4(0.0, 0.0, 0.0, smoothstep(0.30, 0.98, r) * vig);
	if (cold > 0.01) {
		float n = vnoise(uv * vec2(14.0, 8.0)) * 0.65 + vnoise(uv * vec2(42.0, 24.0)) * 0.35;
		float edge = smoothstep(0.18, 0.75, r + (n - 0.5) * 0.35 - cold * 0.28);
		o = over(vec4(vec3(0.72, 0.84, 0.96) * (0.55 + 0.6 * n), clamp(edge * cold * 0.95, 0.0, 0.9)), o);
	}
	if (hurt > 0.01) {
		o = over(vec4(0.5, 0.02, 0.02, smoothstep(0.15, 0.85, r) * hurt * 0.85 + hurt * 0.1), o);
	}
	o = over(vec4(0.0, 0.0, 0.0, fade), o);
	COLOR = o;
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
