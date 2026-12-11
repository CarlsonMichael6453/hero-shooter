class_name HeroData
extends RefCounted

## Static roster data for the eight heroes. All gameplay numbers live here so
## character.gd / bot_brain.gd stay generic.

const ORDER: Array[String] = [
	"vesper", "gloob", "halloway", "buttons", "auntie", "maestro", "null", "bernard",
]

const HEROES := {
	"vesper": {
		"name": "Vesper",
		"title": "The Plasma Prodigy",
		"role": "Damage",
		"one_liner": "Coilgun gauntlets. Ride the heat, never vent.",
		"accent": Color(0.35, 0.82, 1.0),
		"cloth": Color(0.85, 0.32, 0.18),
		"hp": 200.0, "speed": 6.4, "radius": 0.38, "height": 1.7,
		"can_fly": false, "preferred_range": 16.0,
		"a1": "Plasma Tether", "a2": "Superconductor", "ult": "Star in a Jar",
		"a1_cd": 10.0, "a2_cd": 14.0,
	},
	"gloob": {
		"name": "Gloob",
		"title": "The Ink Blob",
		"role": "Disruptor",
		"one_liner": "He is the ammo. His puddles are a subway.",
		"accent": Color(0.58, 0.32, 0.98),
		"cloth": Color(0.05, 0.04, 0.09),
		"hp": 260.0, "speed": 5.6, "radius": 0.5, "height": 1.15,
		"can_fly": false, "preferred_range": 11.0,
		"a1": "Puddleport", "a2": "Ink Double", "ult": "The Rewrite",
		"a1_cd": 8.0, "a2_cd": 12.0,
	},
	"halloway": {
		"name": "Miss Halloway",
		"title": "The Ghost",
		"role": "Control",
		"one_liner": "Dead 140 years. Still holds the point.",
		"accent": Color(0.82, 0.76, 0.98),
		"cloth": Color(0.62, 0.58, 0.78),
		"hp": 175.0, "speed": 6.0, "radius": 0.36, "height": 1.72,
		"can_fly": false, "preferred_range": 18.0,
		"a1": "Pass Through", "a2": "Poltergeist", "ult": "The Séance",
		"a1_cd": 12.0, "a2_cd": 9.0,
	},
	"buttons": {
		"name": "Captain Buttons",
		"title": "The Crow",
		"role": "Flanker",
		"one_liner": "A crow in a waistcoat. Shiny things fear him.",
		"accent": Color(0.98, 0.78, 0.25),
		"cloth": Color(0.16, 0.13, 0.11),
		"hp": 160.0, "speed": 7.0, "radius": 0.34, "height": 1.05,
		"can_fly": true, "preferred_range": 8.0,
		"a1": "Shiny!", "a2": "Murder", "ult": "The Whole Parliament",
		"a1_cd": 14.0, "a2_cd": 12.0,
	},
	"auntie": {
		"name": "Auntie Gravity",
		"title": "The Balloonist",
		"role": "Bruiser",
		"one_liner": "Fires the battlefield back at you. Mind the updraft.",
		"accent": Color(0.9, 0.52, 0.28),
		"cloth": Color(0.3, 0.55, 0.75),
		"hp": 240.0, "speed": 5.2, "radius": 0.44, "height": 1.6,
		"can_fly": true, "preferred_range": 12.0,
		"a1": "Updraft Gift", "a2": "Cut the Cables", "ult": "Junkyard Moon",
		"a1_cd": 10.0, "a2_cd": 12.0,
	},
	"maestro": {
		"name": "Maestro Ruin",
		"title": "The Conductor",
		"role": "Support",
		"one_liner": "Four spectral instruments. Every fight is a performance.",
		"accent": Color(0.85, 0.16, 0.24),
		"cloth": Color(0.25, 0.06, 0.1),
		"hp": 200.0, "speed": 5.9, "radius": 0.38, "height": 1.8,
		"can_fly": false, "preferred_range": 15.0,
		"a1": "Tempo", "a2": "Encore", "ult": "The Unfinished Symphony",
		"a1_cd": 12.0, "a2_cd": 16.0,
	},
	"null": {
		"name": "Null",
		"title": "The Eraser",
		"role": "Flanker",
		"one_liner": "Doesn't kill you. Makes you ordinary, then his team does.",
		"accent": Color(0.32, 1.0, 0.55),
		"cloth": Color(0.07, 0.08, 0.09),
		"hp": 180.0, "speed": 6.6, "radius": 0.36, "height": 1.74,
		"can_fly": false, "preferred_range": 13.0,
		"a1": "Dead Channel", "a2": "Your Knife", "ult": "Total Blackout",
		"a1_cd": 16.0, "a2_cd": 10.0,
	},
	"bernard": {
		"name": "Saint Bernard",
		"title": "The Rescue",
		"role": "Tank",
		"one_liner": "A medic the size of a wardrobe. The Bell is coming.",
		"accent": Color(0.9, 0.32, 0.26),
		"cloth": Color(0.92, 0.86, 0.74),
		"hp": 420.0, "speed": 5.0, "radius": 0.55, "height": 2.05,
		"can_fly": false, "preferred_range": 2.4,
		"a1": "Carry", "a2": "Avalanche Stance", "ult": "Last Bell",
		"a1_cd": 6.0, "a2_cd": 8.0,
	},
}

static func get_hero(id: String) -> Dictionary:
	return HEROES[id]

static func accent(id: String) -> Color:
	return HEROES[id]["accent"]
