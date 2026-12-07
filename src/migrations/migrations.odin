package migrations

// -------------------------------- Imports --------------------------------

// ---------------- Odin ----------------

import "core:math"

// ---------------- Project ----------------

import "../catalog"
import "../state"

// -------------------------------- Constants --------------------------------

// ---------------- Public ----------------

V1_VERSION :: u32(1)

V2_VERSION :: u32(2)

V3_VERSION :: u32(3)

V4_VERSION :: u32(4)

V5_VERSION :: u32(5)

// ---------------- File ----------------

@(private = "file")
V3_NEW_STAT :: f64(100) // Historical migration default, independent of new-game tuning.

// -------------------------------- Types --------------------------------

// ---------------- Public ----------------

Save_V1 :: struct {version: u32, facts: Facts_V1}

Reload_V1 :: struct {version: u32, data: Store_V1}

Save_V2 :: struct {version: u32, facts: Facts_V2}

Reload_V2 :: struct {version: u32, data: Store_V2}

Save_V3 :: struct {version: u32, facts: Facts_V3}

Reload_V3 :: struct {version: u32, data: Store_V3}

Save_V4 :: struct {version: u32, facts: Facts_V4}

Reload_V4 :: struct {version: u32, data: Store_V4}

Save_V5 :: struct {version: u32, facts: Facts_V5}

Reload_V5 :: struct {version: u32, data: Store_V5}

Spell_V2 :: enum u8 {None = 0, Fireball = 1, Lightning = 2, Meteor = 3, Teleport = 4, Swap = 5}

// ---------------- File ----------------

@(private = "file")
Store_V1 :: struct {facts: Facts_V1, ui: UI_V1, notice: Notice_V1}

@(private = "file")
Facts_V1 :: struct {
	combatants: [2]Combatant_V1,
	activity: [2]Activity_V1,
	session: Session_V1,
}

@(private = "file")
Store_V2 :: struct {facts: Facts_V2, ui: UI_V1, notice: Notice_V1}

// Frozen v5, before neutral per-character contacts and cast origins.
@(private = "file")
Store_V5 :: struct {facts: Facts_V5, ui: UI_V1, notice: Notice_V3}

@(private = "file")
Facts_V5 :: struct {
	combatants: [2]Combatant_V3,
	activity: [2]Activity_V1,
	session: Session_V1,
	items: [2][16]Spell_V2,
	cooldowns: [2][16]f64,
	bodies: [2]Body_V5,
	knockbacks: [2][50]Knockback_V5,
	battle: Battle_V3,
	spells: [32]Spell_Effect_V4,
}

@(private = "file")
Body_V5 :: struct {x, y, starting_health: f64, lava_ticks: u32}

@(private = "file")
Knockback_V5 :: struct {x, y: f64}

// Frozen v4 contact-aware format, before fixed-distance knockback cohorts.
@(private = "file")
Store_V4 :: struct {facts: Facts_V4, ui: UI_V1, notice: Notice_V3}

@(private = "file")
Facts_V4 :: struct {
	combatants: [2]Combatant_V3,
	activity: [2]Activity_V1,
	session: Session_V1,
	items: [2][16]Spell_V2,
	cooldowns: [2][16]f64,
	bodies: [2]Body_V3,
	battle: Battle_V3,
	spells: [32]Spell_Effect_V4,
}

@(private = "file")
Spell_Effect_V4 :: struct {spell: Spell_V2, owner: u8, x, y, vx, vy, remaining: f64, contact: bool}

// Exact v3 shapes, before projectiles could remain alive after a dodge.
@(private = "file")
Store_V3 :: struct {facts: Facts_V3, ui: UI_V1, notice: Notice_V3}

@(private = "file")
Notice_V3 :: enum u8 {None, Saved, Loaded, Reset, Invalid_Data, Storage_Error, Rules_Undefined}

@(private = "file")
Facts_V3 :: struct {
	combatants: [2]Combatant_V3,
	activity: [2]Activity_V1,
	session: Session_V1,
	items: [2][16]Spell_V2,
	cooldowns: [2][16]f64,
	bodies: [2]Body_V3,
	battle: Battle_V3,
	spells: [32]Spell_Effect_V2,
}

@(private = "file")
Combatant_V3 :: struct {health, armor, power, speed, reflex, mastery: f64}

