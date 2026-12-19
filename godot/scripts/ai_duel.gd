class_name AiDuel
## AI 끼리 대전 (PC 확인용): 어려움 AI 대 보통 AI 를 여러 판 돌려 승률·생각 시간을 본다.
## 실행: Godot --headless --path godot -- --ai-duel <판 수> [시작 번호]
## 판마다 덱은 무작위, 자리는 번갈아 (짝수 판은 어려움이 플레이어 1).

static func run(games: int, start := 0) -> void:
	var d := LocalGame.data()
	var cat: Dictionary = d.cat
	var info: Dictionary = d.info
	var decks: Array = cat.decks
	var hard_wins := 0
	var draws := 0
	var total_usec := 0
	var total_dec := 0
	var max_usec := 0
	var by_deck := {}
	var base_wins := 0
	for g in range(start, start + games):
		var seed_rng := GRng.seedRng("%08x" % (g * 7919 + 13))
		var hard_seat := g % 2
		var dk: Array = [decks[GRng.randInt(seed_rng, decks.size())].id, decks[GRng.randInt(seed_rng, decks.size())].id]
		var seed := "%08x%08x%08x%08x" % [GRng.nextU32(seed_rng), GRng.nextU32(seed_rng), GRng.nextU32(seed_rng), GRng.nextU32(seed_rng)]
		var config := { "seed": seed, "players": [
			{ "deckId": dk[0], "cards": GMatch.buildDeck(cat, dk[0]) },
			{ "deckId": dk[1], "cards": GMatch.buildDeck(cat, dk[1]) }] }
		var m := GMatch.new(config, info)
		var hard := GHardBot.make(cat, info)
		if OS.has_environment("HARD_SAMPLES"):
			hard.samples = int(OS.get_environment("HARD_SAMPLES"))
		if OS.has_environment("HARD_OPP"):
			hard.opp_turn = OS.get_environment("HARD_OPP") == "1"
		if OS.has_environment("HARD_CANDS"):
			hard.max_cands = int(OS.get_environment("HARD_CANDS"))
		hard.budget_ms = int(OS.get_environment("HARD_BUDGET")) if OS.has_environment("HARD_BUDGET") else 0
		# 같은 판을 보통 AI 끼리 두면 그 자리가 이기는가 (덱 상성·선후공 운을 빼고 비교하려고)
		var base_win := _normal_game(config, info, cat, seed, hard_seat)
		if base_win == 1:
			base_wins += 1
		var normal := GBot.makeAiBot(cat, info.db)
		var rngs: Array = [GRng.seedRng(seed.reverse()), GRng.seedRng(seed)]
		var t0 := Time.get_ticks_msec()
		var moves := 0
		for guard in 3000:
			if m.state.phase == "ended":
				break
			var who = null
			for seat in [0, 1]:
				if GBot.botHasWork(GView.viewFor(m.state, seat, info)):
					who = seat
					break
			if who == null:
				break
			var inp
			if who == hard_seat:
				inp = hard.decide(m.state, who, rngs[who])
			else:
				inp = normal.call(GView.viewFor(m.state, who, info), rngs[who])
			if inp == null:
				break
			var r := m.submit(who, inp)
			if not r.ok:
				push_warning("판 %d: 입력 거절 (%s) %s" % [g, "어려움" if who == hard_seat else "보통", r.error.message])
				break
			moves += 1
		var res = m.state.result
		var w = res.get("winner") if res is Dictionary else null
		var outcome := "무승부/중단"
		if w != null:
			outcome = "어려움 승" if int(w) == hard_seat else "보통 승"
			if int(w) == hard_seat:
				hard_wins += 1
		else:
			draws += 1
		var hd: String = dk[hard_seat]
		if not by_deck.has(hd):
			by_deck[hd] = [0, 0]
		by_deck[hd][1] += 1
		if w != null and int(w) == hard_seat:
			by_deck[hd][0] += 1
		total_usec += hard.stats.usec
		total_dec += hard.stats.decisions
		max_usec = maxi(max_usec, hard.stats.maxUsec)
		print("[ai-duel] 판 %d: %s(어려움, P%d) vs %s → %s (보통끼리면 %s), %d수, 턴 %d, %.1fs, 생각 평균 %dms 최대 %dms (시뮬 %d)" % [g, hd, hard_seat + 1, dk[1 - hard_seat], outcome, ["패", "승", "-"][base_win if base_win >= 0 else 2], moves, m.state.turnNumber,
			(Time.get_ticks_msec() - t0) / 1000.0, hard.stats.usec / 1000 / maxi(1, hard.stats.decisions), hard.stats.maxUsec / 1000, hard.stats.sims])
	print("[ai-duel] 결과: 어려움 %d승 / %d판 (같은 판 보통끼리면 그 자리 %d승) (무승부·중단 %d), 생각 평균 %dms, 최대 %dms" % [hard_wins, games, base_wins, draws, total_usec / 1000 / maxi(1, total_dec), max_usec / 1000])
	for k in by_deck:
		print("[ai-duel]   %s: %d/%d" % [k, by_deck[k][0], by_deck[k][1]])

