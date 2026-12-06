extends SceneTree

## Headless AI vs AI 종족 밸런스 시뮬레이터
## CardDatabase에 등록된 모든 종족 간 풀리그 자동 대전을 수행하고 승률 리포트를 출력한다.
## 실행 예:
##   godot_console --headless --path godot --script res://scripts/tests/sim_ai_balance.gd -- --games=4 --diff=normal

const DEFAULT_GAMES_PER_MATCHUP := 4
const DEFAULT_DIFFICULTY := "normal"
const MAX_TURNS := 90


func _initialize() -> void:
	var games_per_pair := DEFAULT_GAMES_PER_MATCHUP
	var difficulty := DEFAULT_DIFFICULTY

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--games="):
			games_per_pair = maxi(1, int(arg.substr(8)))
		elif arg.begins_with("--diff="):
			difficulty = arg.substr(7)

	var db := load("res://scripts/core/CardDatabase.gd") as GDScript
	var ai := load("res://scripts/core/AIPlayer.gd") as GDScript
	var races: Array = db.get_race_ids()

	var stats := {}
	for r in races:
		stats[r] = {"wins": 0, "losses": 0, "draws": 0, "games": 0}

	var p1_wins := 0
	var p2_wins := 0
	var total_draws := 0
	var total_games := 0
	var total_turns := 0
	var matchup_wins := {} # "r1|r2" -> {"p1": 0, "p2": 0, "draw": 0}

	var start_ms := Time.get_ticks_msec()

	for i in races.size():
		for j in races.size():
			if i == j:
				continue
			var r1: String = races[i]
			var r2: String = races[j]
			var mkey := "%s|%s" % [r1, r2]
			matchup_wins[mkey] = {"p1": 0, "p2": 0, "draw": 0}

			for _g in games_per_pair:
				var eng := GameEngine.new()
				eng.start_new_game(r1, r2)
				var turns := 0
				while not eng.is_game_over and turns < MAX_TURNS:
					ai.run_turn(eng, eng.current_player, difficulty)
					turns += 1

				total_games += 1
				total_turns += turns
				stats[r1]["games"] += 1
				stats[r2]["games"] += 1

				if eng.winner == 1:
					p1_wins += 1
					stats[r1]["wins"] += 1
					stats[r2]["losses"] += 1
					matchup_wins[mkey]["p1"] += 1
				elif eng.winner == 2:
					p2_wins += 1
					stats[r2]["wins"] += 1
					stats[r1]["losses"] += 1
					matchup_wins[mkey]["p2"] += 1
				else:
					total_draws += 1
					stats[r1]["draws"] += 1
					stats[r2]["draws"] += 1
					matchup_wins[mkey]["draw"] += 1

	var elapsed_sec := float(Time.get_ticks_msec() - start_ms) / 1000.0
	print("============================================================")
	print("Card Chess Headless AI Balance Report")
	print("Difficulty: %s | Games/Pair: %d | Total Games: %d | Time: %.2fs" % [difficulty, games_per_pair, total_games, elapsed_sec])
	print("Avg Turns: %.1f | P1(선공) Win: %.1f%% | P2(후공) Win: %.1f%% | Draw: %.1f%%" % [
		float(total_turns) / maxf(1.0, float(total_games)),
		100.0 * float(p1_wins) / maxf(1.0, float(total_games)),
		100.0 * float(p2_wins) / maxf(1.0, float(total_games)),
		100.0 * float(total_draws) / maxf(1.0, float(total_games)),
	])
	print("------------------------------------------------------------")
	print("Race Overall Win Rates:")
	for r in races:
		var s: Dictionary = stats[r]
		var wr := 100.0 * float(s["wins"]) / maxf(1.0, float(s["games"]))
		print("  %-15s (%s): %dW / %dL / %dD (%.1f%%)" % [
			r, db.get_race_label(r), s["wins"], s["losses"], s["draws"], wr
		])
	print("------------------------------------------------------------")
	print("Matchups (P1 vs P2):")
	for mkey in matchup_wins.keys():
		var parts := str(mkey).split("|")
		var mv: Dictionary = matchup_wins[mkey]
		print("  %s vs %s -> P1:%d  P2:%d  Draw:%d" % [parts[0], parts[1], mv["p1"], mv["p2"], mv["draw"]])
	print("============================================================")
	quit(0)