@(private = "file")
Body_V3 :: struct {x, y, vx, vy, starting_health: f64, lava_ticks: u32}

@(private = "file")
Battle_V3 :: struct {phase: Battle_Phase_V2, ticks, seed: u32}

@(private = "file")
UI_V1 :: struct {selected: i32, scroll: f32}

@(private = "file")
Notice_V1 :: enum u8 {None, Saved, Loaded, Reset, Invalid_Data, Storage_Error}

@(private = "file")
Facts_V2 :: struct {
	combatants: [2]Combatant_V1,
	activity: [2]Activity_V1,
	session: Session_V1,
	items: [2][16]Spell_V2,
	cooldowns: [2][16]f64,
	bodies: [2]Body_V2,
	battle: Battle_V2,
	spells: [32]Spell_Effect_V2,
}

// Retain the exact v1 shapes so older saves and per-tab recovery snapshots remain readable.
@(private = "file")
Combatant_V1 :: struct {health, armor, agility, speed, power: f64}

@(private = "file")
Activity_V1 :: struct {dodges, misses: u32, move_progress: f64}

@(private = "file")
Session_V1 :: struct {kills: u32, speed_index: u8}

@(private = "file")
Battle_V2 :: struct {phase: Battle_Phase_V2, ticks: u32}

// Exact v2 persistence shapes. Retain these alongside v1 for older tabs and saves.
@(private = "file")
Battle_Phase_V2 :: enum u8 {Picking, Active, Player_Won, Dummy_Won, Draw}

@(private = "file")
Body_V2 :: struct {x, y, vx, vy, starting_health: f64}

@(private = "file")
Spell_Effect_V2 :: struct {spell: Spell_V2, owner: u8, x, y, vx, vy, remaining: f64}

// -------------------------------- Procedures --------------------------------

// ---------------- Public ----------------

store_v1_to_v2 :: proc(old: Store_V1) -> Store_V2 {
	return {facts = facts_v1_to_v2(old.facts), ui = old.ui, notice = old.notice}
}

facts_v1_to_v2 :: proc(old: Facts_V1) -> Facts_V2 {
	return {combatants = old.combatants, activity = old.activity, session = old.session}
}

store_v2_to_v3 :: proc(old: Store_V2) -> Store_V3 {
	return {facts = facts_v2_to_v3(old.facts), ui = old.ui, notice = Notice_V3(old.notice)}
}

facts_v2_to_v3 :: proc(old: Facts_V2) -> Facts_V3 {
	result: Facts_V3
	for c, id in old.combatants {
		// Agility never affected practice combat; it is removed, not reinterpreted as Reflex.
		result.combatants[id] = {
			health = max(0, c.health), armor = max(0, c.armor), power = max(0, c.power), speed = max(0, c.speed),
			reflex = V3_NEW_STAT, mastery = V3_NEW_STAT,
		}
	}
	for a, id in old.activity {result.activity[id] = {a.dodges, a.misses, a.move_progress}}
	result.session = {old.session.kills, old.session.speed_index}
	result.items = old.items
	result.cooldowns = old.cooldowns
	for b, id in old.bodies {result.bodies[id] = {b.x, b.y, b.vx, b.vy, b.starting_health, 0}}
	result.battle = {phase = old.battle.phase, ticks = old.battle.ticks}
	result.spells = old.spells
	// Legacy combat had neither a random stream nor cumulative lava exposure to reconstruct.
	return result
}

store_v3_to_v4 :: proc(old: Store_V3) -> Store_V4 {
	return {facts = facts_v3_to_v4(old.facts), ui = old.ui, notice = old.notice}
}

facts_v3_to_v4 :: proc(old: Facts_V3) -> Facts_V4 {
	result: Facts_V4
	for c, id in old.combatants {result.combatants[id] = {c.health, c.armor, c.power, c.speed, c.reflex, c.mastery}}
	for a, id in old.activity {result.activity[id] = {a.dodges, a.misses, a.move_progress}}
	result.session = {old.session.kills, old.session.speed_index}
	for items, id in old.items {for spell, slot in items {result.items[id][slot] = spell}}
	result.cooldowns = old.cooldowns
	for b, id in old.bodies {result.bodies[id] = {b.x, b.y, b.vx, b.vy, b.starting_health, b.lava_ticks}}
	result.battle = {phase = old.battle.phase, ticks = old.battle.ticks, seed = old.battle.seed}
	for s, id in old.spells {
		// Old surviving projectiles cannot have a suppressed contact: v3 consumed
		// every colliding projectile, including dodged ones.
		result.spells[id] = {spell = s.spell, owner = s.owner,
			x = s.x, y = s.y, vx = s.vx, vy = s.vy, remaining = s.remaining}
	}
	return result
}

