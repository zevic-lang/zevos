# Zevos: a small operating system with a shell, written in Zevic

A kernel for an x86_64 PC, written in Zevic (`--freestanding`, no runtime, no heap). Limine starts it by BIOS or UEFI. It has

- a **text console** on the framebuffer (8x8 font, doubled; scrolling) that is copied to the serial port,
- **interrupts**: an IDT, the two 8259 PICs, the PIT as a 100 Hz clock, and the PS/2 keyboard (Shift, Caps Lock, Ctrl-C, Ctrl-L),
- exception handlers that print the fault (a page fault shows the address),
- a **shell** with a history (Up and Down), `peek`, `poke`, `dump`, `fill`, `in`, `out`, `mem`, `regs`, `cpuid`, `pci`, `date` (the clock of the PC), `calc` (64-bit integers with a check), `beep`, `poweroff` and more,
- a **persistent disk**: an ATA (IDE) PIO driver and a tiny file system (`ls`, `cat`, `write`, `append`, `cp`, `mv`, `rm`, `df`, `wc`, `grep`, `hexdump`). Rewriting a file puts the new data in a free run and changes one sector of the directory last, so a power cut leaves either the old file or the new one.

Each release has the image (`zevos-X.Y.Z.iso`, BIOS and UEFI) to try in QEMU or to write to a USB stick. To build it you need [Zevic](https://github.com/zevic-lang/zevic) (`zevic`, `zevpm` and `zevimg`), `xorriso` and, to run it, QEMU.

```
zevimg build
zevimg run --disk disk.img            # a window; the serial port is the terminal too
zevimg run --headless --disk disk.img # only the terminal: type there, the shell reads the serial port as well
```

On a real PC: `zevimg write /dev/sdX` (or any tool that writes an ISO to a disk) puts the image on a USB stick (BIOS and UEFI; turn Secure Boot off). A real machine has no `disk.img`; the kernel uses the first IDE disk it finds, and says `disk: none` otherwise.

## The shell

```
zevic> peek 0xffffffff80000000 q        read 8 bytes (b, w, d or q: 1, 2, 4 or 8 bytes)
zevic> poke 0xb8000 0x741 w             write memory
zevic> dump 0xffffffff80000000 64       hex dump
zevic> peekp 0xb8000 w                  the same by physical address (through the loader's direct map)
zevic> fill 0xffffffff90000000 16 0     set memory (a fault comes back to the prompt)
zevic> in 0x64                          read an I/O port;  out 0x64 0xfe  resets the PC
zevic> calc (1 << 40) | 0xff            1099511628031  0x100000000ff
zevic> pci                              the devices on the PCI buses (vendor:device, class)
zevic> regs                             cr0, cr3, cr4, rflags, rsp
zevic> date                             the clock of the PC (usually UTC)
zevic> poweroff                         QEMU and VirtualBox only (no ACPI parser)
zevic> mem                              the memory map that the loader gave
zevic> peek 0 b                         a fault: it is printed, and you are back at the prompt
zevic> format                           make the file system (it asks for `yes`)
zevic> write notes.txt remember the milk
zevic> cat notes.txt                    ...and after a reboot, it is still there
zevic> vars                             where the screen and the color variables are (poke them to change colors)
zevic> samples                          writes hello.bas, fizz.bas, primes.bas, guess.bas, plot.bas
zevic> run hello.bas                    compiles the BASIC program to machine code and runs it (Ctrl-C stops it)
zevic> compile hello.bas h.com          saves the machine code as a COM file;  run h.com  runs it
zevic> edit game.bas                    type numbered lines; a line with only a . saves the file
```

## Programs: BASIC, compiled, and the COM format

`run FILE.bas` does not interpret: `src/Basic.zev` compiles the text to x86-64 machine code in an executable segment of the kernel (`.jit`, 256 KiB, linked RWX), and the shell calls it. `compile` saves that code as a **COM file**: a flat binary (at most 32 KiB), position independent, whose entry is its first byte. It is called with the address of the table of services in `rdi` and returns in `rax`; the table (in `native/boot.S`, implemented in `src/Api.zev`) has putc, printnum, printstr, input, inkey, sleep, peek, poke, rnd, sys, cls, color, pset, rect, beep, alloc, fail and poll. Any program that follows this can be a COM file, not only BASIC output; `run X.com` copies it to the executable segment and calls it.

The language: numbered lines (they must go up, 1 to 9999); the statements `REM LET PRINT INPUT IF..THEN..ELSE GOTO GOSUB RETURN FOR..TO..STEP NEXT END STOP DIM CLS COLOR SLEEP POKE PSET RECT BEEP`, several on a line with `:`. Numbers have 64 bits (`0x` or `&H` for hex); the variables are `A` to `Z`, and `DIM A(n)` makes an array of 0 to n. Expressions: `+ - * / MOD`, `= <> < > <= >=` (true is -1), `AND OR NOT`, and `ABS RND PEEK SYS INKEY TICKS`. A FOR loop runs its body at least once. A runtime error (division by zero, an index out of range, RETURN without GOSUB) or Ctrl-C returns to the prompt.

## How it is made

| file | what |
| --- | --- |
| `native/boot.S` | the entry, the stubs of the 48 interrupt vectors, the table of services, the Limine requests, the memory the kernel owns |
| `src/Hw.zev` | memory, ports and the processor (`in`, `out`, `cli`, `hlt`, `cr0`–`cr4`, `lidt`, `cpuid`) — the instructions are written in Zevic with `Unsafe.Asm` (Zevic 0.8.0), not in an assembly file |
| `src/Hw.zev` | ports, memory by address, and the variables of the kernel (a block of memory, since there is no heap) |
| `src/Console.zev` | the serial port, the framebuffer, the font, numbers |
| `src/Cpu.zev` | the IDT, the PICs, the PIT, the handler `zv_isr` |
| `src/Keys.zev` | scancodes to characters, the queue |
| `src/Disk.zev` | ATA PIO: identify, read a sector, write a sector |
| `src/Store.zev` | the file system (the layout is at the top of the file) |
| `src/Basic.zev` | the BASIC compiler (writes machine code) |
| `src/Api.zev` | the services that a compiled program calls |
| `src/Calc.zev` | the calculator (recursive descent over the text of the line) |
| `src/Shell.zev` | the command line, the history and the commands |

A freestanding Zevic program cannot use `String` values that are built, `Array`, classes or closures. So the kernel keeps its state in numbered slots of one block of memory, the words of a line as (start, length) pairs, and reads and writes memory by address. A string literal can still be read (`s.Len()`, `s.ByteAt(i)`): the font and the keyboard tables are string literals.

When the shell touches an address that the user typed, a flag is set; if the CPU faults, the handler prints the fault and returns to `recover` in `boot.S`, which restarts the shell on a clean stack. Without the flag, a fault stops the kernel.

## The file system

Sector 0 is the superblock (`ZEVFS001`), sectors 1 and 2 are the directory (32 entries: a 19-character name, the first sector, the size), and the data comes after. A file is one run of sectors, at most 32 KiB; the first free run that is big enough is used. It has no directories and no times. A rewrite writes the new data first and then one sector of the directory, so a power cut leaves the old file or the new one (only when the disk is so full that the new data has no room next to the old file is the old space reused, and then the file can be lost). There is no journal for the rest.

## Not done

Paging of its own (it uses the tables of the loader), a memory allocator, USB, SATA/AHCI and NVMe disks (it needs a disk in IDE mode: QEMU's `if=ide`, or "Legacy/IDE" in the firmware of a real PC), multiple CPUs. Programs are single-tasking and run in the kernel's address space with full privileges (no user mode).

## Development

`./run.sh` builds the image, boots it in QEMU with a new disk and checks a session of the shell, then boots again to check that a file is still on the disk. CI does the same on every push, and publishes the image:

- a push to `main` updates the pre-release `nightly`,
- a tag `vX.Y.Z` (the same as `version` in `zevic.toml`) makes a release with `zevos-X.Y.Z.iso`, the kernel `zevos-X.Y.Z.elf` and `SHA256SUMS.txt`,
- or run the workflow by hand with `release` checked: it makes the release `vX.Y.Z` (and its tag) from the latest commit of `main`.

This repository was `examples/os-shell-x64` of zevic-lang/zevic; its history is kept.

## License

Apache-2.0, like Zevic.
