class_name GTactics
extends RefCounted
## 어려움 AI 의 "이번 차례 수읽기" (Godot 전용).
## 진화 → 에너지 → 특성 → 끌어내기 → 교체·후퇴 → 기술 순서의 조합을 엔진에서 직접 돌려
##   1) 이번 차례에 이기는 순서  2) 프라이즈를 가장 많이 얻는 순서 를 찾는다.
## 카드를 새로 뽑거나 찾는 수는 넣지 않는다 (숨은 정보에 기대지 않게). 상태는 이미 섞은 복사본(det)을 받는다.

const GUST := ["보스의 지령", "카운터 캐처", "프라임 캐처"]
const SWITCH := ["포켓몬 교체", "교체카트", "동굴탈출로프"]
const BOOST := ["태권왕의 수련", "카지", "브라이어", "오기머리띠", "코르니의 진심"]
const HIT_ABILITIES := ["カースドボム", "アドレナブレイン"]

var bc: Dictionary
var info: Dictionary
var smart := {}             # 선택 요청에 답할 때 켜는 두는 법 (GBot st.smart 와 같음)
var deadline := 0
var nodes := 0
var plans: Array = []       # { inputs, win, prizes, key }
var want_win := false       # 이기는 순서만 찾기 (찾으면 바로 멈춤)
var _seat := 0
var _turn := 0
var _prizes0 := 0
var _rng: Array
var _done := false

func _init(by_code: Dictionary, inf: Dictionary) -> void:
	bc = by_code
	info = inf

static func prizes_left(s: Dictionary, seat: int) -> int:
	return s.players[seat].prizes.filter(func(x): return x != null).size()

## 이번 차례에 이길 가능성이 조금이라도 있는가 (없으면 탐색하지 않음)
static func win_possible(s: Dictionary, seat: int, inf: Dictionary) -> bool:
	var left := prizes_left(s, seat)
	var ctx := { "s": s, "ev": [], "info": inf }
	var foes := GCore.slotsOf(s, 1 - seat)
	if foes.size() <= 1:
		return true
	var best := 0
	for f in foes:
		best = maxi(best, GCore.prizeValue(GCore.slotData(ctx, f)))
	return left <= best + 1

func search(det: Dictionary, seat: int, rng: Array, until_usec: int, only_win: bool) -> Array:
	_seat = seat
	_turn = det.turnNumber
	_prizes0 = prizes_left(det, seat)
	_rng = rng
	deadline = until_usec
	want_win = only_win
	plans = []
	nodes = 0
	_done = false
	_go(det, [], 0, 0)
	plans = GCore.stable_sort(plans, func(a, b):
		if a.win != b.win:
			return 1 if b.win else -1
		if a.prizes != b.prizes:
			return b.prizes - a.prizes
		return a.inputs.size() - b.inputs.size())
	return plans

func _apply(s: Dictionary, inp: Dictionary, who: int):
	nodes += 1
	var gi = GMatch.toGameInput(inp, who)
	if gi == null:
		return null
	var r := GEngine.applyInput(s, gi, info, true)
	return r.state if r.ok else null

## 내 선택 요청 (없으면 null)
static func _my_req(s: Dictionary, seat: int):
	for r in s.requests:
		if r.player == seat and r.get("options") != null:
			return r
	return null

func _bot_choice(s: Dictionary, who: int):
	return GBot._aiMove(bc, GHardBot._new_st(smart), GView.viewFor(s, who, info, false), _rng)

