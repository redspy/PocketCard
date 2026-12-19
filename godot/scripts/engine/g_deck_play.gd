class_name GDeckPlay
extends RefCounted
## 덱 전용 두는 법 (어려움 AI 만, Godot 전용). 내 카드에서 덱을 알아보고, 할 말이 있을 때만 수를 돌려준다 (null = GBot 의 일반 규칙).
##   giratina  : 큐아링을 바꿔 가며 로스트존 쌓기 → 미라주게이트 → 로스트임팩트·스타레퀴엠·로스트마인
##   gholdengo : 패에 기본 에너지를 모아 골드러시를 필요한 장수만큼만, 솔록·루나톤으로 드로우

const MARKS := {
	"기라티나 V": "giratina", "기라티나 VSTAR": "giratina", "큐아링": "giratina", "아크로마의 실험": "giratina",
	"타부자고 ex": "gholdengo", "모으령": "gholdengo", "루나톤": "gholdengo",
}
const SWITCHES := ["교체카트", "포켓몬 교체", "동굴탈출로프"]
const GUSTS := ["보스의 지령", "프라임 캐처"]
const IMPACT := ["G", "P", "C"]
const E_TYPE := { "기본 풀 에너지": "G", "기본 초 에너지": "P", "기본 물 에너지": "W" }

# ───────────── 도우미 ─────────────

## 내가 볼 수 있는 내 카드로 덱을 알아본다 ("" = 전용 규칙 없음)
static func pilot(bc: Dictionary, me: Dictionary) -> String:
	for s in _slots(me):
		for c in (s.stack if s.get("stack") != null else []):
			var k := _mark(bc, c)
			if k != "":
				return k
	for z in [me.hand, me.discard, me.lost]:
		for c in (z if z != null else []):
			var k := _mark(bc, c)
			if k != "":
				return k
	return ""

static func _mark(bc: Dictionary, c) -> String:
	var d = GBot.card(bc, c.get("code")) if c is Dictionary else null
	return MARKS.get(d.name, "") if d != null else ""

static func _slots(p: Dictionary) -> Array:
	var out: Array = [p.active]
	out.append_array(p.bench)
	return out.filter(func(s): return s != null)

static func _name(bc: Dictionary, s) -> String:
	var d = GBot.top(bc, s)
	return d.name if d != null else ""

static func _names(bc: Dictionary, cards) -> Dictionary:
	var out := {}
	for c in (cards if cards != null else []):
		var d = GBot.card(bc, c.code)
		if d != null:
			out[d.name] = out.get(d.name, 0) + 1
	return out

static func _field(bc: Dictionary, me: Dictionary) -> Dictionary:
	var out := {}
	for s in _slots(me):
		var nm := _name(bc, s)
		out[nm] = out.get(nm, 0) + 1
	return out

## 기본 에너지의 타입 (아니면 "")
static func _basic(d) -> String:
	if d == null or d.kind != "energy":
		return ""
	var en = d.get("energy")
	return str(en.type) if en != null and GCore.truthy(en.get("basic")) and GCore.truthy(en.get("type")) else ""

static func _basics(bc: Dictionary, cards) -> int:
	return (cards if cards != null else []).filter(func(c): return GDeckPlay._basic(GBot.card(bc, c.code)) != "").size()

static func _prizes_left(p: Dictionary) -> int:
	return p.prizes.filter(func(x): return GCore.truthy(x)).size()

## 로스트존 장수로 달라지는 기술의 데미지 (-1 = 해당 없음). GBot.estimate 가 전용 규칙이 켜진 쪽(me.pilot)에만 씀
static func special_damage(me: Dictionary, nm: String) -> int:
	match nm:
		"스타레퀴엠":
			return 990 if me.lost.size() >= 10 and not GCore.truthy(me.get("vstarUsed")) else 0
		"로스트마인":
			return 120 if me.lost.size() >= 10 else 0
		"어비스시크":
			return 5
		"월광수리검":
			return 90
	return -1

## 에너지를 다 치르고 쓸 수 있는가 (윽우지: 로스트존 4장부터 공짜)
static func ready(bc: Dictionary, me: Dictionary, s, cost: Array) -> bool:
	if _name(bc, s) == "윽우지" and me.lost.size() >= 4:
		return true
	return GBot.missing(bc, s, cost).is_empty()

## 이 포켓몬이 배틀에 있으면 지금 쓸 수 있는 가장 센 기술의 데미지
static func hit(bc: Dictionary, me: Dictionary, opp: Dictionary, s) -> int:
	var pk = GBot._pk(GBot.top(bc, s))
	if pk == null:
		return 0
	var best := 0
	for i in pk.attacks.size():
		if not ready(bc, me, s, pk.attacks[i].cost):
			continue
		if pk.attacks[i].nameJa == "コスモビーム" and not _field(bc, me).has("루나톤"):
			continue
		best = maxi(best, GBot.estimate(bc, me, opp, s, i))
	return best

