shader_type spatial;
render_mode unshaded,cull_disabled;
void vertex(){
	VERTEX.y *= .84+.16*sin(TIME*2.+UV.y*.6);
}
void fragment(){
	float drop = sin(UV.x*116.-TIME*17.+UV.y);
	ALBEDO = mix(vec3(.45,.69,.84),vec3(1.,.92,.75),drop*.5+.5);
	ALPHA = .77+.22*drop;
}
