#+private file
package src

// -------------------------------- Imports --------------------------------

// ---------------- Vendor ----------------

import rl "vendor:raylib"
import gl "vendor:raylib/rlgl"

// ---------------- Odin ----------------

import "core:fmt"
import "core:math"
import "core:strings"

// ---------------- Project ----------------

import "catalog"
import "effects"
import "engine"
import "functions"
import imui "odin_ui:raylib"
import "state"
import "views"

// -------------------------------- Constants --------------------------------

// ---------------- Package ----------------

@(private = "package")
SCROLL_PIXELS :: f32(30)

// ---------------- File ----------------

INITIAL_WIDTH :: 960

INITIAL_HEIGHT :: 800

FONT_SIZE :: 48

MAX_FRAME_SECONDS :: f64(0.1)

FONT_DATA :: #load("../asset/AtkinsonHyperlegibleNext-SemiBold.ttf", []u8)

BACKGROUND :: rl.Color{19, 16, 22, 255}

PANEL :: rl.Color{32, 26, 36, 255}

CONTROL :: rl.Color{51, 40, 55, 255}

ACCENT :: rl.Color{123, 49, 65, 255}

INK :: rl.Color{239, 228, 214, 255}

MUTED :: rl.Color{180, 163, 170, 255}

TEXT_SIZE :: f32(18)

TITLE_SIZE :: f32(30)

PADDING :: f32(16)

GAP :: f32(12)

CORNER_RADIUS :: f32(6)

PICKER_CARD_WIDTH :: f32(280)

ARENA_MARKER_COUNT :: 16

LAVA_COLOR :: rl.Color{96, 36, 38, 255}

LAVA_EDGE_COLOR :: rl.Color{224, 99, 57, 255}

ARENA_COLOR :: rl.Color{49, 47, 55, 255}

ARENA_GUIDE_COLOR :: rl.Color{66, 61, 71, 255}

ARENA_MARKER_COLOR :: rl.Color{133, 101, 87, 255}

AIM_COLOR :: rl.Color{107, 116, 138, 255}

LIGHTNING_EDGE_COLOR :: rl.Color{63, 105, 149, 255}

METEOR_WARNING_COLOR :: rl.Color{128, 62, 60, 255}

PLAYER_COLOR :: rl.Color{121, 182, 230, 255}

DUMMY_COLOR :: rl.Color{220, 127, 107, 255}

BODY_SHADOW_COLOR :: rl.Color{20, 18, 24, 160}

BODY_OUTLINE_COLOR :: rl.Color{26, 23, 33, 255}

BODY_FACE_COLOR :: rl.Color{38, 32, 45, 255}

STAFF_COLOR :: rl.Color{172, 145, 114, 255}

INPUT_KEYS :: [state.Input_Key]rl.KeyboardKey{
	.W = .W, .A = .A, .S = .S, .D = .D, .Q = .Q, .E = .E, .R = .R, .F = .F, .Space = .SPACE,
	.Left_Control = .LEFT_CONTROL, .Right_Control = .RIGHT_CONTROL, .Left_Super = .LEFT_SUPER,
	.Right_Super = .RIGHT_SUPER, .Left_Alt = .LEFT_ALT, .Right_Alt = .RIGHT_ALT,
}

// -------------------------------- Globals --------------------------------

// ---------------- Package ----------------

// GPU resources are reconstructed on startup and never saved as authoritative facts.
@(private = "package")
app_font: rl.Font

// Open utility panels are transient boundary resources, not saved game facts.
@(private = "package")
open_panel: Panel

@(private = "package")
damage_feedback: views.Damage_Feedback

// ---------------- File ----------------

// The picker keeps the saved offset while a second scroll region is visible.
picker_panel_scroll: f32

@(rodata)
NOTICE_TEXT := [state.Notice]string{
	.None = "",
	.Saved = "Game saved.",
	.Loaded = "Save loaded.",
	.Reset = "Items and battle reset.",
	.Invalid_Data = "Unable to load or apply invalid data. Current state retained.",
	.Storage_Error = "Unable to save. Storage is unavailable or full.",
	.Rules_Undefined = "Combat paused: a zero-stat ratio needs a rule. Progress is retained; restart restores base stats.",
}