func _go(s: Dictionary, path: Array, stage: int, depth: int) -> void:
	if _done or Time.get_ticks_usec() > deadline:
		_done = true
		return
	if s.phase == "ended":
		return
	var any_req := false
	for r in s.requests:
		if r.get("options") != null:
			any_req = true
	if any_req:
		var req = _my_req(s, _seat)
		if req != null and req.kind == "pickSlot" and int(req.max) == 1 and req.options.size() > 1:
			for o in req.options:
				var inp := { "type": "choice", "requestId": req.id, "picks": [o] }
				var n = _apply(s, inp, _seat)
				if n != null:
					_go(n, path + [inp], stage, depth)
			return
		var who: int = _seat if req != null else 1 - _seat
		var inp2 = _bot_choice(s, who)
		if inp2 == null:
			return
		var n2 = _apply(s, inp2, who)
		if n2 != null:
			_go(n2, path + ([inp2] if who == _seat else []), stage, depth)
		return
	if s.turnPlayer != _seat or s.turnNumber != _turn or s.stack.size() > 0:
		return
	for m in _moves(s, stage, depth):
		var n = _apply(s, m.inp, _seat)
		if n == null:
			continue
		if m.st == 9:
			_leaf(n, path + [m.inp])
		else:
			_go(n, path + [m.inp], m.st, depth + 1)
		if _done:
			return

## 기술을 쓴 뒤: 남은 선택은 기본 봇으로 마무리하고 결과를 적는다
func _leaf(s: Dictionary, path: Array) -> void:
	var p := path
	for guard in 40:
		if s.phase == "ended" or s.turnNumber != _turn:
			break
		var who = GHardBot._actor(s)
		if who == null or not s.requests.any(func(r): return r.get("options") != null):
			break
		var inp = _bot_choice(s, who)
		if inp == null:
			break
		var n = _apply(s, inp, who)
		if n == null:
			break
		if who == _seat and s.turnNumber == _turn:
			p = p + [inp]
		s = n
	var win: bool = s.phase == "ended" and s.result is Dictionary and s.result.get("winner") != null and int(s.result.winner) == _seat
	if s.phase == "ended" and not win:
		return
	if win:
		plans.append({ "inputs": p, "win": true, "prizes": 9, "state": s })
		if want_win:
			_done = true
	elif not want_win:
		plans.append({ "inputs": p, "win": false, "prizes": _prizes0 - prizes_left(s, _seat), "state": s })

## 이 단계에서 해 볼 행동 { inp, st }. 기술(st 9)을 먼저 본다
func _moves(s: Dictionary, stage: int, depth: int) -> Array:
	var ctx := { "s": s, "ev": [], "info": info }
	var out: Array = []
	var seen := {}
	for m in GEngine.legalMoves(s, _seat, info):
		var st := -1
		var key := ""
		var nm := ""
		if m.get("card") != null:
			nm = GCore.dataOf(ctx, m.card).name
		match m.kind:
			"attack":
				st = 9
				key = "a%d" % int(m.input.index)
			"evolve":
				st = 1
				key = "e%s%s" % [nm, m.target]
			"attach":
				if _needs(ctx, s, m.target):
					st = 2
					key = "n%s%s" % [nm, m.target]
			"tool":
				if BOOST.has(nm) and s.players[_seat].active != null and m.target == s.players[_seat].active.sid:
					st = 2
					key = "t" + nm
			"ability":
				var sl = GCore.findSlot(s, m.input.sid)
				var slot = sl.slot if sl is Dictionary and sl.has("slot") else sl
				if slot != null and not GCore.truthy(m.input.get("tool")):
					var ab = GCore.slotData(ctx, slot).pokemon.abilities
					if ab.size() > 0 and HIT_ABILITIES.has(ab[0].nameJa):
						st = 3
						key = "b" + str(m.input.sid)
			"trainer":
				if BOOST.has(nm):
					st = 3
				elif GUST.has(nm):
					st = 4
				elif SWITCH.has(nm):
					st = 5
				key = "r" + nm
			"retreat":
				st = 5
				key = "x" + str(m.input.to)
		if st < 0 or st < stage or seen.has(key) or (depth >= 6 and st != 9):
			continue
		if st == 5 and stage == 5:
			continue
		seen[key] = true
		out.append({ "inp": GBot.strip(m), "st": st })
	return GCore.stable_sort(out, func(a, b):
		if a.st == b.st:
			return 0
		return -1 if a.st == 9 else (1 if b.st == 9 else b.st - a.st))

## 에너지를 더 붙이면 새로 쓸 수 있는 기술이 있는 포켓몬인가 (1장만 모자란 기술)
func _needs(ctx: Dictionary, s: Dictionary, sid) -> bool:
	for sl in GCore.slotsOf(s, _seat):
		if sl.sid != sid:
			continue
		var have: int = GCore.provided(ctx, sl).size()
		for a in GEngine.attacksOf(ctx, sl):
			if a.cost.size() - have >= 0 and a.cost.size() - have <= 1:
				return true
	return false

