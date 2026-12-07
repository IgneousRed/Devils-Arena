package views

// -------------------------------- Imports --------------------------------

// ---------------- Project ----------------

import "../catalog"
import "../state"

// -------------------------------- Constants --------------------------------

// ---------------- Public ----------------

DAMAGE_LABEL_SECONDS :: f32(1)

LAVA_LABEL_SECONDS :: f32(0.7)

// -------------------------------- Types --------------------------------

// ---------------- Public ----------------

Overview :: struct {
	selected: i32,
	stats: [6]f64,
	activity: state.Activity,
	kills: u32,
	simulation_speed: u8,
	critical_chance, dodge_chance, cooldown_rate: f64,
	critical_defined, dodge_defined, cooldown_defined: bool,
}

Battle_Outcomes :: struct {critical, dodge, self_critical, self_dodge, self_defined: [2]bool}

// Per-Tick derived output, never saved or published as authoritative facts.
Damage_Events :: struct {
	hits: [(catalog.EFFECT_LIMIT + 1) * catalog.COMBATANT_COUNT]Damage_Hit,
	count: int,
	lava: [catalog.COMBATANT_COUNT]f64,
	lava_active: [catalog.COMBATANT_COUNT]bool,
}

Damage_Hit :: struct {target: u8, x, y, amount: f64, critical: bool}

// Caller-owned presentation history. Reconstructed from successful Ticks only.
Damage_Feedback :: struct {
	labels: [128]Damage_Label,
	next_label: int,
	lava: [catalog.COMBATANT_COUNT]Lava_Label,
}

Damage_Label :: struct {x, y, amount: f64, remaining: f32, critical: bool}

Lava_Label :: struct {amount: f64, remaining: f32, active: bool}
