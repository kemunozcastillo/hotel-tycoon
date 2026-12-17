class_name StarLevel
extends RefCounted
## Una estrella del catálogo (ver StarLevels): su nombre, el premio en € al conseguirla y sus metas.

var name: String = ""
## Premio en € (>= 0; 0 = sin premio).
var reward: int = 0
var goals: Array[StarGoal] = []