## 공격하러 나설 값어치: 쓰러뜨리면 크게, 프라이즈를 적게 주는 쪽을 조금 더
static func _fighter(bc: Dictionary, me: Dictionary, opp: Dictionary, s) -> float:
	if s == null:
		return 0.0
	var h := hit(bc, me, opp, s)
	if h < 30:
		return 0.0
	var v := float(mini(h, 400))
	if GBot.canKo(h, opp.active):
		v = 1000.0
	return maxf(1.0, v - 40.0 * GCore.prizeValue(GBot.top(bc, s)) + minf(30.0, GBot.remain(s) / 10.0))

static func _best_fighter(bc: Dictionary, me: Dictionary, opp: Dictionary) -> Dictionary:
	var out := { "s": null, "v": 0.0 }
	for s in me.bench:
		var v := _fighter(bc, me, opp, s)
		if v > out.v:
			out = { "s": s, "v": v }
	return out

## 판세 점수에 더할 값 (GHardBot.evaluate)
static func bonus(bc: Dictionary, me: Dictionary) -> float:
	match str(me.get("pilot", "")):
		"giratina":
			var n: int = me.lost.size()
			return 45.0 * mini(n, 10) + (60.0 if n >= 4 else 0.0) + (80.0 if n >= 7 else 0.0) + (120.0 if n >= 10 else 0.0)
		"gholdengo":
			return 22.0 * mini(_basics(bc, me.hand), 7)
	return 0.0

## 행동의 카드 이름
static func _cn(bc: Dictionary, me: Dictionary, a: Dictionary) -> String:
	var iid = a.get("card")
	for h in (me.hand if me.hand != null else []):
		if h.iid == iid:
			var d = GBot.card(bc, h.code)
			return d.name if d != null else ""
	return ""

static func _find(acts: Array, kind: String, f = null):
	for a in acts:
		if a.kind == kind and (f == null or f.call(a)):
			return a
	return null

## 점수가 floor_v 보다 크고 가장 높은 것 (같으면 앞의 것)
static func _best(xs: Array, f: Callable, floor_v := 0.0):
	var out = null
	var bv := floor_v
	for x in xs:
		var v: float = f.call(x)
		if v > bv:
			bv = v
			out = x
	return out

static func _ability(bc: Dictionary, me: Dictionary, opp: Dictionary, acts: Array, ja: String):
	return _find(acts, "ability", func(a):
		var pk = GBot._pk(GBot.top(bc, GBot.slotBySid(me, opp, a.get("target"))))
		return not GCore.truthy(a.input.get("tool")) and pk != null and pk.abilities.size() > 0 and pk.abilities[0].nameJa == ja)

static func _card_act(bc: Dictionary, me: Dictionary, acts: Array, names: Array):
	for nm in names:
		var m = _find(acts, "trainer", func(a): return GDeckPlay._cn(bc, me, a) == nm)
		if m != null:
			return m
	return null

static func _ko_prize(bc: Dictionary, me: Dictionary, opp: Dictionary, s, t) -> int:
	if t == null:
		return 0
	var o := opp.duplicate()
	o.active = t
	return int(GCore.prizeValue(GBot.top(bc, t))) if GBot.canKo(hit(bc, me, o, s), t) else 0

## 끌어내면 지금 배틀의 것보다 프라이즈를 더 얻는가 (나설 포켓몬 s 기준)
static func _gust(bc: Dictionary, me: Dictionary, opp: Dictionary, acts: Array, s, names: Array):
	var m = _card_act(bc, me, acts, names)
	if s == null or m == null:
		return null
	var now := _ko_prize(bc, me, opp, s, opp.active)
	return m if opp.bench.any(func(b): return GDeckPlay._ko_prize(bc, me, opp, s, b) > now) else null

## 로스트마인(카운터 12개)으로 얻을 수 있는 프라이즈 (남은 HP 가 적은 것부터)
static func _mine_prizes(bc: Dictionary, opp: Dictionary) -> int:
	var left := 120
	var got := 0
	for s in GCore.stable_sort(_slots(opp), func(a, b): return GBot.remain(a) - GBot.remain(b)):
		if GBot.remain(s) <= left:
			left -= GBot.remain(s)
			got += int(GCore.prizeValue(GBot.top(bc, s)))
	return got

## 쓸 기술: 쓰러뜨리는 것 중 손해가 적은 것, 없으면 가장 센 것
static func _attack(bc: Dictionary, me: Dictionary, opp: Dictionary, acts: Array):
	var pk = GBot._pk(GBot.top(bc, me.active))
	if pk == null:
		return null
	return _best(acts.filter(func(a): return a.kind == "attack"), func(a):
		var i: int = int(a.input.index)
		if i >= pk.attacks.size():
			return 0.5
		var nm: String = pk.attacks[i].nameJa
		var e := GBot.estimate(bc, me, opp, me.active, i)
		if nm == "어비스시크":
			return 45.0 if me.deckCount > 10 else 1.0
		if nm == "ちいさなおつかい":
			return 60.0 if me.deckCount > 6 else 1.0
		if nm == "로스트마인" and GDeckPlay._mine_prizes(bc, opp) > 0:
			return 1000.0 + 100.0 * GDeckPlay._mine_prizes(bc, opp)
		if GBot.canKo(e, opp.active):
			var waste := 60.0 if nm == "스타레퀴엠" else (30.0 if nm == "로스트임팩트" else 0.0)
			return 1000.0 - waste + 100.0 * GCore.prizeValue(GBot.top(bc, opp.active))
		return e + 0.1)