## 같은 설정으로 보통 AI 끼리: seat 가 이기면 1, 지면 0, 무승부·중단 -1
static func _normal_game(config: Dictionary, info: Dictionary, cat: Dictionary, seed: String, seat: int) -> int:
	var m := GMatch.new(config, info)
	var bots: Array = [GBot.makeAiBot(cat, info.db), GBot.makeAiBot(cat, info.db)]
	var rngs: Array = [GRng.seedRng(seed.reverse()), GRng.seedRng(seed)]
	for guard in 3000:
		if m.state.phase == "ended":
			break
		var who = GHardBot._actor(m.state)
		if who == null:
			break
		var inp = bots[who].call(GView.viewFor(m.state, who, info), rngs[who])
		if inp == null or not m.submit(who, inp).ok:
			break
	var res = m.state.result
	var w = res.get("winner") if res is Dictionary else null
	return -1 if w == null else (1 if int(w) == seat else 0)

## 서버 없는 AI 연습(LocalGame)을 어려움으로 한 판: 내 자리는 보통 AI 가 대신 두고, AI 는 다른 스레드에서 생각 → 끝까지 가는지
## 실행: Godot --headless --path godot -- --offline-hard-test
static func offline_test(host: Node) -> int:
	var lg := LocalGame.new()
	var got := { "view": {}, "lobby": {}, "errors": [] }
	lg.deliver = func(m: Dictionary):
		match str(m.get("t", "")):
			"state": got.view = m.view
			"lobby": got.lobby = m.lobby
			"error": got.errors.append(m.message)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LocalGame.SAVE_PATH))
	host.add_child(lg)
	lg.start()
	var d := LocalGame.data()
	lg.handle({ "t": "aiLevel", "level": "hard" })
	lg.handle({ "t": "aiSpeed", "ms": 0 })
	var di: Array = (OS.get_environment("OFFLINE_DECKS") if OS.has_environment("OFFLINE_DECKS") else "0,1").split(",")
	lg.handle({ "t": "chooseDeck", "deckId": d.cat.decks[int(di[0])].id })
	lg.handle({ "t": "aiDeck", "deckId": d.cat.decks[int(di[1])].id })
	lg.handle({ "t": "ready", "ready": true })
	var me := GBot.makeAiBot(d.cat, d.info.db)
	var rng := GRng.seedRng("1234abcd")
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var max_frame := 0
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() - t0 < 600000:
		await host.get_tree().process_frame
		frames += 1
		var now := Time.get_ticks_usec()
		max_frame = maxi(max_frame, now - last)
		last = now
		var v: Dictionary = got.view
		if OS.has_environment("DUEL_DEBUG") and frames % 2000 == 0:
			var th = lg._think
			print("[offline-hard] 디버그: 프레임 %d, ai_wait %.2f, think %s, 요청 %s, 차례 %s, phase %s" % [frames, lg._ai_wait, "없음" if th == null else "task=%d done=%s ver=%d res=%s" % [th.task, th.done(), th.version, str(th.result)],
				str(lg.match_.state.requests.map(func(r): return [r.player, r.kind]) if lg.match_ != null else []), str(v.get("turnPlayer")), str(v.get("phase"))])
		if v.is_empty():
			continue
		if v.get("result") != null:
			break
		if GBot.botHasWork(v):
			var inp = me.call(v, rng)
			if inp != null:
				lg.handle({ "t": "input", "input": inp })
	var v: Dictionary = got.view
	var ok: bool = v.get("result") != null and got.lobby.get("aiLevel") == "hard"
	print("[offline-hard] %s: 결과 %s, 턴 %d, %.1fs, 프레임 %d개 (가장 긴 프레임 %dms), AI 생각 %d번 평균 %dms, 오류 %s" % ["통과" if ok else "실패", str(v.get("result")), int(v.get("turnNumber", 0)),
		(Time.get_ticks_msec() - t0) / 1000.0, frames, max_frame / 1000, lg._hard.stats.decisions, lg._hard.stats.usec / 1000 / maxi(1, lg._hard.stats.decisions), str(got.errors)])
	lg.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LocalGame.SAVE_PATH))
	return 0 if ok else 1