@(rodata)
SPELL_BINDINGS := [catalog.Spell]Spell_Binding{
	.None = {},
	.Fireball = {.Q, "Q"}, .Lightning = {.E, "E"}, .Meteor = {.R, "R"},
	.Teleport = {.F, "F"}, .Swap = {.Space, "Space"},
}

@(rodata)
SPELL_COLORS := [catalog.Spell]rl.Color{
	.None = MUTED,
	.Fireball = {255, 152, 75, 255},
	.Lightning = {132, 211, 255, 255},
	.Meteor = {249, 99, 91, 255},
	.Teleport = {156, 149, 255, 255},
	.Swap = {112, 226, 189, 255},
}

// Runtime clock only schedules simulation; committed battle state contains whole ticks.
tick_accumulator: f64

// -------------------------------- Types --------------------------------

// ---------------- Package ----------------

@(private = "package")
Frame :: struct {
	layout: imui.UI,
	buttons: [dynamic]Button,
	panel, picker: int,
	arena: int,
	health: [catalog.COMBATANT_COUNT]int,
}

// ---------------- File ----------------

Button :: struct {node: int, command: state.Command, panel: Panel, toggle, active: bool}

Panel :: enum {None, Menu, Controls, Details, Inspector, Clear_Progress}

Spell_Binding :: struct {key: state.Input_Key, label: string}

// -------------------------------- Procedures --------------------------------

// ---------------- Package ----------------

@(private = "package")
init_game :: proc() {
	damage_feedback = {}
	open_panel = .None
	picker_panel_scroll = 0
	rl.SetConfigFlags({.MSAA_4X_HINT, .WINDOW_RESIZABLE})
	rl.InitWindow(INITIAL_WIDTH, INITIAL_HEIGHT, catalog.GAME_TITLE)
	rl.SetExitKey(.KEY_NULL)
	app_font = rl.LoadFontFromMemory(".ttf", raw_data(FONT_DATA), i32(len(FONT_DATA)), FONT_SIZE, nil, 0)
	rl.SetTextureFilter(app_font.texture, .BILINEAR)
	tx := engine.begin()
	if !engine.commit(&tx) {panic("Initial state is invalid")}
}

@(private = "package")
sample_frame :: proc(pixel_ratio, scroll: f32) -> state.Frame_Input {
	mouse := rl.GetMousePosition()
	input := state.Frame_Input{
		width = rl.GetScreenWidth(), height = rl.GetScreenHeight(), pixel_ratio = pixel_ratio, scroll = scroll,
		mouse_x = mouse.x, mouse_y = mouse.y, seconds = f64(rl.GetFrameTime()), focused = rl.IsWindowFocused(),
		left_pressed = rl.IsMouseButtonPressed(.LEFT), save_pressed = rl.IsKeyPressed(.F5), load_pressed = rl.IsKeyPressed(.F9),
	}
	for key, name in INPUT_KEYS {if rl.IsKeyDown(key) {input.keys += {name}}}
	return input
}

