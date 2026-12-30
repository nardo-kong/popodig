shader_type canvas_item;
varying vec2 point;
varying float layer;
void vertex(){layer=COLOR.a;point=(MODEL_MATRIX*vec4(VERTEX,0.,1.)).xy;}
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
	// Use the vertex tag, independent of transparent pixels in the atlas.
	float warm=step(.999,layer);
	vec3 base=mix(vec3(.196,.104,.077),vec3(.415,.231,.139),warm);
	float fleck=grain(floor((p+vec2(8.,0.))/2.));
	float n=(fine-.5)*.17+(coarse-.5)*.20+(patch-.5)*.25;
	n+=warm*(step(.94,fleck)*.24-step(fleck,.07)*.22);
	vec3 dye=base*(1.+n);
	if(layer<.98){
		float lum=.35;
		vec2 q=p/16.; q.x+=.34*q.y;
		float a=3.; float b=3.; float face=0.;
		for(int j=-1;j<=1;j++){for(int i=-1;i<=1;i++){
			vec2 k=floor(q)+vec2(float(i),float(j));
			vec2 delta=k+.18+.64*vec2(grain(k),grain(k+31.))-q;
			float dist=dot(delta,delta);
			if(dist<a){b=a;a=dist;face=grain(k+9.);}else{b=min(b,dist);}
		}}
		float edge=b-a;
		dye=vec3(.39,.435,.49)*(.48+.8*lum+.25*face+.13*fine);
		if(edge<.07)dye*=.62;else if(edge<.14)dye+=vec3(.085,.082,.08);
		COLOR.a=1.;
	}
	COLOR=vec4(dye,1.);
}
