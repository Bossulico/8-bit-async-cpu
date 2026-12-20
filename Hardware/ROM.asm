; ---------------------------
	mov	r7, 33	; Set stack to 32
	mov	r3, 15	; ====== INIT ======
	Init1:
	mov	{r3}, 1	; *====== PRINT_KB ====== Clear video
	xor	r0, r0	; Clear mem addr
	Init2:
	mov	r5, 2	; *Clear video addr 
	hlt		; Halt until press
	mov	{r3}, 1	; Clear video
	mov	r1, {1}	; Get key
	add	r0, 1	; Inc mem addr
	cmp	r1, 0	;;; Check if in == '0'
	jnz	Skip1:
	mov	r1, 11	;;;
	Skip1:
	cmp	r1, 10	;;; *Check if in == '.'
	jnz	Skip2:
	mov	r4, r0	;;; Get floating point addr
	Skip2:
	cmp	r0, 9	; *Check mem addr
	jz	Init1:	; RETURN
	mov	[r0], r1; Write to mem
	mov	r6, r0	; Copy mem addr
	Video1:
	mov	r1, [r6]; *Get key from mem
	mov	{r5}, r1; Write to video
	cmp	r6, 1	; Check mem addr
	jz	Init2:	; Loop to input
	sub	r6, 1	; Dec mem addr
	add	r5, 1	; Inc video addr
	jmp	Video1:	; ====== PRINT_KB ====== Loop to video