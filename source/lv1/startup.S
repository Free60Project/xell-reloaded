#include "xenonsprs.h"
#define GCC_VERSION (__GNUC__ * 10000 \
                     + __GNUC_MINOR__ * 100 \
                     + __GNUC_PATCHLEVEL__)

.globl _start
_start:

b	start_from_rom
b	start_from_libxenon
b	.	// for future use
b	.
b	.
b	.
b	.
b	.

.globl start_from_rom
start_from_rom:
	bl	relocate_if_necessary

	bl	init_regs

		// disable interrupts (but enable vector available, gcc likes to use VMX
		// for memset)
	lis	%r13, 0x200
	mtmsrd	%r13, 1

	li	%r3, 2
	isync
	mtspr	lpcr, %r3
	isync
	li      %r3, 0x3FF
	rldicr  %r3, %r3, 32,31
	tlbiel	%r3,1
	sync
	isync

	mfspr	%r10, hid1
	li	%r11, 3
	rldimi	%r10, %r11, 58,4     // enable icache
	rldimi	%r10, %r11, 38,25    // instr. prefetch
	sync
	mtspr	hid1, %r10
	sync
	isync

	mfspr	%r10, lpcr
	li	%r11, 1
	rldimi	%r10, %r11, 1,62
	isync
	mtspr	lpcr, %r10
	isync

		// set stack
	li	%sp, 0
	oris	%sp, %sp, 0x8000
	rldicr	%sp, %sp, 32,31
	oris	%sp, %sp, 0x1e00

	mfspr	%r3, pir
	slwi	%r4, %r3, 16  // 64k stack
	sub	%sp, %sp, %r4
	subi	%sp, %sp, 0x80

	cmpwi	%r3, 0
	bne	other_threads_waiter

	lis	%r3, 0x8000
	rldicr  %r3, %r3, 32,31
	#if GCC_VERSION >= 40900
		oris	%r3, %r3, start@high
	#else
		oris	%r3, %r3, start@h
	#endif
	ori	%r3, %r3, start@l
	ld	%r2, 8(%r3)

	lis	%r3, 0x8000
	sldi	%r3, %r3, 32
	#if GCC_VERSION >= 40900
		oris	%r3, %r3, 1f@high
	#else
		oris	%r3, %r3, 1f@h
	#endif
	ori	%r3, %r3, 1f@l
	mtctr	%r3
	bctr
1:


	mfspr	%r3, pir
	mfspr	%r4, hrmor
	mfpvr	%r5
	bl	start

1:
	b	1b

start_from_libxenon:
	// This used to tell the code to catch threads rather than wakeup
	// But stage1 will now check if threads are started/running and wakeup that way
	b	start_from_rom


other_threads_waiter:
	lis	%r4, 0x8000
	rldicr	%r4, %r4, 32,31
	#if GCC_VERSION >= 40900
		oris	%r4, %r4, processors_online@high
	#else
		oris	%r4, %r4, processors_online@h
	#endif
	ori	%r4, %r4, processors_online@l
	slwi	%r3, %r3, 2
	add	%r4, %r4, %r3
	li	%r5, 1
	stw	%r5, 0(%r4)

	lis	%r3, 0x8000
	rldicr	%r3, %r3, 32,31
	#if GCC_VERSION >= 40900
		oris	%r3, %r3, secondary_hold_addr@high
	#else
		oris	%r3, %r3, secondary_hold_addr@h
	#endif
	ori	%r3, %r3, secondary_hold_addr@l

1:
	or	%r1, %r1, %r1	// low priority
	ld	%r4, 0(%r3)
	cmpwi	%r4, 0
	beq	1b

	li	%r3, 0
	mtspr	hrmor, %r3
	mtspr	rmor, %r3

	mtctr	%r4

	mfspr	%r3, pir

	bctr

