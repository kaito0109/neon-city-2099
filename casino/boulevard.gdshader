shader_type spatial;
varying vec2 street;
void vertex(){
	street = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
}
float hash(vec2 p){
	vec3 v=fract(p.xyx*vec3(.1031,.103,.0973));
	v+=dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}
void fragment(){
	vec2 p=street;
	float grain=hash(floor(p*48.));
	float edge=abs(p.y-22.);
	float wet=sin(p.x*3.+sin(p.y*9.))*.13+grain*.22;
	vec3 surface=vec3(.102,.126,.16);
	if(edge>3.4){
		vec2 tile=fract(p*vec2(1.,2.));
		surface=vec3(.28,.3,.34)*(.6+.4*step(.025,min(tile.x,tile.y)));
		if(abs(edge-4.12)<.15){surface=vec3(.85,.54,.11)*(.7+.3*step(.45,fract(p.y*22.)));}
		if(edge<3.68 && fract(p.x*.2)<.15){surface=vec3(.05+.18*step(.75,fract(p.x*17.)));}
	}else if((abs(p.x-28.)<2. && fract(p.y*1.25)<.56) || abs(edge-3.2)<.05 || (edge<.044 && fract(p.x*.32)<.56 && abs(p.x-28.)>2.2)){
		surface=vec3(.72,.74,.77);
	}
	ALBEDO=surface*(.72+grain*.34);
	ROUGHNESS=.18+wet;
	METALLIC=.22;
	float glint=pow(max(0.,sin(p.x*1.27+wet*.9)),8.);
	EMISSION=surface*.16+mix(vec3(1.,.19,.08),vec3(1.,.58,.24),UV.y)*(glint+.13)*(.05+wet)*smoothstep(0.,4.,edge);
}
