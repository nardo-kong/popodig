shader_type canvas_item;
varying vec2 point;
void vertex(){point=(MODEL_MATRIX*vec4(VERTEX,0.,1.)).xy;}
float grain(vec2 p){
	vec3 a=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	a+=dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}
void fragment(){
	vec2 p=floor(point*1.7);
	float fine=grain(p);
	float coarse=grain(floor(p/3.));
	float patch=grain(floor((p+vec2(3.*sin(p.y*.13),sin(p.x*.12)*2.))/9.));
	vec3 dye=COLOR.rgb;
	if(COLOR.a>.98 && COLOR.r>COLOR.b && COLOR.r<.82){
		float warm=step(.999,COLOR.a);
		vec3 base=mix(vec3(.20,.105,.074),vec3(.428,.241,.138),warm);
		float n=(fine-.5)*.26+(coarse-.5)*.22+(patch-.5)*.18;
		dye=mix(base*(1.+n),COLOR.rgb,.13);
	}
	if(COLOR.a>.94 && COLOR.a<.975){
		float lum=dot(COLOR.rgb,vec3(.30,.59,.11));
		vec2 q=p/16.; q.x+=.34*q.y;
		float a=3.; float b=3.; float face=0.;
		for(int j=-1;j<=1;j++){for(int i=-1;i<=1;i++){
			vec2 k=floor(q)+vec2(float(i),float(j));
			vec2 delta=k+.18+.64*vec2(grain(k),grain(k+31.))-q;
			float dist=dot(delta,delta);
			if(dist<a){b=a;a=dist;face=grain(k+9.);}else{b=min(b,dist);}
		}}
		float edge=b-a;
		dye=vec3(.43,.51,.61)*(.48+.8*lum+.25*face+.13*fine);
		if(edge<.07)dye*=.44;else if(edge<.14)dye+=vec3(.15,.16,.17);
		COLOR.a=1.;
	}
	COLOR.rgb=dye;
}
