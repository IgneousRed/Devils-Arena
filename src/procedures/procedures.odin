package procedures

// -------------------------------- Imports --------------------------------

// ---------------- Odin ----------------

import "core:math"
import "core:math/rand"

// ---------------- Project ----------------

import "../catalog"
import "../engine"
import "../functions"
import "../state"
import "../views"

// -------------------------------- Constants --------------------------------

// ---------------- Public ----------------

// Provisional lava tuning; starting HP supplies the common stat-scale reference.
LAVA_SCALE :: f64(1e-8)

// ---------------- File ----------------

@(private = "file")
SPAWN_OFFSET :: f64(170)

// -------------------------------- Types --------------------------------

// ---------------- File ----------------

// Tick-local increments: no effect reads another effect's output.
@(private = "file")
Battle_Change :: struct {health, armor, x, y, knockback_x, knockback_y: f64}

// -------------------------------- Procedures --------------------------------

// ---------------- Public ----------------

reduce :: proc(tx: ^engine.Transaction, command: state.Command) {
	switch command.kind {
	case .Select:
		tx.data.ui.selected = command.combatant
	case .Cycle_Speed:
		tx.data.facts.session.speed_index = (tx.data.facts.session.speed_index + 1) % u8(len(catalog.SIMULATION_SPEEDS))
	case .Scroll:
		tx.data.ui.scroll = command.scroll
	case .Reset:
		tx.data = {notice = .Reset}
	case .Pick:
		if tx.data.facts.battle.phase != .Picking || command.spell <= .None || command.spell > .Swap {return}
		for items in tx.data.facts.items {if functions.item_slot(items, command.spell) >= 0 {return}}
		for &spell in tx.data.facts.items[0] {if spell == .None {spell = command.spell; break}}
	case .Start_Battle:
		if tx.data.facts.battle.phase != .Picking || !functions.has_items(tx.data.facts.items[0]) {return}
		start_battle(&tx.data.facts)
		tx.data.ui.scroll = 0
		tx.data.notice = .None
	case .Restart_Battle:
		if tx.data.facts.battle.phase != .Picking {start_battle(&tx.data.facts); tx.data.ui.scroll = 0; tx.data.notice = .None}
	case .Pick_Items:
		tx.data.facts.battle = {seed = tx.data.facts.battle.seed}
		tx.data.facts.spells = {}
		tx.data.facts.knockbacks = {}
		tx.data.facts.cooldowns = {}
		for &body in tx.data.facts.bodies {body.lava_ticks = 0}
		tx.data.ui.scroll = 0
		tx.data.notice = .None
	case .None, .Save, .Load:
	}
}

stage_load :: proc(tx: ^engine.Transaction, facts: state.Facts) {
	tx.data = {facts = facts, notice = .Loaded}
}

start_battle :: proc(facts: ^state.Facts) {
	seed := facts.battle.seed + 1
	for &body, id in facts.bodies {
		base := catalog.STARTING_STAT
		body = {x = -SPAWN_OFFSET if id == 0 else SPAWN_OFFSET, starting_health = base}
		facts.combatants[id] = {base, base, base, base, base, base}
	}
	for items, id in facts.items {
		for spell, slot in items {facts.cooldowns[id][slot] = catalog.SPELLS[spell].cooldown}
	}
	facts.spells = {}
	facts.knockbacks = {}
	facts.battle = {phase = .Active, seed = seed}
}