# ───────────── 들머리 ─────────────

static func move(bc: Dictionary, view: Dictionary, me: Dictionary, opp: Dictionary, req, n: int):
	var k := str(me.get("pilot", ""))
	if req != null:
		return _choice(bc, k, me, opp, req, view)
	var acts: Array = (view.actions if view.get("actions") != null else []).filter(func(a): return a.kind != "concede")
	if acts.is_empty() or n > 60:
		return null
	var m = _giratina(bc, me, opp, acts) if k == "giratina" else _gholdengo(bc, me, opp, acts)
	return GBot.strip(m) if m != null else null

# ───────────── 기라티나 ─────────────

static func _is_gira(nm: String) -> bool:
	return nm == "기라티나 V" or nm == "기라티나 VSTAR"

static func _giras(field: Dictionary) -> int:
	return field.get("기라티나 V", 0) + field.get("기라티나 VSTAR", 0)

## 에너지 타입 t ("" = 특수) 를 s 에 붙이는 값어치
static func _gira_need(bc: Dictionary, me: Dictionary, s, t: String) -> float:
	var nm := _name(bc, s)
	var act: bool = is_same(s, me.active)
	if _is_gira(nm):
		var need := GBot.missing(bc, s, IMPACT)
		if not (need.has(t) or need.has("C")):
			return 0.0
		return 100.0 - 18.0 * need.size() + (12.0 if nm == "기라티나 VSTAR" else 0.0) + (4.0 if act else 0.0) + (10.0 if need.has(t) else 0.0)
	if nm == "깜까미" and t == "P" and me.lost.size() >= 7 and GBot.units(bc, s).is_empty():
		return 88.0
	if nm == "큐아링" and act and GBot.units(bc, s).is_empty():
		return 35.0 if t == "W" else 30.0   # 후퇴해서 다음 큐아링·공격수로
	return 0.0

## 카드 이름의 값어치 (have = 이미 손에 있는 수)
static func _gira_want(bc: Dictionary, me: Dictionary, nm: String, have: Dictionary, field: Dictionary) -> float:
	var lost: int = me.lost.size()
	var dup: int = have.get(nm, 0)
	var v: int = field.get("기라티나 V", 0)
	var giras := _giras(field)
	match nm:
		"아크로마의 실험":
			return 92.0 - 35.0 * dup - (30.0 if me.deckCount < 10 else 0.0)
		"미라주게이트":
			return (88.0 if lost >= 5 else (72.0 if lost >= 2 else 50.0)) - 30.0 * dup
		"기라티나 VSTAR":
			return (90.0 if v > dup else (35.0 if giras > 0 else 60.0)) - 25.0 * dup
		"기라티나 V":
			return (86.0 if giras == 0 else (58.0 if giras == 1 else 20.0)) - 40.0 * dup
		"큐아링":
			var c: int = field.get(nm, 0)
			return (80.0 if c == 0 else (66.0 if c == 1 else 25.0)) - 25.0 * dup - (30.0 if lost >= 10 else 0.0)
		"교체카트", "포켓몬 교체", "동굴탈출로프":
			return 68.0 - 14.0 * (have.get("교체카트", 0) + have.get("포켓몬 교체", 0) + have.get("동굴탈출로프", 0))
		"윽우지":
			return 70.0 if field.get(nm, 0) + dup == 0 else 0.0
		"깜까미":
			return (72.0 if lost >= 7 else 32.0) if field.get(nm, 0) + dup == 0 else 5.0
		"배틀VIP패스":
			return 96.0 - 30.0 * dup if me.turns <= 1 and me.bench.size() < 4 else 1.0
		"네스트볼":
			return (62.0 if me.bench.size() < 4 else 12.0) - 25.0 * dup
		"보스의 지령":
			return 56.0 - 30.0 * dup
		"기본 풀 에너지", "기본 초 에너지":
			var t: String = E_TYPE[nm]
			var need: bool = _slots(me).any(func(s): return GDeckPlay._is_gira(GDeckPlay._name(bc, s)) and GBot.missing(bc, s, IMPACT).has(t))
			return (64.0 if need else 36.0) - 22.0 * dup
		"제트 에너지":
			return 52.0 - 20.0 * dup
		"기본 물 에너지":
			return 28.0 - 14.0 * dup
		"포켓기어3.0", "모야모":
			return 34.0 - 15.0 * dup
		"찬란한 개굴닌자":
			return 40.0 if field.get(nm, 0) + dup == 0 else 0.0
		"원규":
			return 30.0
		"로스트스위퍼":
			return 26.0
		"대단한낚싯대":
			return 24.0
	return 15.0 - 5.0 * dup

