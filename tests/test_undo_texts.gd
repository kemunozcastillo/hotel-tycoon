extends TestCase
## Pruebas de los avisos de deshacer y rehacer (`UndoTexts`).


func _result(done: bool, money: int, reason: String = "") -> BuildCommands.UndoResult:
	var result := BuildCommands.UndoResult.new()
	result.done = done
	result.net_money = money
	result.reason = reason
	result.description = "12 suelos"
	return result


func test_done_notices() -> void:
	assert_eq(UndoTexts.result_notice(_result(true, 120), true), "Deshecho: 12 suelos (+120 €)")
	assert_eq(UndoTexts.result_notice(_result(true, -120), false), "Rehecho: 12 suelos (-120 €)")
	assert_eq(UndoTexts.result_notice(_result(true, 0), true), "Deshecho: 12 suelos")


func test_refused_notices() -> void:
	assert_eq(UndoTexts.result_notice(_result(false, 0, "El mapa ha cambiado"), true),
			"No se puede deshacer: el mapa ha cambiado")
	assert_eq(UndoTexts.result_notice(_result(false, 0, "Nada que rehacer"), false), "Nada que rehacer")
	assert_eq(UndoTexts.result_notice(_result(false, 0, "Nada que deshacer"), true), "Nada que deshacer")