battle_tick :: proc(facts: ^state.Facts, inputs: [catalog.COMBATANT_COUNT]state.Battle_Input, damage: ^views.Damage_Events = nil) -> bool {
	if damage != nil {damage^ = {}}
	if facts.battle.phase != .Active {return true}
	before := facts^
	outcomes, defined := battle_outcomes(&before)
	if !defined {return false}
	changes: [catalog.COMBATANT_COUNT]Battle_Change
	facts.knockbacks = {}
	dt := catalog.TICK_SECONDS
	radius := functions.arena_radius(before.battle.ticks)
	for body, id in before.bodies {
		input := inputs[id]
		mx, my := clamp(input.move_x, -1, 1), clamp(input.move_y, -1, 1)
		length := math.sqrt(mx * mx + my * my)
		if length > 1 {mx /= length; my /= length}
		changes[id] = {x = mx * catalog.MOVE_SPEED * dt, y = my * catalog.MOVE_SPEED * dt}
		for impulse, age in before.knockbacks[id] {
			if impulse.x == 0 && impulse.y == 0 {continue}
			fraction := functions.knockback_fraction(age + 1) - functions.knockback_fraction(age)
			changes[id].x += impulse.x * fraction
			changes[id].y += impulse.y * fraction
			if age + 1 < catalog.KNOCKBACK_TICKS {facts.knockbacks[id][age + 1] = impulse}
		}
		if body.x * body.x + body.y * body.y > radius * radius {
			facts.bodies[id].lava_ticks += 1
			exposure := f64(facts.bodies[id].lava_ticks)
			lava_damage := body.starting_health * (LAVA_SCALE * exposure * exposure)
			health, armor := functions.armor_damage(before.combatants[id], lava_damage)
			changes[id].health -= health
			changes[id].armor -= armor
			if damage != nil {damage.lava[id], damage.lava_active[id] = health, true}
		}
	}
	for &spell in facts.spells {
		if spell.spell == .None {continue}
		if spell.remaining <= 0 {spell = {}; continue}
		previous := spell.remaining
		spell.remaining = max(0, previous - dt)
		definition := catalog.SPELLS[spell.spell]
		switch spell.spell {
		case .Fireball, .Swap:
			nx, ny := spell.x + spell.vx * dt, spell.y + spell.vy * dt
			contact_radius := catalog.BODY_RADIUS + definition.radius
			entries: [catalog.COMBATANT_COUNT]f64
			eligible: [catalog.COMBATANT_COUNT]bool
			contacts: [catalog.COMBATANT_COUNT]bool
			for body, target in before.bodies {
				starts_inside := functions.segment_hits(spell.x, spell.y, spell.x, spell.y, body.x, body.y, contact_radius)
				entry, collides := functions.segment_entry(spell.x, spell.y, nx, ny, body.x, body.y, contact_radius)
				entries[target], eligible[target] = entry, collides && (!spell.contacts[target] || !starts_inside)
				contacts[target] = functions.segment_hits(nx, ny, nx, ny, body.x, body.y, contact_radius)
			}
			// Successful hits consume the projectile; dodges let it continue to
			// later contacts in the same sweep. Equal entries use stable ID order.
			order := [2]int{0, 1}
			if entries[1] < entries[0] {order = {1, 0}}
			for target in order {
				if !eligible[target] {continue}
				caster := int(spell.caster)
				self_swap := spell.spell == .Swap && caster == target
				if !self_swap && caster == target && !outcomes.self_defined[caster] {
					facts^ = before
					if damage != nil {damage^ = {}}
					return false
				}
				multiplier := f64(1) if self_swap else functions.spell_multiplier(outcomes, caster, target)
				if multiplier == 0 {continue}
				body := before.bodies[target]
				if self_swap {
					changes[target].x += spell.cast_x - body.x
					changes[target].y += spell.cast_y - body.y
				} else if spell.spell == .Swap {
					source := before.bodies[caster]
					changes[caster].x += body.x - source.x
					changes[caster].y += body.y - source.y
					changes[target].x += source.x - body.x
					changes[target].y += source.y - body.y
				} else {hit(&before, &changes[target], target, definition, multiplier, spell.vx, spell.vy, damage)}
				spell = {}
				break
			}
			if spell.spell != .None {spell.contacts, spell.x, spell.y = contacts, nx, ny}
		case .Meteor:
			if previous > catalog.METEOR_FLASH_SECONDS && spell.remaining <= catalog.METEOR_FLASH_SECONDS {
				for body, target in before.bodies {
					dx, dy := body.x - spell.x, body.y - spell.y
					if dx * dx + dy * dy > (definition.radius + catalog.BODY_RADIUS) * (definition.radius + catalog.BODY_RADIUS) {continue}
					caster := int(spell.caster)
					if caster == target && !outcomes.self_defined[caster] {
						facts^ = before
						if damage != nil {damage^ = {}}
						return false
					}
					multiplier := functions.spell_multiplier(outcomes, caster, target)
					if multiplier != 0 {hit(&before, &changes[target], target, definition, multiplier, dx, dy, damage)}
				}
			}
		case .None, .Lightning, .Teleport:
		}
		if spell.remaining == 0 {spell = {}}
	}
	// New persistent spells begin advancing next Tick, from the starting snapshot's origin.
	for input, id in inputs {
		progress := dt * functions.cooldown_rate(before.combatants[id].speed, before.combatants[1 - id].speed)
		// Inventory order is presentation data. Resolve saturated pools in stable
		// player/spell order, using only the starting inventory and cooldowns.
		for spell in catalog.Spell.Fireball..=catalog.Spell.Swap {
			slot := functions.item_slot(before.items[id], spell)
			if slot < 0 {continue}
			remaining := before.cooldowns[id][slot] - progress
			if spell in input.casts && remaining <= 0 {
				effect_slot := -1
				cosmetic_slot := -1
				for existing, candidate in facts.spells {
					if existing.spell == .None {effect_slot = candidate; break}
					if existing.spell == .Lightning || existing.spell == .Teleport {
						if cosmetic_slot < 0 || existing.remaining < facts.spells[cosmetic_slot].remaining {cosmetic_slot = candidate}
					}
				}
				// Persistent effects need a free or reclaimable cosmetic slot;
				// instant effects still execute when their flash cannot be stored.
				persistent := spell == .Fireball || spell == .Swap || spell == .Meteor
				if effect_slot < 0 && persistent {effect_slot = cosmetic_slot}
				if effect_slot >= 0 || !persistent {
					definition := catalog.SPELLS[spell]
					caster := before.bodies[id]
					target_id := 1 - id
					target := before.bodies[target_id]
					// Keep cursor direction independent of world-bounded destinations.
					ax, ay := input.aim_x, input.aim_y
					if ax == caster.x && ay == caster.y {ax, ay = target.x, target.y}
					dx, dy := functions.direction(ax - caster.x, ay - caster.y)
					effect := state.Spell_Effect{spell = spell, caster = u8(id), x = caster.x, y = caster.y,
						cast_x = caster.x, cast_y = caster.y, remaining = definition.lifetime}
					switch spell {
					case .Fireball, .Swap:
						effect.vx, effect.vy = dx * definition.projectile_speed, dy * definition.projectile_speed
						effect.contacts[id] = true
					case .Lightning:
						effect.vx, effect.vy = dx * definition.range, dy * definition.range
						multiplier := functions.spell_multiplier(outcomes, id, target_id)
						if multiplier != 0 && functions.segment_hits(caster.x, caster.y, caster.x + effect.vx, caster.y + effect.vy,
							target.x, target.y, catalog.BODY_RADIUS + definition.radius) {
							hit(&before, &changes[target_id], target_id, definition, multiplier, dx, dy, damage)
						}
					case .Meteor:
						effect.x, effect.y = ax, ay
					case .Teleport:
						distance := min(definition.range, math.hypot(ax - caster.x, ay - caster.y))
						changes[id].x += dx * distance
						changes[id].y += dy * distance
					case .None:
					}
					if effect_slot >= 0 {facts.spells[effect_slot] = effect}
					remaining += definition.cooldown
				}
			}
			facts.cooldowns[id][slot] = max(0, remaining)
		}
	}
	for change, id in changes {
		body := before.bodies[id]
		facts.bodies[id].x, facts.bodies[id].y = body.x + change.x, body.y + change.y
		facts.knockbacks[id][0] = {change.knockback_x, change.knockback_y}
		stats := before.combatants[id]
		facts.combatants[id].health = max(0, stats.health + change.health)
		facts.combatants[id].armor = max(0, stats.armor + change.armor)
	}
	facts.battle.ticks += 1
	player, dummy := facts.combatants[0].health, facts.combatants[1].health
	if player == 0 || dummy == 0 || facts.battle.ticks == catalog.BATTLE_TICKS {
		facts.battle.phase = .Player_Won if player > dummy else .Dummy_Won if dummy > player else .Draw
		if dummy == 0 && player > 0 && facts.session.kills < max(u32) {facts.session.kills += 1}
	}
	return true
}

