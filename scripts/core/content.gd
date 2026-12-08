extends Node
## Autoload "Content": the game's single loaded copy of the content database.

const ContentDB := preload("res://scripts/core/content_db.gd")

var db: ContentDB


func _ready() -> void:
	db = ContentDB.new()
	var errors := db.validate()
	for e in errors:
		push_error("Content: " + e)