## 어려움 AI 끼리 (설정 비교): A = 예전 방식(v2 끔), B = 환경 변수 B_SAMPLES·B_CANDS·B_BUDGET (A_ 도 같음)
## 두 판씩 같은 시드·덱으로 자리만 바꿔 덱·선후공 운을 지운다.
## 실행: Godot --headless --path godot -- --ai-duel-hh <판 수> [시작 번호]
static func _hh_bot(cat: Dictionary, info: Dictionary, pre: String) -> GHardBot:
	var h := GHardBot.make(cat, info)
	h.budget_ms = int(OS.get_environment(pre + "BUDGET")) if OS.has_environment(pre + "BUDGET") else (1200 if pre == "B_" else 2500)
	if OS.has_environment(pre + "SAMPLES"):
		h.samples = int(OS.get_environment(pre + "SAMPLES"))
	if OS.has_environment(pre + "CANDS"):
		h.max_cands = int(OS.get_environment(pre + "CANDS"))
	if OS.has_environment(pre + "FLAGS"):   # 켤 항목 (gust,attach,order,line,hold = 두는 법, tac = 수읽기). 비우면 예전 어려움
		h.smart = {}
		h.tac = false
		for x in OS.get_environment(pre + "FLAGS").split(",", false):
			if x == "tac":
				h.tac = true
			else:
				h.smart[x] = true
	h.v2 = true if OS.has_environment(pre + "FLAGS") else pre == "B_" if not OS.has_environment(pre + "V2") else OS.get_environment(pre + "V2") == "1"
	if OS.has_environment(pre + "ROUNDS"):
		h.rounds = int(OS.get_environment(pre + "ROUNDS"))
	return h

