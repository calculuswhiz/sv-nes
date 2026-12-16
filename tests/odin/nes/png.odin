package nes

// Writes frames as PNG files, uncompressed, which needs no library

import "core:bytes"
import "core:fmt"
import "core:hash"
import "core:math"
import "core:os"
import "core:testing"

// The 64 colours, as red, green and blue
Palette :: [64][3]u8

// An approximation of the NES's colours, from its video signal
// (https://www.nesdev.org/wiki/NTSC_video). Each colour is a square wave
// between two voltages, and its phase is the hue.
nes_palette :: proc() -> (palette: Palette) {
	// Low and high voltage of each brightness, and black and white
	LOW := [4]f64{0.350, 0.518, 0.962, 1.550}
	HIGH := [4]f64{1.094, 1.506, 1.962, 1.962}
	BLACK :: 0.518
	WHITE :: 1.962
	// Turns the wave's phase into hue: makes $x6 red and $xA green
	HUE_OFFSET :: 124.0
	// How strong the colour is, by eye
	SATURATION :: 1.0

	for &rgb, color in palette {
		hue := color & 0x0f
		level := (color >> 4) & 3
		y, i, q: f64
		for phase in 0 ..< 12 {
			voltage: f64
			switch {
			case hue == 0:
				voltage = HIGH[level]
			case hue <= 12:
				voltage = HIGH[level] if (hue + phase) % 12 < 6 else LOW[level]
			case hue == 13:
				voltage = LOW[level]
			case:
				voltage = BLACK
			}
			value := (voltage - BLACK) / (WHITE - BLACK) / 12
			angle := math.to_radians(f64(phase) * 30 + HUE_OFFSET)
			y += value
			i += value * math.cos(angle) * SATURATION
			q += value * math.sin(angle) * SATURATION
		}
		to_byte :: proc(v: f64) -> u8 {
			return u8(math.round(clamp(v, 0, 1) * 255))
		}
		rgb = {
			to_byte(y + 0.956 * i + 0.621 * q),
			to_byte(y - 0.272 * i - 0.647 * q),
			to_byte(y - 1.106 * i + 1.703 * q),
		}
	}
	return
}

// Writes an image of any size from rows of colours (0-63). Returns whether it
// could.
write_png_pixels :: proc(path: string, pixels: []u8, width, height: int) -> bool {
	palette := nes_palette()

	// Each row starts with a filter byte, 0 for none
	raw := make([]u8, height * (1 + 3 * width))
	defer delete(raw)
	for row in 0 ..< height {
		line := raw[row * (1 + 3 * width):]
		for x in 0 ..< width {
			rgb := palette[pixels[row * width + x] & 0x3f]
			copy(line[1 + 3 * x:], rgb[:])
		}
	}

	out: bytes.Buffer
	defer bytes.buffer_destroy(&out)
	signature := [8]u8{0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'}
	bytes.buffer_write(&out, signature[:])

	chunk :: proc(out: ^bytes.Buffer, type: string, data: []u8) {
		be32 :: proc(out: ^bytes.Buffer, v: u32) {
			b := [4]u8{u8(v >> 24), u8(v >> 16), u8(v >> 8), u8(v)}
			bytes.buffer_write(out, b[:])
		}
		be32(out, u32(len(data)))
		start := bytes.buffer_length(out)
		bytes.buffer_write_string(out, type)
		bytes.buffer_write(out, data)
		be32(out, hash.crc32(bytes.buffer_to_bytes(out)[start:]))
	}

	// 8 bits per channel, RGB
	header := [13]u8{
		u8(width >> 24), u8(width >> 16), u8(width >> 8), u8(width),
		u8(height >> 24), u8(height >> 16), u8(height >> 8), u8(height),
		8, 2, 0, 0, 0,
	}
	chunk(&out, "IHDR", header[:])

	// zlib, with the data in deflate's uncompressed blocks
	z: bytes.Buffer
	defer bytes.buffer_destroy(&z)
	zlib_header := [2]u8{0x78, 0x01}
	bytes.buffer_write(&z, zlib_header[:])
	BLOCK :: 0xffff
	for start := 0; start < len(raw); start += BLOCK {
		n := min(BLOCK, len(raw) - start)
		last: u8 = 1 if start + n == len(raw) else 0
		block_header := [5]u8{last, u8(n), u8(n >> 8), u8(~u16(n)), u8(~u16(n) >> 8)}
		bytes.buffer_write(&z, block_header[:])
		bytes.buffer_write(&z, raw[start:][:n])
	}
	adler := hash.adler32(raw)
	adler_bytes := [4]u8{u8(adler >> 24), u8(adler >> 16), u8(adler >> 8), u8(adler)}
	bytes.buffer_write(&z, adler_bytes[:])
	chunk(&out, "IDAT", bytes.buffer_to_bytes(&z))
	chunk(&out, "IEND", nil)

	if err := os.write_entire_file(path, bytes.buffer_to_bytes(&out)); err != nil {
		fmt.eprintfln("can't write %s: %v", path, err)
		return false
	}
	return true
}

write_png :: proc(path: string, frame: ^Frame) -> bool {
	return write_png_pixels(path, (cast([^]u8)frame)[:SCREEN_WIDTH * SCREEN_HEIGHT], SCREEN_WIDTH, SCREEN_HEIGHT)
}

// The 64 colours as a 16 by 4 chart, each 16 pixels square, to check the palette
@(test)
palette_chart :: proc(_: ^testing.T) {
	SIZE :: 16
	pixels: [4 * SIZE][16 * SIZE]u8
	for row in 0 ..< 4 * SIZE {
		for x in 0 ..< 16 * SIZE {
			pixels[row][x] = u8((row / SIZE) * 16 + x / SIZE)
		}
	}
	write_png_pixels("./png_out/palette.png", (cast([^]u8)&pixels)[:len(pixels) * len(pixels[0])], 16 * SIZE, 4 * SIZE)
}