@(private = "package")
update_game :: proc(sample: state.Frame_Input, storage_input: state.Storage_Result = {}, replay := false, draw := true) {
	defer free_all(context.temp_allocator)
	functions.advance_damage_feedback(&damage_feedback, f32(min(sample.seconds, MAX_FRAME_SECONDS)))
	storage := storage_input
	if !replay {effects.record_event({kind = .Frame, frame = sample})}
	if sample.close {return}
	pixel_ratio, scroll_delta := sample.pixel_ratio, sample.scroll
	width := f32(sample.width) / pixel_ratio
	height := f32(sample.height) / pixel_ratio
	mouse := rl.Vector2{sample.mouse_x, sample.mouse_y} / pixel_ratio
	focused := sample.focused
	tx := engine.begin()
	frame: Frame
	compose(&frame, tx.data, width, height)
	composed_revision := tx.revision
	// Resolve the whole frame's input against the same starting layout and facts.
	input: state.Battle_Input
	if frame.arena >= 0 {
		center, scale := arena_geometry(&frame)
		if !(scale <= 0) {
			player := tx.data.facts.bodies[0]
			input = state.Battle_Input{aim_x = player.x + f64((mouse.x - center.x) / scale), aim_y = player.y + f64((mouse.y - center.y) / scale)}
			if .W in sample.keys {input.move_y -= 1}
			if .S in sample.keys {input.move_y += 1}
			if .A in sample.keys {input.move_x -= 1}
			if .D in sample.keys {input.move_x += 1}
			if open_panel == .None && imui.contains(&frame.layout, frame.arena, mouse) {
				for binding, spell in SPELL_BINDINGS {
					if spell != .None && binding.key in sample.keys {input.casts += {spell}}
				}
			}
		}
	}
	command: state.Command
	previous_panel_scroll := picker_panel_scroll
	shortcut_modifier := sample.keys & {.Left_Control, .Right_Control, .Left_Super, .Right_Super, .Left_Alt, .Right_Alt} != {}
	if !shortcut_modifier {
		if sample.save_pressed {command = {kind = .Save}}
		if sample.load_pressed {command = {kind = .Load}}
	}
	if sample.left_pressed {
		command = {}
		for button in frame.buttons {
			if imui.contains(&frame.layout, button.node, mouse) {
				if button.toggle {
					open_panel = .None if open_panel == button.panel else button.panel
					picker_panel_scroll = 0
				} else {command = button.command}
				break
			}
		}
	}
	if command.kind == .None && scroll_delta != 0 {
		over_panel := imui.contains(&frame.layout, frame.panel, mouse)
		if over_panel || imui.contains(&frame.layout, frame.picker, mouse) {
			node := &frame.layout.nodes[frame.panel if over_panel else frame.picker]
			offset := clamp(min(node.style.scroll_offset, node.max_scroll) + scroll_delta, 0, node.max_scroll)
			if over_panel && frame.picker >= 0 {picker_panel_scroll = offset}
			else {command = {kind = .Scroll, scroll = offset}}
		}
	}
	if command.kind != .None {
		if effects.execute(command, &storage, replay) {
			#partial switch command.kind {
			case .Reset, .Load, .Start_Battle, .Restart_Battle, .Pick_Items:
				tick_accumulator = 0
				input = {}
				open_panel = .None
				damage_feedback = {}
			}
		}
		tx = engine.begin()
	}
	if shortcut_modifier || !focused {input = {}}
	if tx.data.facts.battle.phase == .Active && focused {
		// Cap catch-up work after a suspended tab; never advance combat while it is hidden.
		tick_accumulator += min(sample.seconds, MAX_FRAME_SECONDS) * f64(catalog.SIMULATION_SPEEDS[tx.data.facts.session.speed_index])
		ticks := int(tick_accumulator / catalog.TICK_SECONDS)
		for _ in 0..<ticks {
			damage: views.Damage_Events
			if !effects.tick(input, &damage) {break}
			functions.apply_damage_feedback(&damage_feedback, damage)
		}
		tick_accumulator -= f64(ticks) * catalog.TICK_SECONDS
	} else {tick_accumulator = 0}
	if engine.begin().data.facts.battle.phase != .Active {for &lava in damage_feedback.lava {lava.active = false}}
	if !draw {return}
	tx = engine.begin()
	if tx.revision != composed_revision || sample.left_pressed || previous_panel_scroll != picker_panel_scroll {
		compose(&frame, tx.data, width, height)
	}
	rl.BeginDrawing()
	rl.ClearBackground(BACKGROUND)
	gl.PushMatrix()
	gl.Scalef(pixel_ratio, pixel_ratio, 1)
	imui.draw(&frame.layout, pixel_ratio)
	if frame.arena >= 0 {
		for node, id in frame.health {
			rect := frame.layout.nodes[node].rect
			ratio := clamp(tx.data.facts.combatants[id].health / tx.data.facts.bodies[id].starting_health, 0, 1)
			rl.DrawRectangleV({rect.x, rect.y}, {rect.width * f32(ratio), rect.height}, PLAYER_COLOR if id == 0 else DUMMY_COLOR)
		}
	}
	if imui.begin_clip(&frame.layout, frame.arena, pixel_ratio) {
		facts := tx.data.facts
		defer rl.EndScissorMode()
		origin, scale := arena_geometry(&frame)
		camera := facts.bodies[0]
		center := arena_point(0, 0, camera, origin, scale)
		radius := f32(functions.arena_radius(facts.battle.ticks)) * scale
		rect := frame.layout.nodes[frame.arena].rect
		rl.DrawRectangleV({rect.x, rect.y}, {rect.width, rect.height}, LAVA_COLOR)
		rl.DrawCircleV(center, radius + 9 * scale, LAVA_EDGE_COLOR)
		rl.DrawCircleV(center, radius, ARENA_COLOR)
		rl.DrawCircleLinesV(center, radius * 0.65, ARENA_GUIDE_COLOR)
		rl.DrawCircleLinesV(center, radius * 0.3, ARENA_GUIDE_COLOR)
		for i in 0..<ARENA_MARKER_COUNT {
			angle := f32(i) * 2 * math.PI / ARENA_MARKER_COUNT
			point := center + rl.Vector2{math.cos(angle), math.sin(angle)} * (radius - 16 * scale)
			rl.DrawCircleV(point, 3 * scale, ARENA_MARKER_COLOR)
		}
		if facts.battle.phase == .Active && imui.contains(&frame.layout, frame.arena, mouse) {
			dx, dy := functions.direction(f64(mouse.x - origin.x), f64(mouse.y - origin.y))
			rl.DrawLineEx(origin, origin + rl.Vector2{f32(dx), f32(dy)} * 90 * scale, 1, AIM_COLOR)
			rl.DrawCircleLinesV(mouse, 7, INK)
			rl.DrawLineEx(mouse - {10, 0}, mouse + {10, 0}, 1, INK)
			rl.DrawLineEx(mouse - {0, 10}, mouse + {0, 10}, 1, INK)
		}
		for spell in facts.spells {
			if spell.spell == .None {continue}
			point := arena_point(spell.x, spell.y, camera, origin, scale)
			color := SPELL_COLORS[spell.spell]
			definition := catalog.SPELLS[spell.spell]
			switch spell.spell {
			case .Fireball, .Swap:
				dx, dy := functions.direction(spell.vx, spell.vy)
				rl.DrawLineEx(point, point - rl.Vector2{f32(dx), f32(dy)} * 35 * scale, 8 * scale, color)
				rl.DrawCircleV(point, f32(definition.radius) * scale, color)
				rl.DrawCircleV(point, 5 * scale, INK)
			case .Lightning:
				end := point + rl.Vector2{f32(spell.vx), f32(spell.vy)} * scale
				rl.DrawLineEx(point, end, 10 * scale, LIGHTNING_EDGE_COLOR)
				rl.DrawLineEx(point, end, 3 * scale, color)
			case .Meteor:
				blast := f32(definition.radius) * scale
				rl.DrawCircleLinesV(point, blast, color)
				if spell.remaining <= catalog.METEOR_FLASH_SECONDS {rl.DrawCircleV(point, blast, color)}
				else {rl.DrawCircleV(point, blast * f32(1 - spell.remaining / definition.lifetime), METEOR_WARNING_COLOR)}
			case .Teleport:
				rl.DrawCircleLinesV(point, 42 * scale * f32(spell.remaining / definition.lifetime), color)
			case .None:
			}
		}
		for body, id in facts.bodies {
			point := arena_point(body.x, body.y, camera, origin, scale)
			color := PLAYER_COLOR if id == 0 else DUMMY_COLOR
			rl.DrawEllipse(i32(point.x), i32(point.y + 18 * scale), 24 * scale, 10 * scale, BODY_SHADOW_COLOR)
			rl.DrawCircleV(point, 24 * scale, BODY_OUTLINE_COLOR)
			rl.DrawTriangle(point + {0, -28 * scale}, point + {-19 * scale, 17 * scale}, point + {19 * scale, 17 * scale}, color)
			rl.DrawCircleV(point + {0, -2 * scale}, 10 * scale, BODY_FACE_COLOR)
			rl.DrawCircleV(point + {-4 * scale, -2 * scale}, 2 * scale, INK)
			rl.DrawCircleV(point + {4 * scale, -2 * scale}, 2 * scale, INK)
			rl.DrawLineEx(point + {23 * scale, -19 * scale}, point + {23 * scale, 23 * scale}, 3 * scale, STAFF_COLOR)
			rl.DrawCircleV(point + {23 * scale, -22 * scale}, 5 * scale, color)

		}
		for label, index in damage_feedback.labels {
			if label.remaining <= 0 {continue}
			point := arena_point(label.x, label.y, camera, origin, scale)
			point += {f32(index % 3 - 1) * 20, -44 - f32(index % 3) * 18 - (1 - label.remaining / views.DAMAGE_LABEL_SECONDS) * 30}
			color := SPELL_COLORS[.Fireball] if label.critical else INK
			color.a = u8(255 * clamp(label.remaining / views.DAMAGE_LABEL_SECONDS * 3, 0, 1))
			draw_damage_number(functions.damage_text(label.amount, label.critical), point, color)
		}
		for lava, id in damage_feedback.lava {
			if lava.amount <= 0 || lava.remaining <= 0 {continue}
			body := facts.bodies[id]
			point := arena_point(body.x, body.y, camera, origin, scale) + {0, 28}
			color := LAVA_EDGE_COLOR
			color.a = u8(255 * clamp(lava.remaining / views.LAVA_LABEL_SECONDS, 0, 1))
			draw_damage_number(functions.damage_text(lava.amount, false), point, color)
		}

	}
	gl.PopMatrix()
	rl.EndDrawing()
}