## 계획의 앞부분을 다른 상태에 되풀이. 끝까지 못 하면 null
func replay(s: Dictionary, inputs: Array, seat: int):
	for inp in inputs:
		for guard in 10:   # 중간에 상대가 고를 것이 있으면 기본 봇으로
			var r = _my_req(s, 1 - seat)
			if r == null:
				break
			var oi = _bot_choice(s, 1 - seat)
			s = _apply(s, oi, 1 - seat) if oi != null else null
			if s == null:
				return null
		if s.phase == "ended":
			return s
		if not valid(s, inp, seat, info):
			return null
		s = _apply(s, inp, seat)
		if s == null:
			return null
	return s

## 지금 상태에서 이 입력이 되는가
static func valid(s: Dictionary, inp: Dictionary, seat: int, inf: Dictionary) -> bool:
	var req = _my_req(s, seat)
	if inp.type == "choice":
		return req != null and req.id == inp.requestId and inp.picks.size() >= int(req.min) and inp.picks.size() <= int(req.max) and inp.picks.all(func(p): return req.options.has(p))
	if req != null:
		return false
	var gi = GMatch.toGameInput(inp, seat)
	return GEngine.legalMoves(s, seat, inf).any(func(m): return GEngine.sameInput(m.input, gi))

# ───────────── 실제 대전에서 쓰기 ─────────────

var plan: Array = []        # 따르는 중인 순서 (남은 입력)
var plan_turn := -1
var stat := { "win_search": 0, "win": 0, "gain_search": 0, "gain": 0, "usec": 0, "max": 0, "broken": 0 }

## 따르던 순서의 다음 수 (없거나 어긋났으면 null)
func follow(state: Dictionary, seat: int):
	if plan.is_empty():
		return null
	if plan_turn != state.turnNumber or not valid(state, plan[0], seat, info):
		plan = []
		stat.broken += 1
		return null
	return plan.pop_front()

## 이번 차례에 확실히 이기는 순서가 있으면 그 첫 수 (숨은 카드·코인을 다르게 섞은 세 판에서 모두 이겨야 함)
func find_win(state: Dictionary, seat: int, rng: Array, ms: int):
	if state.phase != "playing" or state.turnPlayer != seat or not win_possible(state, seat, info):
		return null
	var t0 := Time.get_ticks_usec()
	stat.win_search += 1
	var found := search(GHardBot._determinize(state, seat, GHardBot._fork(rng), null), seat, rng.duplicate(), t0 + ms * 1000, true)
	var ok := not found.is_empty()
	if ok:
		for k in 2:
			var e = replay(GHardBot._determinize(state, seat, GHardBot._fork(rng), null), found[0].inputs, seat)
			if e == null or e.phase != "ended" or not (e.result is Dictionary) or e.result.get("winner") != seat:
				ok = false
				break
	_time(t0)
	if not ok:
		return null
	stat.win += 1
	commit(found[0].inputs, state)
	return follow(state, seat)

## 프라이즈를 더 얻는 순서들 (많이 얻는 것부터, 마지막 기술·끌어낸 상대가 다른 것끼리 n 개까지)
func find_gains(state: Dictionary, seat: int, rng: Array, ms: int, n: int) -> Array:
	if state.phase != "playing" or state.turnPlayer != seat:
		return []
	var t0 := Time.get_ticks_usec()
	stat.gain_search += 1
	var found := search(GHardBot._determinize(state, seat, GHardBot._fork(rng), null), seat, rng.duplicate(), t0 + ms * 1000, false)
	_time(t0)
	return found.slice(0, n)

func commit(inputs: Array, state: Dictionary) -> void:
	plan = inputs.duplicate()
	plan_turn = state.turnNumber

func _time(t0: int) -> void:
	var dt := Time.get_ticks_usec() - t0
	stat.usec += dt
	stat.max = maxi(stat.max, dt)