## 패의 교체 카드 수
static func _switch_cards(bc: Dictionary, me: Dictionary) -> int:
	var have := _names(bc, me.hand)
	var t := 0
	for nm in SWITCHES:
		t += have.get(nm, 0)
	return t

## 이번 차례 꽃고르기를 아직 안 쓴 벤치의 큐아링
static func _fresh(bc: Dictionary, me: Dictionary) -> Array:
	return me.bench.filter(func(s): return GDeckPlay._name(bc, s) == "큐아링" and not GCore.truthy(s.get("abilityUsed")))

static func _giratina(bc: Dictionary, me: Dictionary, opp: Dictionary, acts: Array):
	var field := _field(bc, me)
	var have := _names(bc, me.hand)
	var act = me.active
	var lost: int = me.lost.size()
	var safe: bool = me.deckCount > 8
	var m = null
	# 1) 꽃고르기 (덱이 얇아도 로스트존이 4·7·10장이 되는 순간이면)
	if safe or (lost in [3, 6, 9] and me.deckCount > 3):
		m = _ability(bc, me, opp, acts, "꽃고르기")
		if m != null:
			return m
	# 2) 전개
	m = _card_act(bc, me, acts, ["배틀VIP패스", "네스트볼"] if me.bench.size() < 4 else ["배틀VIP패스"])
	if m != null:
		return m
	m = _best(acts.filter(func(a): return a.kind == "play"), func(a):
		var nm := GDeckPlay._cn(bc, me, a)
		if me.bench.size() >= me.benchMax - 1 and not (GDeckPlay._is_gira(nm) and GDeckPlay._giras(field) == 0):
			return 0.0
		return GDeckPlay._gira_want(bc, me, nm, {}, field) - (25.0 if me.bench.size() >= 2 else 0.0), 8.0)
	if m == null:
		m = _find(acts, "evolve")
	if m != null:
		return m
	if safe and (have.get("기본 물 에너지", 0) > 0 or have.get("기본 초 에너지", 0) + have.get("기본 풀 에너지", 0) + have.get("제트 에너지", 0) >= 3):
		m = _ability(bc, me, opp, acts, "숨겨진 수단")
		if m != null:
			return m
	# 3) 서포트: 끌어내 잡기 > 아크로마의 실험
	var act_v := _fighter(bc, me, opp, act)
	var bench_f := _best_fighter(bc, me, opp)
	var can_switch: bool = _switch_cards(bc, me) > 0 or _find(acts, "retreat") != null
	m = _gust(bc, me, opp, acts, bench_f.s if act_v < bench_f.v and can_switch else act, ["보스의 지령"])
	if m == null and me.deckCount > 9:
		m = _card_act(bc, me, acts, ["아크로마의 실험"])
	if m == null and have.get("아크로마의 실험", 0) == 0 and safe:
		m = _card_act(bc, me, acts, ["포켓기어3.0"])
	if m != null:
		return m
	# 4) 미라주게이트: 기라티나가 에너지를 기다릴 때
	if _slots(me).any(func(s): return GDeckPlay._is_gira(GDeckPlay._name(bc, s)) and not GBot.missing(bc, s, IMPACT).is_empty()):
		m = _card_act(bc, me, acts, ["미라주게이트"])
		if m != null:
			return m
	# 5) 큐아링 돌리기: 꽃고르기를 쓴 배틀 포켓몬을 아직 안 쓴 큐아링으로 (공격수에게 쓸 교체 1장은 남김)
	var sw = _card_act(bc, me, acts, SWITCHES)
	var fresh: Array = _fresh(bc, me).map(func(s): return s.sid)
	if act_v < 100.0 and safe and not fresh.is_empty() and (lost < 10 or bench_f.v <= 0.0):
		if sw != null and _switch_cards(bc, me) > (1 if bench_f.v > 100.0 else 0):
			return sw
		if bench_f.v <= 100.0 or sw != null:
			m = _find(acts, "retreat", func(a): return fresh.has(a.get("target")))
			if m != null:
				return m
	# 6) 에너지
	m = _best(acts.filter(func(a): return a.kind == "attach"), func(a):
		var s = GBot.slotBySid(me, opp, a.get("target"))
		var nm := GDeckPlay._cn(bc, me, a)
		if nm == "제트 에너지" and not is_same(s, act):
			# 붙이면 배틀로 나간다: 안 쓴 큐아링이나 이 한 장으로 싸울 수 있는 기라티나일 때만
			if act_v >= 100.0:
				return 0.0
			if fresh.has(s.sid):
				return 40.0 if safe else 0.0
			if GDeckPlay._is_gira(GDeckPlay._name(bc, s)) and GBot.missing(bc, s, IMPACT).size() > 1:
				return 0.0
		return GDeckPlay._gira_need(bc, me, s, E_TYPE.get(nm, "")))
	if m != null:
		return m
	# 7) 공격수로 바꾸기
	if bench_f.v > act_v * 1.3 + 20.0:
		m = _find(acts, "retreat", func(a): return a.get("target") == bench_f.s.sid)
		if m == null:
			m = sw
		if m != null:
			return m
	# 8) 나머지
	m = _card_act(bc, me, acts, ["정상으로 가는 눈길"])
	if m == null and _giras(field) + have.get("기라티나 V", 0) == 0:
		m = _card_act(bc, me, acts, ["히스이의 헤비볼"])
	if m == null and me.hand.size() <= 4:
		m = _card_act(bc, me, acts, ["원규", "모야모"] if safe else ["원규"])
	if m == null and (me.hand.size() >= 4 or lost in [3, 6, 9]):
		m = _card_act(bc, me, acts, ["로스트스위퍼"])
	if m == null and (me.deckCount <= 14 or _names(bc, me.discard).get("기라티나 V", 0) > 0):
		m = _card_act(bc, me, acts, ["대단한낚싯대"])
	if m == null:
		m = _attack(bc, me, opp, acts)
	return m if m != null else _find(acts, "endTurn")