@(private = "package")
compose :: proc(frame: ^Frame, data: state.Store, width, height: f32) {
	frame.buttons = make([dynamic]Button, context.temp_allocator)
	frame.arena, frame.panel, frame.picker = -1, -1, -1
	facts := data.facts
	picking := facts.battle.phase == .Picking
	available := max(1, width - PADDING * 2)
	imui.begin(&frame.layout, width, height, {direction = .vertical, padding = {PADDING, PADDING, PADDING, PADDING}, gap = GAP, alignment = {horizontal = .stretch, vertical = .start}}, storage = frame.layout.nodes)
	if width >= 600 {imui.row(&frame.layout, {width = imui.grow(), gap = GAP})}
	imui.paragraph(&frame.layout, app_font, catalog.GAME_TITLE, TITLE_SIZE, INK)
	if width >= 600 {imui.space(&frame.layout)}
	imui.row(&frame.layout, {gap = GAP})
	panel_button(frame, "Menu", .Menu)
	panel_button(frame, "Controls", .Controls)
	when ODIN_DEBUG || #config(WEB_DEVELOPMENT, false) {panel_button(frame, "Inspect", .Inspector)}
	imui.close(&frame.layout)
	if width >= 600 {imui.close(&frame.layout)}
	if data.notice != .None {imui.paragraph(&frame.layout, app_font, NOTICE_TEXT[data.notice], TEXT_SIZE, INK)}
	if open_panel != .None {
		frame.panel = imui.column(&frame.layout, {width = imui.grow(), height = imui.fixed(min(300, height * 0.4)),
			gap = GAP, padding = {GAP, GAP, GAP, GAP}, background = PANEL,
			scroll = true, scroll_offset = picker_panel_scroll if picking else data.ui.scroll, scroll_color = MUTED})
		switch open_panel {
		case .None:
		case .Menu:
			imui.paragraph(&frame.layout, app_font, "Session", TEXT_SIZE, INK)
			imui.row(&frame.layout, {gap = GAP})
			button(frame, "Save", {kind = .Save})
			button(frame, "Load", {kind = .Load})
			imui.close(&frame.layout)
			if !picking {
				button(frame, "Restart battle", {kind = .Restart_Battle})
				button(frame, "Pick spells", {kind = .Pick_Items})
			}
			panel_button(frame, "Battle details", .Details)
			panel_button(frame, "Clear progress...", .Clear_Progress)
		case .Clear_Progress:
			imui.paragraph(&frame.layout, app_font, "Clear picked spells and the current battle? Your saved game is not deleted.", TEXT_SIZE, INK)
			button(frame, "Clear progress", {kind = .Reset})
			panel_button(frame, "Cancel", .Menu)
		case .Controls:
			imui.paragraph(&frame.layout, app_font, "WASD move / Mouse aim / Hold a spell key to cast when ready", TEXT_SIZE, INK)
			for spell in catalog.Spell.Fireball..=catalog.Spell.Swap {
				definition := catalog.SPELLS[spell]
				imui.paragraph(&frame.layout, app_font, fmt.tprintf("[%s] %s: %s", SPELL_BINDINGS[spell].label, definition.name, definition.description), TEXT_SIZE, INK)
			}
			imui.paragraph(&frame.layout, app_font, "Point inside the arena view to cast. Stay inside the shrinking circle to avoid lava. F5 saves; F9 loads. Unfocused windows pause combat.", TEXT_SIZE, MUTED)
		case .Details, .Inspector:
			view := functions.overview(facts, data.ui)
			imui.paragraph(&frame.layout, app_font, "Battle details" if open_panel == .Details else "Development inspector", TEXT_SIZE, INK)
			imui.row(&frame.layout, {gap = GAP})
			for name, id in catalog.COMBATANT_NAMES {button(frame, name, {kind = .Select, combatant = i32(id)}, view.selected == i32(id))}
			imui.close(&frame.layout)
			for name, id in catalog.STAT_NAMES {
				if open_panel == .Inspector || id < 2 {metric(frame, name, fmt.tprintf("%.4g", view.stats[id]))}
			}
			metric(frame, "Critical chance", rate_label(view.critical_chance, view.critical_defined))
			metric(frame, "Dodge chance", rate_label(view.dodge_chance, view.dodge_defined))
			metric(frame, "Cooldown rate", rate_label(view.cooldown_rate, view.cooldown_defined))
			metric(frame, "Lava exposure", fmt.tprintf("%.1fs", f64(facts.bodies[view.selected].lava_ticks) * catalog.TICK_SECONDS))
			if open_panel == .Inspector {
				imui.paragraph(&frame.layout, app_font, "Power effects are pending. These activity counters are retained but not updated by practice combat.", TEXT_SIZE, MUTED)
				metric(frame, "Dodges", fmt.tprintf("%d", view.activity.dodges))
				metric(frame, "Misses", fmt.tprintf("%d", view.activity.misses))
				metric(frame, "Move progress", fmt.tprintf("%.4g", view.activity.move_progress))
				metric(frame, "Kills", fmt.tprintf("%d", view.kills))
				button(frame, fmt.tprintf("Simulation speed: %dx", view.simulation_speed), {kind = .Cycle_Speed})
			}
		}
		panel_button(frame, "Close", .None)
		imui.close(&frame.layout)
	}
	if picking {
		imui.paragraph(&frame.layout, app_font, "Choose your spells", TITLE_SIZE, INK)
		imui.paragraph(&frame.layout, app_font, "Pick any or all five spells. WASD moves / Mouse aims / Hold spell keys to cast.", TEXT_SIZE, MUTED)
		frame.picker = imui.column(&frame.layout, {width = imui.grow(), height = imui.grow(), gap = GAP,
			scroll = true, scroll_offset = data.ui.scroll, scroll_color = MUTED})
		columns := max(1, min(3, int((available + GAP) / (PICKER_CARD_WIDTH + GAP))))
		card_width := (available - f32(columns - 1) * GAP) / f32(columns)
		selected := 0
		for spell in catalog.Spell.Fireball..=catalog.Spell.Swap {
			index := int(spell) - int(catalog.Spell.Fireball)
			if index % columns == 0 {imui.row(&frame.layout, {width = imui.grow(), gap = GAP, alignment = {horizontal = .start, vertical = .stretch}})}
			definition := catalog.SPELLS[spell]
			owned := functions.item_slot(facts.items[0], spell) >= 0
			if owned {selected += 1}
			card := imui.column(&frame.layout, {width = imui.fixed(card_width), gap = GAP / 2,
				padding = {GAP, GAP, GAP, GAP}, background = ACCENT if owned else CONTROL, radius = CORNER_RADIUS,
				alignment = {horizontal = .stretch, vertical = .start}})
			imui.paragraph(&frame.layout, app_font, fmt.tprintf("[%s] %s", SPELL_BINDINGS[spell].label, definition.name), TEXT_SIZE, SPELL_COLORS[spell])
			imui.paragraph(&frame.layout, app_font, definition.description, TEXT_SIZE, INK)
			imui.paragraph(&frame.layout, app_font, definition.item, TEXT_SIZE, MUTED)
			if functions.item_slot(facts.items[1], spell) >= 0 {
				imui.paragraph(&frame.layout, app_font, "Unavailable: owned by opponent", TEXT_SIZE, MUTED)
			} else {
				imui.paragraph(&frame.layout, app_font, "Selected" if owned else "Choose spell", TEXT_SIZE, INK)
				append(&frame.buttons, Button{node = card, command = {kind = .Pick, spell = spell}, active = owned})
			}
			imui.close(&frame.layout)
			if index % columns == columns - 1 || spell == .Swap {imui.close(&frame.layout)}
		}
		imui.close(&frame.layout)
		imui.row(&frame.layout, {width = imui.grow(), gap = GAP})
		imui.paragraph(&frame.layout, app_font, fmt.tprintf("%d / 5 selected", selected), TEXT_SIZE, MUTED, width = nil)
		if selected > 0 {imui.space(&frame.layout); button(frame, "Enter arena", {kind = .Start_Battle}, true)}
		else {imui.paragraph(&frame.layout, app_font, "Choose at least one spell to enter.", TEXT_SIZE, INK)}
		imui.close(&frame.layout)
	} else {
		phase := "Practice vs dummy"
		switch facts.battle.phase {
		case .Picking, .Active:
		case .Player_Won: phase = "You win"
		case .Dummy_Won: phase = "Dummy wins"
		case .Draw: phase = "Draw"
		}
		if facts.battle.phase == .Active {
			imui.paragraph(&frame.layout, app_font, fmt.tprintf("%s / %.0fs remaining", phase,
				f64(catalog.BATTLE_TICKS - facts.battle.ticks) * catalog.TICK_SECONDS), TEXT_SIZE, INK)
		} else {imui.paragraph(&frame.layout, app_font, phase, TITLE_SIZE, INK)}
		imui.row(&frame.layout, {width = imui.grow(), gap = GAP})
		for name, id in catalog.COMBATANT_NAMES {
			imui.column(&frame.layout, {width = imui.grow(), gap = GAP / 2})
			imui.paragraph(&frame.layout, app_font, fmt.tprintf("%s  %.3g HP", name, facts.combatants[id].health), TEXT_SIZE, PLAYER_COLOR if id == 0 else DUMMY_COLOR)
			frame.health[id] = imui.column(&frame.layout, {width = imui.grow(), height = imui.fixed(5), background = CONTROL})
			imui.close(&frame.layout)
			imui.close(&frame.layout)
		}
		imui.close(&frame.layout)
		body := facts.bodies[0]
		radius := functions.arena_radius(facts.battle.ticks)
		if facts.battle.phase == .Active && body.x * body.x + body.y * body.y > radius * radius {
			imui.paragraph(&frame.layout, app_font, "LAVA: move inside the circle", TEXT_SIZE, LAVA_EDGE_COLOR)
		}
		frame.arena = imui.column(&frame.layout, {width = imui.grow(), height = imui.grow(), background = BACKGROUND})
		imui.close(&frame.layout)
		columns := 2 if width < 600 else 5
		index := 0
		for spell, slot in facts.items[0] {
			if spell == .None {continue}
			if index % columns == 0 {imui.row(&frame.layout, {width = imui.grow(), gap = GAP})}
			cooldown := facts.cooldowns[0][slot]
			label := fmt.tprintf("[%s] %s / %.1fs", SPELL_BINDINGS[spell].label, catalog.SPELLS[spell].name, cooldown) if cooldown > 0 else
				fmt.tprintf("[%s] %s / Ready", SPELL_BINDINGS[spell].label, catalog.SPELLS[spell].name)
			imui.paragraph(&frame.layout, app_font, label, TEXT_SIZE, MUTED if cooldown > 0 else SPELL_COLORS[spell])
			index += 1
			if index % columns == 0 {imui.close(&frame.layout)}
		}
		if index % columns != 0 {imui.close(&frame.layout)}
		if facts.battle.phase != .Active {
			imui.row(&frame.layout, {gap = GAP})
			button(frame, "Restart battle", {kind = .Restart_Battle}, true)
			button(frame, "Pick spells", {kind = .Pick_Items})
			imui.close(&frame.layout)
		}
	}
	if imui.finish(&frame.layout) != nil {panic("UI layout failed")}
}