static func run_hh(games: int, start := 0) -> void:
	var d := LocalGame.data()
	var cat: Dictionary = d.cat
	var info: Dictionary = d.info
	var decks: Array = cat.decks
	var b_wins := 0
	var done := 0
	var us := [0, 0]
	var dec := [0, 0]
	var skips := [0, 0]   # 공격할 수 있는데 차례를 넘긴 횟수 (A, B)
	for g in range(start, start + games):
		var seed_rng := GRng.seedRng("%08x" % ((g / 2) * 7919 + 13))
		var dk: Array = [decks[GRng.randInt(seed_rng, decks.size())].id, decks[GRng.randInt(seed_rng, decks.size())].id]
		var seed := "%08x%08x%08x%08x" % [GRng.nextU32(seed_rng), GRng.nextU32(seed_rng), GRng.nextU32(seed_rng), GRng.nextU32(seed_rng)]
		if OS.has_environment("DECK"):   # B 의 덱 고정
			dk = [OS.get_environment("DECK"), dk[1]] if g % 2 == 0 else [dk[1], OS.get_environment("DECK")]
		var m := GMatch.new({ "seed": seed, "players": [
			{ "deckId": dk[0], "cards": GMatch.buildDeck(cat, dk[0]) },
			{ "deckId": dk[1], "cards": GMatch.buildDeck(cat, dk[1]) }] }, info)
		var b_seat := g % 2
		var bots: Array = [null, null]
		bots[b_seat] = _hh_bot(cat, info, "B_")
		bots[1 - b_seat] = _hh_bot(cat, info, "A_")
		var rngs: Array = [GRng.seedRng(seed.reverse()), GRng.seedRng(seed)]
		var t0 := Time.get_ticks_msec()
		for guard in 3000:
			if m.state.phase == "ended":
				break
			var who = GHardBot._actor(m.state)
			if who == null:
				break
			var inp = bots[who].decide(m.state, who, rngs[who])
			if inp != null and inp.get("type") == "endTurn" and GView.viewFor(m.state, who, info).actions.any(func(x): return x.kind == "attack"):
				skips[1 if who == b_seat else 0] += 1
				var vw := GView.viewFor(m.state, who, info)
				var sa = vw.players[who].active
				var so = vw.players[1 - who].active
				var dm: Array = vw.actions.filter(func(x): return x.kind == "attack").map(func(x): return [int(x.input.index), GBot.estimate(bots[who].bc, vw.players[who], vw.players[1 - who], sa, int(x.input.index))])
				print("[hh]   넘김: 판 %d %s 턴 %d %s → %s(남은 HP %d) 기술 %s 덱 %d" % [g, "B" if who == b_seat else "A", int(m.state.turnNumber), GBot.top(bots[who].bc, sa).name, GBot.top(bots[who].bc, so).name, GBot.remain(so), str(dm), int(vw.players[who].deckCount)])
			var rr = m.submit(who, inp) if inp != null else { "ok": false, "error": { "message": "입력 없음" } }
			if not rr.ok:
				print("[hh]   멈춤: P%d %s → %s, 요청 %s" % [who + 1, JSON.stringify(inp), str(rr.error.message), str(m.state.requests.map(func(q): return [q.player, q.kind, q.get("prompt", "")]))])
				break
			if guard >= 2990:
				print("[hh]   반복: P%d %s 요청 %s" % [who + 1, JSON.stringify(inp), str(m.state.requests.map(func(q): return [q.player, q.kind, q.get("prompt", "")]))])
		var res = m.state.result
		var w = res.get("winner") if res is Dictionary else null
		var tag := "무승부"
		if w != null:
			done += 1
			if int(w) == b_seat:
				b_wins += 1
				tag = "B 승"
			else:
				tag = "A 승"
		for k in 2:
			var bk: GHardBot = bots[b_seat if k == 1 else 1 - b_seat]
			us[k] += bk.stats.usec
			dec[k] += bk.stats.decisions
		print("[hh] 판 %d: P1 %s vs P2 %s, B=P%d → %s, 턴 %d, %.0fs" % [g, dk[0], dk[1], b_seat + 1, tag, int(m.state.turnNumber), (Time.get_ticks_msec() - t0) / 1000.0])
	print("[hh] 결과: B %d승 / %d판 (결판 %d), 공격 안 하고 넘김 A %d B %d, 생각 평균 A %dms B %dms" % [b_wins, games, done, skips[0], skips[1], us[0] / 1000 / maxi(1, dec[0]), us[1] / 1000 / maxi(1, dec[1])])

