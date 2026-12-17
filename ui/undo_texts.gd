class_name UndoTexts
extends RefCounted
## Textos de deshacer y rehacer (avisos y ayudas de los botones).


## El aviso tras deshacer (`undoing`) o rehacer: «Deshecho: 12 suelos (+120 €)» o, si no se pudo,
## «No se puede deshacer: el mapa ha cambiado» («Nada que deshacer» tal cual).
static func result_notice(result: BuildCommands.UndoResult, undoing: bool) -> String:
	if not result.done:
		if result.reason == BuildCommands.REASON_NOTHING_TO_UNDO \
				or result.reason == BuildCommands.REASON_NOTHING_TO_REDO:
			return result.reason
		return "No se puede %s: %s" % ["deshacer" if undoing else "rehacer", _lower_first(result.reason)]
	var text: String = "%s: %s" % ["Deshecho" if undoing else "Rehecho", result.description]
	if result.net_money != 0:
		text += " (%s)" % MoneyTexts.signed(result.net_money)
	return text


static func _lower_first(text: String) -> String:
	return text.substr(0, 1).to_lower() + text.substr(1)