store_v4_to_v5 :: proc(old: Store_V4) -> Store_V5 {
	return {facts = facts_v4_to_v5(old.facts), ui = {old.ui.selected, old.ui.scroll}, notice = old.notice}
}

facts_v4_to_v5 :: proc(old: Facts_V4) -> Facts_V5 {
	result: Facts_V5
	for c, id in old.combatants {result.combatants[id] = {c.health, c.armor, c.power, c.speed, c.reflex, c.mastery}}
	for a, id in old.activity {result.activity[id] = {a.dodges, a.misses, a.move_progress}}
	result.session = {old.session.kills, old.session.speed_index}
	for items, id in old.items {for spell, slot in items {result.items[id][slot] = spell}}
	result.cooldowns = old.cooldowns
	for b, id in old.bodies {
		result.bodies[id] = {b.x, b.y, b.starting_health, b.lava_ticks}
		// Old drag retained 95% each 0.01s Tick: remaining distance = v * 0.2.
		// Preserve that remaining travel, now distributed over a fresh 0.5s curve.
		result.knockbacks[id][0] = {b.vx * 0.2, b.vy * 0.2}
	}
	result.battle = {phase = old.battle.phase, ticks = old.battle.ticks, seed = old.battle.seed}
	result.spells = old.spells
	return result
}

store_v5_to_v6 :: proc(old: Store_V5) -> state.Store {
	return {facts = facts_v5_to_v6(old.facts), ui = {old.ui.selected, old.ui.scroll}, notice = state.Notice(old.notice)}
}

facts_v5_to_v6 :: proc(old: Facts_V5) -> state.Facts {
	result: state.Facts
	for c, id in old.combatants {result.combatants[id] = {c.health, c.armor, c.power, c.speed, c.reflex, c.mastery}}
	for a, id in old.activity {result.activity[id] = {a.dodges, a.misses, a.move_progress}}
	result.session = {old.session.kills, old.session.speed_index}
	for items, id in old.items {for spell, slot in items {result.items[id][slot] = spell_v5_to_v6(spell)}}
	result.cooldowns = old.cooldowns
	for b, id in old.bodies {result.bodies[id] = {b.x, b.y, b.starting_health, b.lava_ticks}}
	for impulses, id in old.knockbacks {for impulse, age in impulses {result.knockbacks[id][age] = {impulse.x, impulse.y}}}
	result.battle = {phase = state.Battle_Phase(old.battle.phase), ticks = old.battle.ticks, seed = old.battle.seed}
	for s, id in old.spells {
		if s == (Spell_Effect_V4{}) {continue}
		effect := state.Spell_Effect{spell = spell_v5_to_v6(s.spell), caster = s.owner,
			x = s.x, y = s.y, vx = s.vx, vy = s.vy, remaining = s.remaining}
		if s.owner < 2 {
			effect.cast_x, effect.cast_y = old.bodies[s.owner].x, old.bodies[s.owner].y
			effect.contacts[1 - s.owner] = s.contact
			if s.spell == .Fireball || s.spell == .Swap {
				// Historical v5 projectiles spawned one body+spell radius ahead.
				// Reconstruct the cast point from their saved straight flight.
				elapsed := clamp(1.8 - s.remaining, 0, 1.8)
				speed := math.hypot(s.vx, s.vy)
				if speed > 0 {
					offset := f64(30) if s.spell == .Fireball else f64(32)
					effect.cast_x = s.x - s.vx * elapsed - s.vx / speed * offset
					effect.cast_y = s.y - s.vy * elapsed - s.vy / speed * offset
				}
			}
		}
		result.spells[id] = effect
	}
	return result
}

// ---------------- File ----------------

@(private = "file")
spell_v5_to_v6 :: proc(old: Spell_V2) -> catalog.Spell {
	switch old {
	case .None: return .None
	case .Fireball: return .Fireball
	case .Lightning: return .Lightning
	case .Meteor: return .Meteor
	case .Teleport: return .Teleport
	case .Swap: return .Swap
	}
	unreachable()
}
