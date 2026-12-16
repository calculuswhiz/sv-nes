package nes

/*
Fills the nametables, attributes, patterns and palette with random values,
sets a scroll, and compares what the PPU draws with what this file's own
renderer says it should, pixel by pixel.
*/

import "core:fmt"
import "core:math/rand"
import "core:testing"

// What a test puts in the PPU's memory, and how it scrolls
@(private = "file")
Scene :: struct {
	// The 2 nametables' pages as the PPU sees them: $2000 is page 0, and the
	// mirroring decides which page the others are
	pages:              [2][1024]u8,
	chr:                [CHR_SIZE]u8,
	// Background palettes, $3F00-$3F0F
	palette:            [16]u8,
	vertical_mirroring: bool,
	// $2000's nametable bits, then $2005's two writes
	nametable:          u8,
	scroll_x, scroll_y: u8,
	// Bit 4 of $2000
	bg_table:           bool,
	// $2001
	mask:               u8,
}

@(private = "file")
random_scene :: proc(seed: u64) -> (scene: Scene) {
	state := rand.create(seed)
	gen := rand.default_random_generator(&state)
	for &page in scene.pages do for &b in page do b = u8(rand.uint32(gen))
	for &b in scene.chr do b = u8(rand.uint32(gen))
	// All different, so that a wrong palette entry shows
	colors := rand.perm(64, allocator = context.temp_allocator, gen = gen)
	for &c, i in scene.palette do c = u8(colors[i])
	scene.mask = 0x0a
	return
}

// What the PPU should draw at x, y
@(private = "file")
expected_pixel :: proc(scene: ^Scene, x, y: int) -> u8 {
	color := expected_color(scene, x, y)
	// Bit 0 of $2001 makes it grey
	return color & 0x30 if scene.mask & 0x01 != 0 else color
}

@(private = "file")
expected_color :: proc(scene: ^Scene, x, y: int) -> u8 {
	if scene.mask & 0x08 == 0 || (x < 8 && scene.mask & 0x02 == 0) do return scene.palette[0]

	// Across 2x2 nametables, 512 by 480 pixels
	px := (int(scene.nametable & 1) * 256 + int(scene.scroll_x) + x) % 512
	py := (int(scene.nametable >> 1) * 240 + int(scene.scroll_y) + y) % 480
	nametable_x, nametable_y := px / 256, py / 240
	page := nametable_x if scene.vertical_mirroring else nametable_y
	column, row := (px % 256) / 8, (py % 240) / 8

	tile := int(scene.pages[page][row * 32 + column])
	attribute := scene.pages[page][960 + (row / 4) * 8 + column / 4]
	palette := (attribute >> u8(((row % 4) / 2) * 4 + ((column % 4) / 2) * 2)) & 3

	base := (0x1000 if scene.bg_table else 0) + tile * 16 + py % 8
	bit := u8(7 - px % 8)
	color := (scene.chr[base] >> bit) & 1 | ((scene.chr[base + 8] >> bit) & 1) << 1
	return scene.palette[0] if color == 0 else scene.palette[palette * 4 + color]
}

// Draws the scene on the NES and compares a whole frame. Returns whether it
// matched.
@(private = "file")
check_scene :: proc(t: ^testing.T, scene: ^Scene, name: string) -> bool {
	p: Program
	defer program_free(&p)

	// The second page is at $2400 or $2800
	set_vram_address(&p, 0x2000)
	for b in scene.pages[0] do poke(&p, 0x2007, b)
	set_vram_address(&p, 0x2400 if scene.vertical_mirroring else 0x2800)
	for b in scene.pages[1] do poke(&p, 0x2007, b)
	set_vram_address(&p, 0x3f00)
	for c in scene.palette do poke(&p, 0x2007, c)

	poke(&p, 0x2000, scene.nametable | (0x10 if scene.bg_table else 0))
	lda_any(&p, 0x2002)
	poke(&p, 0x2005, scene.scroll_x)
	poke(&p, 0x2005, scene.scroll_y)
	poke(&p, 0x2001, scene.mask)
	jmp(&p, here(&p))

	prg := make([]u8, 2 * PRG_BANK_SIZE)
	defer delete(prg)
	copy(prg, p.code[:])
	set_reset_vector(prg, PROGRAM_START)

	nes := power_on({prg = prg, chr = scene.chr[:], vertical_mirroring = scene.vertical_mirroring})
	defer power_off(&nes)
	// Setting up takes less than a frame. The next whole one is drawn with
	// it all in place.
	run_frame(&nes)
	run_frame(&nes)
	run_frame(&nes)
	write_png(fmt.tprintf("./png_out/%s.png", name), &nes.frame)

	wrong := 0
	for y in 0 ..< SCREEN_HEIGHT {
		for x in 0 ..< SCREEN_WIDTH {
			expected := expected_pixel(scene, x, y)
			got := nes.frame[y][x]
			if got == expected do continue
			if wrong < 5 {
				testing.expectf(t, false, "%s: pixel (%d, %d) is $%02x, expected $%02x", name, x, y, got, expected)
			}
			wrong += 1
		}
	}
	testing.expectf(t, wrong == 0, "%s: %d pixels wrong. png_out/%s.png shows what it drew", name, wrong, name)
	return wrong == 0
}

@(test)
background_unscrolled :: proc(t: ^testing.T) {
	scene := random_scene(1)
	scene.vertical_mirroring = true
	check_scene(t, &scene, "background_unscrolled")
}

// Fine and coarse scroll in both directions, starting in the second nametable
// and wrapping back to the first
@(test)
background_scrolled_vertical_mirroring :: proc(t: ^testing.T) {
	scene := random_scene(2)
	scene.vertical_mirroring = true
	scene.nametable = 1
	scene.scroll_x = 141
	scene.scroll_y = 91
	scene.bg_table = true
	check_scene(t, &scene, "background_scrolled_vertical_mirroring")
}

@(test)
background_scrolled_horizontal_mirroring :: proc(t: ^testing.T) {
	scene := random_scene(3)
	scene.nametable = 2
	scene.scroll_x = 7
	scene.scroll_y = 200
	check_scene(t, &scene, "background_scrolled_horizontal_mirroring")
}

@(test)
background_left_column_hidden :: proc(t: ^testing.T) {
	scene := random_scene(4)
	scene.vertical_mirroring = true
	scene.scroll_x = 3
	scene.mask = 0x08
	check_scene(t, &scene, "background_left_column_hidden")
}

@(test)
background_off :: proc(t: ^testing.T) {
	scene := random_scene(5)
	scene.mask = 0x00
	check_scene(t, &scene, "background_off")
}

@(test)
background_grey :: proc(t: ^testing.T) {
	scene := random_scene(6)
	scene.vertical_mirroring = true
	scene.mask = 0x0b
	check_scene(t, &scene, "background_grey")
}