# ───────────── 타부자고 ─────────────

static func _is_gold(nm: String) -> bool:
	return nm == "타부자고 ex" or nm == "모으령"

static func _needs_metal(bc: Dictionary, me: Dictionary) -> bool:
	return _slots(me).any(func(s): return GDeckPlay._is_gold(GDeckPlay._name(bc, s)) and not GBot.units(bc, s).has("M"))

static func _ghold_want(bc: Dictionary, me: Dictionary, nm: String, have: Dictionary, field: Dictionary) -> float:
	var dup: int = have.get(nm, 0)
	var gim: int = field.get("모으령", 0)
	var gold: int = gim + field.get("타부자고 ex", 0)
	var none: bool = field.get(nm, 0) + dup == 0
	var trash := _basics(bc, me.discard)
	match nm:
		"타부자고 ex":
			return (95.0 if gim > dup else 45.0) - 10.0 * dup
		"모으령":
			return (90.0 if gold == 0 else (74.0 if gold == 1 else 22.0)) - 25.0 * dup
		"솔록":
			return 88.0 if none else 8.0
		"루나톤":
			return 87.0 if none else 6.0
		"기본 강철 에너지":
			return 93.0 if dup == 0 and _needs_metal(bc, me) else 58.0
		"기본 격투 에너지":
			return 64.0 if dup == 0 else 57.0
		"기본 악 에너지":
			return 54.0
		"수퍼 에너지 회수":
			return (82.0 if trash >= 3 else 56.0) - 22.0 * dup
		"대지의 그릇":
			return 60.0 - 18.0 * dup
		"보스의 지령", "프라임 캐처":
			return 55.0 - 20.0 * dup
		"게노세크트 ex":
			return 50.0 if none and gim > have.get("타부자고 ex", 0) else 6.0
		"기로치 ex":
			return 40.0 if none else 4.0
		"페퍼":
			return 52.0 - 25.0 * dup
		"파이팅공":
			return 50.0 - 12.0 * dup
		"네스트볼", "절친 포핀", "보울마을":
			return (58.0 if me.bench.size() < 3 else 10.0) - 20.0 * dup
		"수련의 돌봄":
			return 48.0 if trash >= 2 else 14.0
		"풍선":
			return 34.0 - 20.0 * dup
		"오기머리띠":
			return 30.0
		"투로박사의 시나리오":
			return 24.0 - 10.0 * dup
	return 14.0 - 4.0 * dup

## 골드러시로 남은 HP 를 채우는 데 필요한 기본 에너지 수 (99 = 닿지 않음)
static func rush_need(bc: Dictionary, me: Dictionary, opp: Dictionary) -> int:
	var t = opp.active
	if t == null:
		return 0
	var pk = GBot._pk(GBot.top(bc, t))
	var band: bool = me.active != null and _names(bc, me.active.get("attached")).has("오기머리띠") and _prizes_left(me) > _prizes_left(opp)
	# 받는 쪽에 걸린 효과(데미지 -N 등)가 있으면 한 장 더
	var extra := 0 if (t.get("effects") if t.get("effects") != null else []).is_empty() else 1
	for n in range(1, 20):
		var dmg := 50 * n + (30 if band else 0)
		if pk != null and pk.get("weak") == "M":
			dmg *= 2
		if pk != null and pk.get("resist") == "M":
			dmg -= 30
		if dmg >= GBot.remain(t):
			return n + extra
	return 99