// ---------------- File ----------------

metric :: proc(frame: ^Frame, name, value: string) {
	imui.row(&frame.layout, {width = imui.grow(), gap = GAP})
	imui.paragraph(&frame.layout, app_font, name, TEXT_SIZE, MUTED)
	imui.paragraph(&frame.layout, app_font, value, TEXT_SIZE, INK, width = nil)
	imui.close(&frame.layout)
}

rate_label :: proc(value: f64, defined: bool) -> string {
	return fmt.tprintf("%.1f%%", value * 100) if defined else "Rule pending"
}

arena_geometry :: proc(frame: ^Frame) -> (center: rl.Vector2, scale: f32) {
	rect := frame.layout.nodes[frame.arena].rect
	return {rect.x + rect.width / 2, rect.y + rect.height / 2}, min(rect.width, rect.height) / f32(catalog.VIEW_RADIUS * 2)
}

button :: proc(frame: ^Frame, label: string, command: state.Command, active: bool = false) {
	node := imui.column(&frame.layout, {
		padding = {PADDING, GAP, PADDING, GAP},
		background = ACCENT if active else CONTROL,
		radius = CORNER_RADIUS,
	})
	imui.paragraph(&frame.layout, app_font, label, TEXT_SIZE, INK, width = nil)
	imui.close(&frame.layout)
	append(&frame.buttons, Button{node = node, command = command, active = active})
}