.globl other_threads_startup
other_threads_startup:
	mfspr	%r3, pir
	andi.   %r3,%r3,1
	cmplwi  %r3,1
	beq	1f

	// DD1 (PVR 0x710100) hangs if HID1 bits 10 (en_if_cach)
	// and 11 (sel_cach_rule) are written while running from SRAM.
	// HID1 on the other cores is set properly later on by start_from_rom,
	// which calls init_regs when the cores are running code from RAM
	mfpvr	%r3
	srwi	%r3, %r3, 8
	cmplwi	%r3, 0x7101
	beq	skip_init_dd1

	bl	init_regs
	
skip_init_dd1:	
	li	%r3,0
	mtspr	hrmor,%r3
	sync
	isync

	lis	%r3,0xC0
	mtspr	ctrlwr,%r3
	sync
	isync

1:
	li	%r4,0x30 // Clear IR/DR
	mfmsr	%r3
	andc	%r3,%r3,%r4
	mtsrr1	%r3
	#if GCC_VERSION >= 40900
		lis	%r3, start_from_rom@high
	#else
		lis	%r3, start_from_rom@h
	#endif
	ori	%r3, %r3, start_from_rom@l

	mtsrr0	%r3
	rfid

init_regs:
	or	%r2, %r2, %r2 // normal priority

	li	%r3, 0
	mtspr	hid0, %r3
	sync
	isync

	li	%r3, 0x3f00
	rldicr	%r3, %r3, 32,31
	mtspr	hid4, %r3
	sync
	isync

	lis	%r3, 0x9c30
	ori	%r3,%r3, 0x1040
	rldicr	%r3, %r3, 32,31
	mtspr   hid1, %r3
	sync
	isync

	lis	%r3, 1
	ori	%r3,%r3, 0x8038
	rldicr	%r3, %r3, 32,31
	mtspr	hid6, %r3
	sync
	isync

	lis	%r3, 0x1d
	mtspr	tscr, %r3
	sync
	isync

	li	%r3, 0x1000
	mtspr	ttr, %r3
	sync
	isync

	blr

.globl other_threads_startup_end
other_threads_startup_end:


.globl fix_hrmor
fix_hrmor:
	li %r3, 0
	mtspr hrmor, %r3
	blr

	// r6 = addr, r7 = hrmor
.globl jump
jump:
	mtspr rmor, %r7
	mtspr hrmor, %r7
	isync
	sync
	mtsrr0 %r6

		/* switch into real mode (clear IR/DR) */
	mfmsr %r6
	li %r7, 0x30
	andc %r6, %r6, %r7
	mtsrr1 %r6
	rfid

relocate_if_necessary:
	// Detect if we're running from our correct base address and relocate if not
	// (Only works if we're loaded at a 64KB page boundary)
	mflr	%r3				// The LR will be in stage1 here
	clrldi	%r3, %r3, 32	// Clear the upper 32-bits just in case
	srwi	%r3, %r3, 16
	#if GCC_VERSION >= 40900
		cmplwi	%r3, _start@high
	#else
		cmplwi	%r3, _start@h
	#endif
	beqlr					// We're fine, no need to relocate

	// 0x8000_0000_0000_0000 = ignore HRMOR
	li		%r6, -1
	// Relocation loop
	// r3 = source, r4 = target, r5 = size >> 3
	slwi	%r3, %r3, 16
	rldimi	%r3, %r6, 63, 0
	subi	%r3, %r3, 0x8
	#if GCC_VERSION >= 40900
		lis		%r4, _start@high
	#else
		lis		%r4, _start@h
	#endif
	rldimi	%r4, %r6, 63, 0
	subi	%r4, %r4, 0x8
	li		%r5, 0
	ori		%r5, %r5, 0x8000	// 0x40000 / 256KB
	mtctr	%r5
copy_loop:
	ldu		%r5, 0x8(%r3)
	stdu	%r5, 0x8(%r4)
	bdnz	copy_loop

	// Restart into our newly relocated code
	#if GCC_VERSION >= 40900
		lis 	%r3, _start@high
	#else
		lis 	%r3, _start@h
	#endif
	rldimi	%r3, %r6, 63, 0
	mtlr %r3
	blr