static func _gholdengo(bc: Dictionary, me: Dictionary, opp: Dictionary, acts: Array):
	var field := _field(bc, me)
	var have := _names(bc, me.hand)
	var act = me.active
	var safe: bool = me.deckCount > 7
	var gold: int = field.get("모으령", 0) + field.get("타부자고 ex", 0)
	var m = null
	# 1) 전개 → 진화 (배틀 포켓몬부터: 보너스 코인 2장)
	m = _best(acts.filter(func(a): return a.kind == "play"), func(a):
		var nm := GDeckPlay._cn(bc, me, a)
		var room: bool = me.bench.size() < me.benchMax - 1
		if nm == "기로치 ex":
			return 30.0 if room and GDeckPlay._prizes_left(opp) <= 5 else 0.0
		if nm == "이야후":
			return 10.0 if me.bench.is_empty() else 0.0
		return GDeckPlay._ghold_want(bc, me, nm, {}, field) if room or field.get(nm, 0) == 0 else 0.0, 9.0)
	if m == null:
		m = _find(acts, "evolve", func(a): return act != null and a.get("target") == act.sid)
	if m == null:
		m = _find(acts, "evolve")
	if m != null:
		return m
	if me.bench.size() < me.benchMax and (gold < 2 or not field.has("솔록") or not field.has("루나톤")):
		m = _card_act(bc, me, acts, ["절친 포핀", "네스트볼", "보울마을"] if gold < 3 else ["네스트볼", "보울마을"])
		if m == null and me.bench.size() < me.benchMax - 1:
			m = _find(acts, "stadium")
		if m != null:
			return m
	# 2) 드로우 특성 (덱이 얇으면 멈춤)
	if field.get("모으령", 0) > have.get("타부자고 ex", 0):
		m = _ability(bc, me, opp, acts, "メタルシグナル")
	if m == null and safe:
		m = _ability(bc, me, opp, acts, "さかてにとる")
	if m == null and safe:
		m = _ability(bc, me, opp, acts, "ボーナスコイン")
	if m == null and me.deckCount > 10:
		m = _ability(bc, me, opp, acts, "ルナサイクル")
	if m != null:
		return m
	# 3) 에너지: 강철은 타부자고 줄기에, 격투는 솔록 한 장까지. 나머지는 골드러시용으로 패에 남김
	var act_v := _fighter(bc, me, opp, act)
	var bench_f := _best_fighter(bc, me, opp)
	m = _best(acts.filter(func(a): return a.kind == "attach"), func(a):
		var s = GBot.slotBySid(me, opp, a.get("target"))
		var nm := GDeckPlay._name(bc, s)
		var c := GDeckPlay._cn(bc, me, a)
		var is_act: bool = is_same(s, act)
		var u := GBot.units(bc, s)
		if c == "기본 강철 에너지" and not u.has("M") and GDeckPlay._is_gold(nm):
			return (100.0 if nm == "타부자고 ex" else 70.0) + (20.0 if is_act else 0.0)
		if c == "기본 격투 에너지" and nm == "솔록" and u.is_empty():
			return 60.0 if is_act or not field.has("타부자고 ex") else 20.0
		if is_act and bench_f.v > act_v and GBot._nz(act.get("retreat")) == u.size() + 1:
			return 65.0   # 한 장만 더 있으면 후퇴해서 공격수로
		if is_act and nm == "모으령" and u.is_empty() and bench_f.v <= 0.0:
			return 40.0   # 작은 선물
		return 0.0)
	if m != null:
		return m
	# 4) 연료 모으기
	var trash := _basics(bc, me.discard)
	var need := rush_need(bc, me, opp)
	var fu := _basics(bc, me.hand)
	if trash >= 4 or (trash >= 2 and fu < need):
		m = _card_act(bc, me, acts, ["수퍼 에너지 회수"])
	if m == null and me.deckCount > 5 and (fu < maxi(need, 4) or _needs_metal(bc, me)):
		m = _card_act(bc, me, acts, ["대지의 그릇", "파이팅공"])
	if m != null:
		return m
	# 5) 끌어내 잡기, 서포트
	m = _gust(bc, me, opp, acts, bench_f.s if act_v < bench_f.v and _find(acts, "retreat") != null else act, GUSTS)
	if m == null and act != null and GBot._nz(act.get("hp")) > 0 and GBot.remain(act) * 5 <= int(act.hp) * 2 and bench_f.v >= 100.0:
		m = _card_act(bc, me, acts, ["투로박사의 시나리오"])   # 크게 다친 배틀 포켓몬을 거둬들임
	if m == null and trash >= 3 and fu < need:
		m = _card_act(bc, me, acts, ["수련의 돌봄"])
	if m == null and me.deckCount > 5:
		m = _card_act(bc, me, acts, ["페퍼"])
	if m != null:
		return m
	# 6) 도구
	m = _best(acts.filter(func(a): return a.kind == "tool"), func(a):
		var s = GBot.slotBySid(me, opp, a.get("target"))
		var nm := GDeckPlay._name(bc, s)
		match GDeckPlay._cn(bc, me, a):
			"풍선":
				return 60.0 if is_same(s, act) and nm != "솔록" else (40.0 if nm == "타부자고 ex" else 0.0)
			"오기머리띠":
				return 50.0 if nm == "타부자고 ex" else 0.0
			"용기의부적":
				return 40.0 if nm == "솔록" and is_same(s, act) else 0.0
		return 0.0)
	if m != null:
		return m
	# 7) 공격수로 바꾸기 → 기술
	if bench_f.v > act_v * 1.3 + 20.0:
		m = _find(acts, "retreat", func(a): return a.get("target") == bench_f.s.sid)
	if m == null:
		m = _attack(bc, me, opp, acts)
	if m == null:
		m = _card_act(bc, me, acts, ["수련의 돌봄"])
	return m if m != null else _find(acts, "endTurn")

