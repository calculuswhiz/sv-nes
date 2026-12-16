package main

/*
Plays an NROM cartridge in a window, on the simulated NES:

	make play ROM=path/to/game.nes

Controller 1 is the keyboard: the arrow keys, X for A, Z for B, Enter for Start
and right Shift for Select. F12 saves a picture of the screen in png_out. Esc
quits.

The simulation runs a little slower than a real NES, so it doesn't keep up with
60 frames a second yet. The window's title shows how fast it's going.

Options, mostly for checking it without anyone at the keyboard:

	--frames N       quit after N frames
	--save PATH      when quitting, save what the window shows as a PNG
*/

import nes "../tests/odin/nes"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"

SCALE :: 3

KEYS := [nes.Button]rl.KeyboardKey {
	.A      = .X,
	.B      = .Z,
	.Select = .RIGHT_SHIFT,
	.Start  = .ENTER,
	.Up     = .UP,
	.Down   = .DOWN,
	.Left   = .LEFT,
	.Right  = .RIGHT,
}

main :: proc() {
	rom_path, save_path: string
	quit_after := -1
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--frames":
			i += 1
			n, ok := strconv.parse_int(os.args[i] if i < len(os.args) else "")
			if !ok do usage()
			quit_after = n
		case "--save":
			i += 1
			if i >= len(os.args) do usage()
			save_path = os.args[i]
		case:
			if rom_path != "" do usage()
			rom_path = os.args[i]
		}
	}
	if rom_path == "" do usage()

	file, err := os.read_entire_file(rom_path, context.allocator)
	if err != nil {
		fmt.eprintfln("can't read %s: %v", rom_path, err)
		os.exit(1)
	}
	cart, ok := nes.ines_cartridge(file)
	if !ok {
		fmt.eprintfln("%s isn't an NROM cartridge, which is all this NES plays so far", rom_path)
		os.exit(1)
	}
	name := filepath.stem(rom_path)

	rl.SetTraceLogLevel(.WARNING)
	rl.InitWindow(nes.SCREEN_WIDTH * SCALE, nes.SCREEN_HEIGHT * SCALE, strings.clone_to_cstring(name))
	defer rl.CloseWindow()
	// Never faster than a NES
	rl.SetTargetFPS(60)
	// Esc quits, but F12 doesn't
	rl.SetExitKey(.ESCAPE)

	blank := rl.GenImageColor(nes.SCREEN_WIDTH, nes.SCREEN_HEIGHT, rl.BLACK)
	texture := rl.LoadTextureFromImage(blank)
	rl.UnloadImage(blank)
	defer rl.UnloadTexture(texture)

	palette := nes.nes_palette()
	pixels: [nes.SCREEN_HEIGHT][nes.SCREEN_WIDTH]rl.Color

	console := nes.power_on(cart)
	defer nes.power_off(&console)

	for frame := 0; !rl.WindowShouldClose(); frame += 1 {
		held: nes.Buttons
		for key, button in KEYS {
			if rl.IsKeyDown(key) do held += {button}
		}
		nes.press(&console, 1, held)
		nes.run_frame(&console)

		for row, y in console.frame {
			for color, x in row {
				rgb := palette[color & 0x3f]
				pixels[y][x] = {rgb[0], rgb[1], rgb[2], 255}
			}
		}
		rl.UpdateTexture(texture, &pixels)

		rl.BeginDrawing()
		rl.DrawTextureEx(texture, {0, 0}, 0, SCALE, rl.WHITE)
		quitting := frame + 1 == quit_after
		if quitting && save_path != "" do save_window(save_path)
		rl.EndDrawing()

		if rl.IsKeyPressed(.F12) {
			path := fmt.tprintf("./png_out/%s_%d.png", name, frame)
			if nes.write_png(path, &console.frame) do fmt.printfln("saved %s", path)
		}
		if frame % 60 == 0 {
			rl.SetWindowTitle(fmt.ctprintf("%s: %d frames a second", name, rl.GetFPS()))
		}
		if quitting do break
	}
}

// What the window shows, as a PNG
save_window :: proc(path: string) {
	image := rl.LoadImageFromScreen()
	defer rl.UnloadImage(image)
	if !rl.ExportImage(image, strings.clone_to_cstring(path, context.temp_allocator)) {
		fmt.eprintfln("can't save %s", path)
	}
}

usage :: proc() -> ! {
	fmt.eprintln("usage: play <game.nes> [--frames N] [--save picture.png]")
	os.exit(2)
}