## 두는 법 비교 (앞을 내다보는 탐색 없이, 빠름). 두 판씩 같은 시드·덱으로 자리만 바꿔 둔다.
## 환경 변수 A_FLAGS·B_FLAGS = 켤 항목 (쉼표로: gust,attach,order,line,hold,win,gain), DECK = 두 쪽 중 B 의 덱을 고정
## 실행: Godot --headless --path godot -- --ai-duel-pp <판 수> [시작 번호]
static func run_pp(games: int, start := 0) -> void:
	var d := LocalGame.data()
	var cat: Dictionary = d.cat
	var info: Dictionary = d.info
	GHardBot.prewarm()
	var bc := GBot.codeIndex(cat, info.db)
	var wins := 0
	var done := 0
	var by := {}
	var turns := [0, 0]      # 자기 3번째 차례부터의 차례 수 (A, B)
	var hits := [0, 0]       # 그중 기술을 쓴 차례
	var tst := {}
	var only := OS.get_environment("DECK")   # B 의 덱 고정 (상대 덱은 무작위)
	for g in range(start, start + games):
		var sr := GRng.seedRng("%08x" % ((g / 2) * 7919 + 13))
		var dk: Array = [cat.decks[GRng.randInt(sr, cat.decks.size())].id, cat.decks[GRng.randInt(sr, cat.decks.size())].id]
		var seed := "%08x%08x%08x%08x" % [GRng.nextU32(sr), GRng.nextU32(sr), GRng.nextU32(sr), GRng.nextU32(sr)]
		# DECK 을 주면 B 가 늘 그 덱: 한 짝의 두 판은 시드·상대 덱이 같고 자리만 바뀜
		if only != "":
			var foe: String = dk[1]
			dk = [only, foe] if g % 2 == 0 else [foe, only]
		var m := GMatch.new({ "seed": seed, "players": [
			{ "deckId": dk[0], "cards": GMatch.buildDeck(cat, dk[0]) },
			{ "deckId": dk[1], "cards": GMatch.buildDeck(cat, dk[1]) }] }, info)
		var b := g % 2
		var sts: Array = []
		var tac: Array = []
		for seat in 2:
			var fl := {}
			for x in OS.get_environment("B_FLAGS" if seat == b else "A_FLAGS").split(",", false):
				fl[x] = true
			var st := GHardBot._new_st()
			st["smart"] = fl
			sts.append(st)
			tac.append(GTactics.new(bc, info))
			tac[seat].smart = fl
		var rngs: Array = [GRng.seedRng(seed.reverse()), GRng.seedRng(seed)]
		for guard in 3000:
			var who = GHardBot._actor(m.state)
			if m.state.phase == "ended" or who == null:
				break
			var fl: Dictionary = sts[who].smart
			var t: GTactics = tac[who]
			var inp = t.follow(m.state, who)
			if inp == null:
				var main: bool = m.state.phase == "playing" and not m.state.requests.any(func(r): return r.get("options") != null)
				if main and fl.has("win"):
					inp = t.find_win(m.state, who, rngs[who], 400)
				if inp == null:
					inp = GBot._aiMove(bc, sts[who], GView.viewFor(m.state, who, info, false), rngs[who])
					if main and fl.has("gain") and inp != null and inp.type in ["attack", "retreat", "endTurn"]:
						var gs := t.find_gains(m.state, who, rngs[who], 400, 1)
						if not gs.is_empty() and gs[0].prizes > 0:
							t.stat.gain += 1
							t.commit(gs[0].inputs, m.state)
							inp = t.follow(m.state, who)
			var own: int = m.state.players[who].turns
			if inp != null and own >= 3 and inp.type in ["attack", "endTurn"]:
				var si := 1 if who == b else 0
				turns[si] += 1
				hits[si] += 1 if inp.type == "attack" else 0
			var r = m.submit(who, inp) if inp != null else { "ok": false, "error": { "message": "없음" } }
			if not r.ok:
				print("[pp] 멈춤 판 %d: %s %s" % [g, JSON.stringify(inp), r.error.message])
				break
		for k in tac[b].stat:
			tst[k] = maxi(tst.get(k, 0), tac[b].stat[k]) if k == "max" else tst.get(k, 0) + tac[b].stat[k]
		var w = m.state.result.get("winner") if m.state.result is Dictionary else null
		if w == null:
			continue
		done += 1
		for seat in 2:
			if not by.has(dk[seat]):
				by[dk[seat]] = [0, 0, 0, 0]   # [B 승, B 판, A 승, A 판]
			var off := 0 if seat == b else 2
			by[dk[seat]][off + 1] += 1
			by[dk[seat]][off] += 1 if int(w) == seat else 0
		wins += 1 if int(w) == b else 0
	print("[pp] B %d / %d (판 %d) 공격한 차례 A %d%% B %d%% 수읽기 %s" % [wins, done, games, 100 * hits[0] / maxi(1, turns[0]), 100 * hits[1] / maxi(1, turns[1]), JSON.stringify(tst)])
	print("[pp] 덱별 [B승,B판,A승,A판] %s" % JSON.stringify(by))