# ───────────── 선택 요청 ─────────────

static func _want(bc: Dictionary, k: String, me: Dictionary, nm: String, have: Dictionary, field: Dictionary) -> float:
	return _gira_want(bc, me, nm, have, field) if k == "giratina" else _ghold_want(bc, me, nm, have, field)

## 버릴 때의 값어치: 같은 카드가 여러 장이면 싸게
static func _keep(bc: Dictionary, k: String, me: Dictionary, nm: String, have: Dictionary, field: Dictionary) -> float:
	var h := have.duplicate()
	h[nm] = maxi(0, h.get(nm, 1) - 1)
	return _want(bc, k, me, nm, h, field)

static func _res(req: Dictionary, picks: Array) -> Dictionary:
	return { "type": "choice", "requestId": req.id, "picks": picks }

static func _choice(bc: Dictionary, k: String, me: Dictionary, opp: Dictionary, req: Dictionary, view: Dictionary):
	var opts: Array = req.options
	var mn: int = GBot._nz(req.get("min"))
	var mx: int = mini(GBot._nz(req.get("max")), opts.size())
	var p := str(req.get("prompt", ""))
	if opts.is_empty():
		return null
	var code := {}
	for z in [me.hand, me.discard, req.get("cards")]:
		for c in (z if z is Array else []):
			code[str(c.iid)] = c.code
	var nm_of := func(o) -> String:
		var d = GBot.card(bc, code.get(str(o)))
		return d.name if d != null else ""
	var have := _names(bc, me.hand)
	var field := _field(bc, me)
	match str(req.kind):
		"chooseActive":
			var pri := { "큐아링": 9, "윽우지": 6, "솔록": 9, "모으령": 6, "루나톤": 5, "깜까미": 4, "기라티나 V": 3, "이야후": 2 }
			return _res(req, GCore.stable_sort(opts, func(a, b): return pri.get(nm_of.call(b), 0) - pri.get(nm_of.call(a), 0)).slice(0, 1))
		"promote":
			return _res(req, [_front(bc, k, me, opp, opts, false)])
		"pickSlot":
			return _pick_slot(bc, k, me, opp, req, p, view.turnPlayer == view.viewer)
		"pickCards":
			if GBot._payCost(p) >= 0:
				return null
			if p.contains("장당 50"):
				return _res(req, _rush_picks(bc, me, opp, opts, nm_of))
			if p.contains("내 필드의 에너지 2개"):
				return _res(req, _impact_picks(bc, me, opts))
			if p.contains("장을 트래쉬하세요") or p.contains("로스트존에 둘 패") or p.contains("트래쉬할 에너지를"):
				var cheap := GCore.stable_sort(opts, func(a, b):
					return signf(GDeckPlay._keep(bc, k, me, nm_of.call(a), have, field) - GDeckPlay._keep(bc, k, me, nm_of.call(b), have, field)))
				return _res(req, cheap.slice(0, mn))
			if p.contains("트래쉬할") or p.contains("도구 또는") or p.contains("되돌릴") or p.contains("진화시킬"):
				return null
			return _gain_cards(bc, k, me, req, p, opts, mn, mx, nm_of, have, field)
	return null

## 가져올 카드: 하나 고를 때마다 그 카드가 손(벤치)에 있다고 보고 다시 매김 (같은 카드만 고르지 않게)
static func _gain_cards(bc: Dictionary, k: String, me: Dictionary, req: Dictionary, p: String, opts: Array, mn: int, mx: int, nm_of: Callable, have: Dictionary, field: Dictionary):
	var h := have.duplicate()
	var fl := field.duplicate()
	var to_bench: bool = p.contains("벤치")
	var distinct: bool = p.contains("서로 다른 타입")
	var left := opts.duplicate()
	var picks: Array = []
	var seen := {}
	while picks.size() < mx and not left.is_empty():
		var bo = _best(left, func(o):
			var nm: String = nm_of.call(o)
			if distinct and seen.has(nm):
				return -9999.0
			return GDeckPlay._want(bc, k, me, nm, {} if to_bench or distinct else h, fl), -900.0)
		if bo == null:
			break
		var bn: String = nm_of.call(bo)
		if to_bench and picks.size() >= mn and _want(bc, k, me, bn, {}, fl) < 20.0:
			break
		picks.append(bo)
		left.erase(bo)
		seen[bn] = true
		if to_bench:
			fl[bn] = fl.get(bn, 0) + 1
		else:
			h[bn] = h.get(bn, 0) + 1
	return _res(req, picks) if picks.size() >= mn else null