panel_button :: proc(frame: ^Frame, label: string, panel: Panel) {
	node := imui.column(&frame.layout, {padding = {GAP, GAP, GAP, GAP}, background = ACCENT if open_panel == panel else CONTROL, radius = CORNER_RADIUS})
	imui.paragraph(&frame.layout, app_font, label, TEXT_SIZE, INK, width = nil)
	imui.close(&frame.layout)
	append(&frame.buttons, Button{node = node, panel = panel, toggle = true, active = open_panel == panel})
}

draw_damage_number :: proc(text: string, point: rl.Vector2, color: rl.Color) {
	text_size := TEXT_SIZE + 4
	size := imui.measure_text(app_font, text, text_size)
	position := point - rl.Vector2{size.x / 2, 0}
	value := strings.clone_to_cstring(text, context.temp_allocator)
	rl.DrawTextEx(app_font, value, position + {1, 1}, text_size, 0, {19, 16, 22, color.a})
	rl.DrawTextEx(app_font, value, position, text_size, 0, color)
}

// Subtract in world precision before drawing. Far-away objects are off-screen,
// not a movement constraint; bound only submitted graphics coordinates.
arena_point :: proc(x, y: f64, camera: state.Body, origin: rl.Vector2, scale: f32) -> rl.Vector2 {
	return origin + {f32(clamp((x - camera.x) * f64(scale), -1e6, 1e6)),
		f32(clamp((y - camera.y) * f64(scale), -1e6, 1e6))}
}
