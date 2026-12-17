shader_type canvas_item;
// Replaces the four reserved greys in team-coloured art with shades of the
// team colour. Any other colour is left alone. Keys (see docs/ASSETS.md):
//   #5a5a5a shadow   #8a8a8a mid   #b4b4b4 light   #dcdcdc highlight

uniform vec4 team_color : source_color = vec4(0.25, 0.72, 1.0, 1.0);

varying vec4 vertex_color;

void vertex() {
	vertex_color = COLOR;
}

bool is_key(vec3 c, float grey) {
	return distance(c, vec3(grey / 255.0)) < 0.012;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 t = team_color.rgb;
	if (is_key(c.rgb, 90.0)) {
		c.rgb = t * 0.45;
	} else if (is_key(c.rgb, 138.0)) {
		c.rgb = t * 0.72;
	} else if (is_key(c.rgb, 180.0)) {
		c.rgb = t;
	} else if (is_key(c.rgb, 220.0)) {
		c.rgb = mix(t, vec3(1.0), 0.45);
	}
	COLOR = c * vertex_color;
}