static func _pick_slot(bc: Dictionary, k: String, me: Dictionary, opp: Dictionary, req: Dictionary, p: String, mid: bool):
	var opts: Array = req.options
	if p.contains("바꿀") and opts.all(func(o): return me.bench.any(func(s): return s.sid == o)):
		return _res(req, [_front(bc, k, me, opp, opts, mid)])
	if p.contains("60 데미지를 줄 내"):
		return _res(req, [GCore.stable_sort(opts, func(a, b): return GBot.remain(GBot.slotBySid(me, opp, b)) - GBot.remain(GBot.slotBySid(me, opp, a)))[0]])
	if p.contains("올릴 상대 포켓몬 (남은"):
		# 로스트마인: 남은 카운터로 쓰러뜨릴 수 있는 것부터, 없으면 가장 많이 다친 것
		var left := int(p.get_slice("(남은 ", 1)) * 10
		return _res(req, [_best(opts, func(o):
			var s = GBot.slotBySid(me, opp, o)
			var r := GBot.remain(s)
			if r <= 0:
				return -100.0
			return 1000.0 * GCore.prizeValue(GBot.top(bc, s)) - r if r <= left else 500.0 - r, -99999.0)])
	if k == "giratina" and p.contains("붙일 포켓몬") and req.get("cards") is Array and req.cards.size() > 0:
		var t := _basic(GBot.card(bc, req.cards[0].code))
		var tg = _best(opts, func(o): return GDeckPlay._gira_need(bc, me, GBot.slotBySid(me, opp, o), t))
		return _res(req, [tg]) if tg != null else null
	return null

## 앞에 세울 벤치 포켓몬. mid = 내 차례 도중 (꽃고르기를 더 쓸 수 있음)
static func _front(bc: Dictionary, k: String, me: Dictionary, opp: Dictionary, opts: Array, mid: bool):
	var more: bool = _switch_cards(bc, me) > 0
	return _best(opts, func(o):
		var s = GBot.slotBySid(me, opp, o)
		var nm := GDeckPlay._name(bc, s)
		var v := GDeckPlay._fighter(bc, me, opp, s)
		if k == "giratina" and nm == "큐아링":
			if not mid:
				return maxf(v, 90.0 + 10.0 * GBot.units(bc, s).size())
			if not GCore.truthy(s.get("abilityUsed")) and me.deckCount > 8:
				return maxf(v, 2000.0 if more else 90.0)
		if v <= 0.0:
			# 공격할 수 없으면: 프라이즈 1장짜리, 후퇴가 싼 것
			v = 60.0 - 20.0 * GCore.prizeValue(GBot.top(bc, s)) - 5.0 * GBot._nz(s.get("retreat")) + 8.0 * GBot.units(bc, s).size()
		return v, -99999.0)

## 골드러시: 쓰러뜨리는 데 필요한 만큼만. 닿지 않으면 두 번에 나눠 쓰러뜨릴 만큼
static func _rush_picks(bc: Dictionary, me: Dictionary, opp: Dictionary, opts: Array, nm_of: Callable) -> Array:
	var n := rush_need(bc, me, opp)
	if n > opts.size():
		n = mini(ceili(n / 2.0), opts.size())
	var ord := { "기본 악 에너지": 0, "기본 격투 에너지": 1, "기본 강철 에너지": 3 if _needs_metal(bc, me) else 1 }
	return GCore.stable_sort(opts, func(a, b): return ord.get(nm_of.call(a), 2) - ord.get(nm_of.call(b), 2)).slice(0, n)

## 로스트임팩트 비용: 싸울 기라티나의 에너지를 가장 나중에
static func _impact_picks(bc: Dictionary, me: Dictionary, opts: Array) -> Array:
	var cost := {}
	for s in _slots(me):
		var nm := _name(bc, s)
		var seen := {}
		for c in (s.attached if s.get("attached") != null else []):
			var t := _basic(GBot.card(bc, c.code))
			var v := 10.0
			if _is_gira(nm):
				v = 60.0 if (t == "G" or t == "P") and not seen.has(t) else 25.0
				seen[t] = true
				if is_same(s, me.active):
					v -= 5.0   # 벤치의 다음 기라티나를 먼저 지킴
			elif nm == "깜까미" and me.lost.size() >= 7:
				v = 40.0
			cost[str(c.iid)] = v
	return GCore.stable_sort(opts, func(a, b): return signf(cost.get(str(a), 0.0) - cost.get(str(b), 0.0))).slice(0, 2)