// RNG advancement stays in procedures, using only this Tick's private generator.
battle_outcomes :: proc(facts: ^state.Facts) -> (outcomes: views.Battle_Outcomes, ok: bool) {
	// Do not invent the deliberately deferred 0/0 rules. Callers leave this Tick unpublished.
	for c, id in facts.combatants {
		opponent := facts.combatants[1 - id]
		// Visiting both players also checks the reversed Reflex/Mastery pairing.
		if max(c.health, c.armor) == 0 || max(c.speed, opponent.speed) == 0 ||
		   max(c.mastery, opponent.reflex) == 0 {return}
	}
	// Randomness is reconstructible from seed and Tick; no RNG cache needs saving.
	random := rand.create(u64(facts.battle.seed) << 32 | u64(facts.battle.ticks))
	generator := rand.default_random_generator(&random)
	for c, id in facts.combatants {
		opponent := facts.combatants[1 - id]
		critical_roll, dodge_roll := rand.float64(generator), rand.float64(generator)
		outcomes.critical[id] = critical_roll < functions.stat_share(c.mastery, opponent.reflex)
		outcomes.dodge[id] = dodge_roll < functions.stat_share(c.reflex, opponent.mastery)
		outcomes.self_defined[id] = max(c.mastery, c.reflex) > 0
		if outcomes.self_defined[id] {
			outcomes.self_critical[id] = critical_roll < functions.stat_share(c.mastery, c.reflex)
			outcomes.self_dodge[id] = dodge_roll < functions.stat_share(c.reflex, c.mastery)
		}
	}
	return outcomes, true
}

// ---------------- File ----------------

@(private = "file")
hit :: proc(before: ^state.Facts, change: ^Battle_Change, target: int, definition: catalog.Spell_Definition, multiplier, x, y: f64, damage_events: ^views.Damage_Events) {
	dx, dy := functions.direction(x, y)
	damage := definition.damage * before.bodies[target].starting_health * multiplier
	health, armor := functions.armor_damage(before.combatants[target], damage)
	change.health -= health
	change.armor -= armor
	change.knockback_x += dx * definition.knockback * multiplier
	change.knockback_y += dy * definition.knockback * multiplier
	if damage_events != nil && health > 0 {
		// A blast can hit each character; Lightning ignores only its initial caster contact.
		damage_events.hits[damage_events.count] = {target = u8(target), x = before.bodies[target].x,
			y = before.bodies[target].y, amount = health, critical = multiplier == 2}
		damage_events.count += 1
	}
}
