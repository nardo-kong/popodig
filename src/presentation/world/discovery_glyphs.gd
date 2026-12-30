class_name DiscoveryGlyphs
extends RefCounted

# Paint the same small clusters in the earth, the guide and the tooltip.
const MARKS = {
	"food":["......oo.",".....ohl.","oo..ohml.","ohholml..",".ommlo...","...ol....","...ol....","..omlo...","........."],
	"material":[".....o...","..o..h...","..h.ml..o",".lm.m..ml",".m..ho.h.",".ho.l.ml.","..l.l.m..","..m...o..","........."],
	"stone":[".........","...ooo...","..ohhmo..",".ohmmml..",".ommmlo..","..oll.oho","......olm",".oh......","........."],
	"ore":[".........",".....oo..","....ohmo.","..o.omlo.",".oho.oo..",".omlo..h.","..oo..om.",".........","........."],
	"collectible":["....l....","....m..h.","....h....","...mhm...",".lmhhhl..","...mhm...","..l.h....",".h..m....","....l...."]
}
const PALETTES = {
	"food":["5c421d","817735","a6ab42","e2da74"],
	"material":["66351c","ac6735","d99852","ffe096"],
	"stone":["483431","756560","ab9e8b","e6d5ba"],
	"ore":["602f23","ab562d","e48040","ffc36d"],
	"collectible":["81421e","d08737","f8c455","fff6bb"]
}

static func draw_mark(canvas: CanvasItem, kind: String, center: Vector2, scale_value: float = 1.0, alpha: float = 1.0) -> void:
	var pixels: Array = MARKS.get(kind,MARKS.stone)
	var ramp: Array = PALETTES.get(kind,PALETTES.stone)
	var size := .91 * scale_value
	for y in pixels.size():
		for x in pixels[y].length():
			var tone := "olmh".find(pixels[y][x])
			if tone < 0: continue
			var corner := center + Vector2(x-4.5,y-4.5)*size
			canvas.draw_rect(Rect2(corner,Vector2.ONE*size),Color(ramp[tone],alpha))
