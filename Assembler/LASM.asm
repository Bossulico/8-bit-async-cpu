; ABI:	Clobbered registers: rsi, rdi, rbp, xmm4, xmm5, xmm6, xmm7
format PE64 console at 0x10000
heap 0, 0
stack 0, 0

section '.text' code readable executable
; ################################### M A I N ###################################
; =========================================================
; Prints program version number
	mov	rax, [gs:0x60]
	mov	[PEB], rax 
	mov	rax, [rax + 0x20]
	mov	r12, [rax + 0x28]	
	mov	[HandleStdOut], r12

	mov	rax, [HandleStdOut]
	mov	rbx, MsgVersion
	mov	rcx, ValMsgVersionSize
	call	NtWriteFile
; =========================================================
	mov	eax, 0x21
	movd	xmm14, eax
	vpbroadcastb ymm14, xmm14	; Ascii whitespace range
	
	call	ParseArguments	
; =========================================================
; Maps input file to memory
	mov	rsi, RelativePath
	mov	rdi, InputFileName
	call	AppendStringToPath

	mov	rax, FileHandle
	mov	rbx, FILE_OPEN
	call	NtCreateFile
	test	rax, rax
	jz	SkipInError
	mov	rax, [HandleStdOut]
	mov	rbx, MsgErrInFile
	mov	rcx, ValMsgErrInFileSize
	call	NtWriteFile
	jmp	ExitProcess
	SkipInError:
	
	mov	rax, BaseAddr
	mov	rbx, BaseAddrSize
	call	NtAllocateVirtualMemory
	
	mov	rax, [FileHandle]
	mov	rbx, ValReadAddr
	mov	rcx, ValReadAddrSize
	call	NtReadFile
; =========================================================
	call	InitRegsAVX2
; _________________Parser_________________
	NextInputLine:
	xor	rax, rax
	xor	rbx, rbx
	xor	rcx, rcx
	xor	rdx, rdx
	; Skip whitespace before any parsing on line	
	call	SkipLineWhitespace
	; Parse first parameter
	call	CheckArgumentForInitLabel
	mov	eax, [r8] 
	call	Parser
	; Parse second parameter
	mov	rdx, 1
	call	CheckArgumentForLabel
	movq	xmm0, rdx
	mov	ebx, [r8] 
	call	Parser
	; Parse third Parameter
	mov	rdx, 2
	call	CheckArgumentForLabel
	movq	xmm1, rdx
	mov	ecx, [r8]  
	call	Parser	
; _________________Process_________________ 
	ProcessLine:
	; Process first parameter
	mov	edx, eax
	call	ProcessArgument
	and	eax, r15d
	; Process second parameter
	movq	rsi, xmm0
	cmp	rsi, 1
	cmovz	ebx, r11d
	mov	edx, ebx
	call	ProcessArgument
	and	ebx, r15d
	movq	xmm2, rsi	; First number
	; Process third parameter
	movq	rsi, xmm1
	cmp	rsi, 2
	cmovz	ecx, r11d
	mov	edx, ecx
	call	ProcessArgument
	and	ecx, r15d
	movq	xmm3, rsi	; Second number
	
	ProcessInstruction:
	call	MakeMask
	call	CheckValidInstruction
	movq	rdi, xmm2
	movq	rbp, xmm3
	call	MakeInstruction
	call	WriteInstruction
	jmp	NextInputLine
; _________________Write File_________________
WriteFile:
	mov	rsi, RelativePath
	mov	rdi, OutputFileName
	movzx	rbp, word [UNICODE_STRING.Length]
	call	AppendStringToPath

	mov	rax, FileHandle
	mov	rbx, FILE_OVERWRITE_IF
	call	NtCreateFile
	test	rax, rax
	jz	SkipOutError
	mov	rax, [HandleStdOut]
	mov	rbx, MsgErrOutFile
	mov	rcx, ValMsgErrOutFileSize
	call	NtWriteFile
	jmp	ExitProcess
	SkipOutError:
	
	mov	rax, [FileHandle]
	mov	rbx, ValWriteAddr
	mov	rcx, ValWriteAddrSize
	call	NtWriteFile
	
ExitProcess:
	call	NtTerminateProcess
	call	NtTerminateProcess	
; ################################### S U B R O U T I N E S ###################################
; --------------------------------------------------------------------
ParseArguments:
	mov	rax, [PEB]
	mov	rax, [rax + 0x20] ; PEB -> ProcessParameters
	; Find space
	mov	rsi, [rax + 0x78] ; ProcessParameters -> CommandLine.Buffer
	movzx	rbp, word [rax + 0x72] ; ProcessParameters -> CommandLine.MaximumLength
	mov	rdi, 0x22	; Ascii '"' char
	add	rsi, 2		; Jump over first '"' char in the program path
	add	rbp, rsi
	call	AbiFindCharS
	add	rsi, 2		; Jump over last '"' char in the program path
	
	call	AbiSkipWhitespace
	cmp	rsi, rbp
	jae	.PrintMsgHelp
	
	; Parse input file name
	mov	rdi, InputFileName
	cmp	byte [rsi], 0x22 ; Check for quotation mark
	jnz	.SkipProcessQuotedPath1
	mov	word [rdi], 0x0022 ; Manually add '"' for later use
	add	rdi, 2
	add	rsi, 2		; Skip over '"' char
	mov	rbp, 0x0022	; Add '"' as terminator
	call	StringCopyEx16
	mov	word [rdi], 0x0022
	add	rsi, 2
	jmp	.OutputFile
	.SkipProcessQuotedPath1:
	mov	rbp, 0x0020
	call	StringCopyEx16
	
	.OutputFile:
	cmp	byte [rsi], 0x20
	jnz	.PrintMsgHelp
	
	call	AbiSkipWhitespace
	; Parse output file name
	mov	rdi, OutputFileName
	cmp	byte [rsi], 0x22 ; Check for quotation mark
	jnz	.SkipProcessQuotedPath2
	mov	word [rdi], 0x0022
	add	rdi, 2
	add	rsi, 2		; Skip over '"' char
	mov	rbp, 0x0022	; Add '"' as terminator
	call	StringCopyEx16
	mov	word [rdi], 0x0022
	add	rsi, 2
	jmp	.Done
	.SkipProcessQuotedPath2:
	mov	rbp, 0x0020
	call	StringCopyEx16
	.Done:
	ret
	
	.PrintMsgHelp:
	add	rsp, 8
	jmp	PrintMsgHelp
; --------------------------------------------------------------------
; Gets string with path [rsi] and it's size (rbp) 
; and appends string [rdi] over last segment string
; => returns in (rsi) updated size of modified string
AppendStringToPath:
	mov	qword [UNICODE_STRING.Buffer], rsi
	cmp	byte [rdi], 	0x22 ; Check for quotation mark
	jz	.QuotedAbsolutePath
	cmp	byte [rdi + 2], 0x3A ; Check for colon char
	jz	.AbsolutePath
	
	mov	rax, [PEB]
	call	GetRelativeNtPath
	
	mov	rdx, rsi 	; Get start of rsi
	add	rsi, r9
	sub	rsi, 2		; Go to last character
	.LoopToSlash:
	movzx	rax, word [rsi]
	cmp	rax, 0x005C	; '\' in UTF-16 in little-endian
	jz	.DoneLoopToSlash
	sub	rsi, 2
	jmp	.LoopToSlash
	.DoneLoopToSlash:
	add	rsi, 2
	
	.AppendString1:
	movzx	rax, word [rdi]
	cmp	rax, 0
	jz	.DoneAppendString1
	mov	[rsi], ax
	add	rsi, 2
	add	rdi, 2
	jmp	.AppendString1
	.DoneAppendString1:

	sub	rsi, rdx	; Get final path size in rsi
	
	mov	[UNICODE_STRING.Length], si
	add	rsi, 2
	mov	[UNICODE_STRING.MaximumLength], si
	ret
	
	.QuotedAbsolutePath:
	mov	r8, rsi
	add	rdi, 2		; Skip over quotation mark
	mov	rbp, 0x0022
	jmp	.Copy
	.AbsolutePath:
	mov	r8, rsi
	xor	rbp, rbp
	.Copy:
	mov	rax, 0x005C003F003F005C
	mov	[rsi], rax
	add	rsi, 8		; Skip over /??/ prefix
	xchg	rsi, rdi
	call	StringCopyEx16
	mov	word [rdi], 0
	mov	rbx, rdi
	sub	rbx, r8		; Get size of total path
	
	mov	[UNICODE_STRING.Length], bx
	add	rbx, 2
	mov	[UNICODE_STRING.MaximumLength], bx
	ret
; --------------------------------------------------------------------
GetRelativeNtPath:
	mov	rax, [rax + 0x20]	; PEB -> ProcessParameters
	mov	r8, [rax + 0x68]	; ProcessParameters -> ImagePathName.Buffer
	
	mov	r9, RelativePath
	mov	rbx, 0x005C003F003F005C	; '\??\' prefix in UTF-16 and little-endian
	mov	[r9], rbx
	add	r9, 8
		
	.CopyPathFromPEB:
	movzx	rax, word [r8]
	cmp	ax, 0			
	jz	.DoneCopyPathFromPEB
	mov	[r9], ax
	add	r8, 2
	add	r9, 2	
	jmp	.CopyPathFromPEB
	.DoneCopyPathFromPEB:
	sub	r9, RelativePath	; Get size in r9
	ret
; --------------------------------------------------------------------
InitRegsAVX2:
	mov	r8, ValReadAddr
	mov	r10, 0x800000000000000 or 0x100000000000 or 0x100000000 or 0x2000 or 0x400 or 0x200 ; |';'|','|' '|'\r'|'\n'|'\t'| bitmask
	mov	r11, 0x3FF000000000000 	; ASCII numbers bitmask
	mov	r12, ValScratchAddr
	mov	r14, ValWriteAddr
	mov	eax, 0x21212121
	movd	xmm14, eax
	vpbroadcastd ymm14, xmm14	; Ascii whitespace range	
	mov	eax, 0x3B3B3B3B
	movd	xmm13, eax
	vpbroadcastd ymm13, xmm13	; Ascii ';' character		
	mov	eax, 0x0A0A0A0A	
	movd	xmm12, eax
	vpbroadcastd ymm12, xmm12	; Ascii '\n' character		
	mov	eax, 0x3A3A3A3A	
	movd	xmm11, eax
	vpbroadcastd ymm11, xmm11	; Ascii ':' character	
	ret
	; xmm10
	; xmm9
	; xmm8
; --------------------------------------------------------------------
InitRegs:
	mov	r8, ValReadAddr
	mov	r10, 0x800000000000000 or 0x100000000000 or 0x100000000 or 0x2000 or 0x400 or 0x200 ; |';'|','|' '|'\r'|'\n'|'\t'| bitmask
	mov	r11, 0x3FF000000000000 	; ASCII numbers bitmask
	mov	r12, ValScratchAddr
	mov	r14, ValWriteAddr
	mov	eax, 0x21212121
	movd 	xmm14, eax
	pshufd	xmm14, xmm14, 0		; Ascii whitespace range
	mov	eax, 0x3B3B3B3B
	movd 	xmm13, eax
	pshufd	xmm13, xmm13, 0		; Ascii ';' character
	mov	eax, 0x0A0A0A0A		
	movd	xmm12, eax
	pshufd	xmm12, xmm12, 0		; Ascii '\n' character
	mov	eax, 0x3A3A3A3A		
	movd	xmm11, eax
	pshufd	xmm11, xmm11, 0		; Ascii ':' character
	ret
	; xmm10
	; xmm9
	; xmm8
; --------------------------------------------------------------------
SkipLineWhitespace:
	movzx	rdx, byte [r8]	; If NULL byte before space then end of input file
	cmp	dl, 0		
	jz	WriteFile
	
	mov	rsi, r8
	call	AbiSkipWhitespace
	mov	r8, rsi
	
	movzx	rdx, byte [r8]	; If NULL byte after space then end of input file
	cmp	dl, 0		
	jz	WriteFile
		
	cmp	rdx, 63
	cmovae	edx, r11d
	bt	r10, rdx	; If terminator or comment found before any parameters skip Parser
	jnc	.Skip
	mov	rsi, r8
	call	AbiLoopToTerminator
	mov	r8, rsi
	add	r8, 1		; Jump over '\n' character
	add	rsp, 8
	jmp 	NextInputLine
	.Skip:
	ret
; --------------------------------------------------------------------
Parser:
	mov	rsi, r8
	call	AbiSkipCharacters
	mov	r8, rsi
	
	cmp	byte [r8], 0	; Check if NULL before skipping space
	jz	ProcessLine
	
	mov	rsi, r8
	call 	AbiSkipWhitespaceEx
	mov	r8, rsi
	
	movzx	rdx, byte [r8]	
	cmp	rdx, 63
	cmova	dx, r11w
	bt	r10, rdx	; If byte is not terminator/comment => parse next argument
	jnc	.Skip
	mov	rsi, r8
	call	AbiLoopToTerminator
	mov	r8, rsi
	add	r8, 1		; Jump over '\n' character
	add	rsp, 8
	jmp 	ProcessLine
	.Skip:
	ret
; --------------------------------------------------------------------
MakeMask:
	mov	rdi, rax	; Save mnemonic
	shl	rbx, 32		; Move first by 4 bytes offset
	shl	rcx, 48		; Move second by 6 bytes offset 
	or	rax, rbx
	or	rax, rcx	; Make the instruction mask
	; Apply Mask
	mov	rsi, rax
	shr	rsi, ValShift1
	xor	rax, rsi
	mov	rsi, rax
	shl	rsi, ValShift2
	xor	rax, rsi
	mov	rsi, rax
	shr	rsi, ValShift3
	xor	rax, rsi
	and	rax, ValMask
	mov	rax, [EncodingTable + rax * 8] ; Get binary opcode
	ret
; --------------------------------------------------------------------
MakeInstruction:
	shr	rax, 32		; Remove mnemonic check prefix
	movzx	rsi, al 	; Get instruction type	
	shr 	rax, 8 		; Remove the type prefix
	
	cmp 	rsi, 0001b 	; Reg <- Reg
	jz	.RegReg
	cmp	rsi, 0010b 	; Imm
	jz	.ImmORReg
	cmp	rsi, 0011b 	; Reg
	jz 	.ImmORReg
	cmp	rsi, 0100b	; NoArg
	jz	.NoArg
	.RegImm:
	or	rax, rdi	; 0000_0000|OpReg
	shl	rbp, 8
	or	rax, rbp	; Imm8|Op000
	ret
	.RegReg:
	shl	rdi, 12		
	or	rax, rdi	; 0Reg-0000|Op000
	shl	rbp, 8
	or	rax, rbp	; 0000-0Reg|Op000
	ret
	.ImmORReg:
	shl	rdi, 8
	or	rax, rdi	; Imm8/Reg|Op000
	.NoArg:
	ret
	; -------------------------------------------
ProcessInit:
	xor	r15, r15 	; Prepare Mask in r15
	not	r15
	.Process:
	movzx	rbp, dl
	test	rbp, rbp
	jz	.DoneProcess	; If NULL exit
	cmp	rbp, 63
	cmova	bp, r11w
	bt	r11, rbp
	jc	.NumberInit
	movzx	rbp, dl
	cmp	rbp, 63
	cmova	bp, r11w
	bt	r10, rbp 	; If whitespace/terminator/comment => exit
	jc	.DoneProcess
	shl	r15, 8 		; Increment mask if not number 
	shr	rdx, 8 		; Next char
	jmp	.Process
	
	.NumberInit:
	xor	rsi, rsi
	.Number:
	movzx	rbp, dl
	cmp	rbp, 63
	cmova	bp, r11w
	bt	r11, rbp
	jnc	.DoneProcess
	sub	dl, '0'
	imul	rsi, 10
	movzx	rdi, dl
	add	rsi, rdi
	shr	rdx, 8 		; Next char
	jmp	.Number
	.DoneProcess:
	not	r15 		; Make mask
	ret
; --------------------------------------------------------------------
ProcessArgument:
	test	edx, edx
	jz	.ProcessInstruction
	call	ProcessInit
	ret
	.ProcessInstruction:
	add	rsp, 8
	jmp	ProcessInstruction
; --------------------------------------------------------------------
WriteInstruction:
	mov	[r14], ax	; Write instruction to buffer
	add	r14, 2
	movq	rax, xmm10	; If label => patch last byte of buffer with real label RA
	test	rax, rax
	jnz	.DereferenceLabel
	ret
	.DereferenceLabel:
	add	rsp, 8
	jmp	DereferenceLabel
; --------------------------------------------------------------------
CheckValidInstruction:
	cmp	eax, edi	; Check mnemonic
	setnz	sil
	movq	rdi, xmm10
	test	rdi, rdi	; Check label flag
	setz	dil
	and	sil, dil	; If not valid mnemonic and no label flag => illegal instruction
	jnz	.Error
	ret
	.Error:
	mov	rax, [HandleStdOut]
	mov	rbx, MsgError
	mov	rcx, ValMsgErrorSize
	call	NtWriteFile
	
	add	rsp, 8
	jmp	WriteFile
; --------------------------------------------------------------------
PrintMsgHelp:
	mov	rax, [HandleStdOut]
	mov	rbx, MsgHelp
	mov	rcx, ValMsgHelpSize
	call	NtWriteFile
	add	rsp, 8
	jmp	ExitProcess
; --------------------------------------------------------------------
; Gets custom terminator in rbp
StringCopyEx16:
	.Loop:
	movzx	rax, word [rsi]
	cmp	rax, 0
	setz	bl
	cmp	rax, rbp
	setz	cl
	or	bl, cl
	jnz	.Done
	mov	word [rdi], ax
	add	rsi, 2
	add	rdi, 2
	jmp	.Loop
	.Done:
	ret
; --------------------------------------------------------------------
; =======================================LABEL SUBROUTINES=======================================
; --------------------------------------------------------------------
CheckArgumentForInitLabel:
	mov	rsi, r8
	call	AbiCheckLabel
	test	rsi, rsi
	jnz	.Found
	ret
	.Found:	
	mov	rsi, r8
	call	AbiCleanString
	mov	rax, ValScratchAddr
	call	CheckIfLabelDefined
	call	WriteLabelToTable
	add	rsp, 8
	jmp	NextInputLine
; --------------------------------------------------------------------
CheckArgumentForLabel:
	mov	rsi, r8
	call	AbiCheckLabel
	test	rsi, rsi
	jz	.NotLabel
	mov	rsi, r8
	call	AbiCleanString
	movdqu	xmm9, xmm4	; Save label name to write it later
	add	r8, rbx		; Increment input pointer over label 
	mov	rsi, r8
	call	AbiLoopToTerminator
	mov	r8, rsi
	add	r8, 1		; Jump over '\n' character
	add	rsp, 8
	jmp	ProcessLine
	.NotLabel:
	xor	rdx, rdx	; Clear LabelFlag2
	ret
; --------------------------------------------------------------------
DereferenceLabel:
	call	SearchLabelTable
	cmp	rax, 1		; If return == 1 => label found in table
	jz	.NextInputLine
	
	mov	rdx, r14	; Move output file write addr for later byte count when label found
	mov	rcx, r8		; Move input file read addr into rcx
	
	mov	rsi, rcx
	call	AbiSkipWhitespace
	mov	rcx, rsi
	
	.Loop: 
	; Search for label ahead from input file
	movzx	rdi, byte [rcx]
	cmp	dil, 63
	cmovae	edi, r11d
	bt	r10, rdi	; If terminator or comment found => loop and don't inc addr
	jc	.NextLine
	mov	rsi, rcx
	call	AbiCheckLabel 	; If valid text found but no label init => loop and inc addr
	test	rsi, rsi
	jz	.NextLineInc
	call	CompareLabelToRefernce
	cmp	eax, 0xFFFF	
	jnz	.NextLine	; If label init found but no reference match => loop and don't inc addr
	; Label found => Patch and move input pointer
	call	AppendTableAndPatch
	jmp	.NextInputLine
	.NextLineInc:
	add	rdx, 2
	.NextLine:
	call	GoToNextLine
	jmp	.Loop
	
	.NextInputLine:
	add	rsp, 8
	jmp	NextInputLine
; --------------------------------------------------------------------
GoToNextLine:
	cmp	byte [rcx], 0
	jz	.LabelNotDefined
	; Loop to terminator
	mov	rsi, rcx
	call	AbiLoopToTerminator
	mov	rcx, rsi
	add	rcx, 1		; Go to terminator and jump over it
	; Skip whitespace
	mov	rsi, rcx
	call	AbiSkipWhitespace
	mov	rcx, rsi
	ret
	.LabelNotDefined:
	add	rsp, 8
	jmp	LabelNotDefined
; --------------------------------------------------------------------
LabelNotDefined:
	mov	rax, [HandleStdOut]
	mov	rbx, MsgErrLabel
	mov	rcx, ValMsgErrLabelSize
	call	NtWriteFile
	jmp	WriteFile
; --------------------------------------------------------------------
CheckIfLabelDefined:
	movdqu	xmm5, [rax]
	pcmpeqb	xmm5, xmm4
	pmovmskb rcx, xmm5
	cmp	rcx, 0xFFFF
	jz	.LabelAlreadyDefined
	add	rax, 32
	cmp	rax, r12
	jb	CheckIfLabelDefined
	ret
	.LabelAlreadyDefined:
	add	r8, rbx		; Increment input pointer over label
	mov	rsi, r8
	call	AbiLoopToTerminator		
	mov	r8, rsi
	add	r8, 1		; Jump over '\n' character
	add	rsp, 8
	jmp	NextInputLine
; --------------------------------------------------------------------
WriteLabelToTable:
	movdqu	[r12], xmm4
	add	r12, 16
	mov	rax, r14
	sub	rax, ValWriteAddr ; Get RA of next instruction
	mov	[r12], rax	; Write RA after label
	add	r12, 8 + 8	; 32 byte alignment
	add	r8, rbx		; Increment input pointer over label
	
	mov	rsi, r8 
	call	AbiLoopToTerminator
	mov	r8, rsi
	add	r8, 1		; Jump over '\n' character
	ret
; --------------------------------------------------------------------
SearchLabelTable:
	mov	rbx, ValScratchAddr
	.LoopLabel:
	movdqu	xmm5, [rbx] 
	pcmpeqb xmm5, xmm9
	pmovmskb rax, xmm5
	cmp	eax, 0xFFFF 	; Check if all 16 chars are equal
	jz	.DoneSearchLabel
	add	rbx, 16 + 8 + 8
	cmp	rbx, r12
	jb	.LoopLabel
	xor	rax, rax	
	ret
	.DoneSearchLabel:
	; ===== DONE =====
	add	rbx, 16		; Skip over current string to RA
	mov	rbx, [rbx]	; Dereference RA pointer
	lea	rax, [r14 - 1]	; Go to last byte
	mov	byte [rax], bl	; Patch last byte with 8 bit RA
	mov	rax, 1
	ret
; --------------------------------------------------------------------
AppendTableAndPatch:
	movdqu	[r12], xmm9	; Move reference string to table
	add	r12, 16
	sub	rdx, ValWriteAddr ; Get RA of next instruction	
	mov	[r12], rdx	; Write RA to table
	add	r12, 8 + 8
	lea	rax, [r14 - 1]	; Patch last output file byte
	mov	byte [rax], dl
	ret
; --------------------------------------------------------------------
CompareLabelToRefernce:
	mov	rsi, rcx
	call	AbiCleanString
	pcmpeqb	xmm4, xmm9	; Compare found string on line with reference one
	pmovmskb rax, xmm4
	ret	
; --------------------------------------------------------------------
; ################################### A V X 2   A B I   F U N C T I O N S ###################################
AbiLoopToTerminator:
	.Loop:
	cmp	byte [rsi], 0	; If NULL => end of file
	jz	.Done
	vmovdqu	ymm4, [rsi]
	vpcmpeqb ymm4, ymm4, ymm12 ; Check if '\n' present
	vpmovmskb rdi, ymm4
	test	rdi, rdi
	jnz	.Done
	add	rsi, 32
	jmp	.Loop
	.Done:
	tzcnt	rdi, rdi
	add	rsi, rdi
	ret
; --------------------------------------------------------------------
AbiSkipCharacters:
	mov	edi, 0x2C2C2C2C	; Ascii ',' character
	movd	xmm7, edi
	vpbroadcastd ymm7, xmm7
	.Loop:
	vmovdqu	ymm4, [rsi]
	
	vpmaxub	ymm5, ymm4, ymm14 ; Check whitespace range
	vpcmpeqb ymm5, ymm5, ymm14
	vpcmpeqb ymm6, ymm4, ymm13 ; Check for semicolon	
	vpcmpeqb ymm4, ymm4, ymm7 ; Check for comma
	vpor	ymm5, ymm5, ymm6 
	vpor	ymm5, ymm5, ymm4
	
	vpmovmskb edi, ymm5
	cmp	edi, -1		; If all character, loop until whitespace is found
	jz	.Next
	tzcnt	rdi, rdi
	add	rsi, rdi
	ret
	.Next:
	add	rsi, 32
	jmp	.Loop
; --------------------------------------------------------------------
AbiSkipWhitespaceEx:
	mov	edi, 0x2C2C2C2C	; Ascii ',' character
	movd	xmm7, edi
	vpbroadcastd ymm7, xmm7
	.Loop:
	vmovdqu	ymm4, [rsi]
	
	vpminub	ymm5, ymm4, ymm14 ; Check whitespace range
	vpcmpeqb ymm5, ymm5, ymm14
	vpcmpeqb ymm6, ymm4, ymm12 ; Check for line feed !and not allow it	
	
	vpor	ymm5, ymm5, ymm6 ; Make whitespace + line feed mask
	vpmovmskb edi, ymm5
	
	vpcmpeqb ymm4, ymm4, ymm7 ; Check for comma
	vpmovmskb ebp, ymm4
	not	ebp		; If comma is seen => !make it whitespace
	and	edi, ebp
	
	cmp	edi, -1		; If all character, loop until whitespace is found
	jz	.Next
	tzcnt	rdi, rdi
	add	rsi, rdi
	ret
	.Next:
	add	rsi, 32
	jmp	.Loop
; --------------------------------------------------------------------
AbiSkipWhitespace:
	.Loop:
	vmovdqu	ymm4, [rsi]
	vpminub	ymm4, ymm4, ymm14 ; Check whitespace range
	vpcmpeqb ymm4, ymm4, ymm14
	
	vpmovmskb edi, ymm4
	cmp	edi, -1		; If all whitespace, loop until character is found
	jz	.Next
	tzcnt	rdi, rdi
	add	rsi, rdi
	ret
	.Next:
	add	rsi, 32
	jmp	.Loop
; --------------------------------------------------------------------
AbiCheckLabel:
	vmovdqu	ymm4, [rsi]
	
	vpcmpeqb ymm5, ymm4, ymm11 ; Check for ':'
	vpmovmskb rsi, ymm5
	test	rsi, rsi
	jz	.False
	tzcnt	rsi, rsi
	
	vpmaxub	ymm5, ymm4, ymm14 ; Check for whitespace
	vpcmpeqb ymm5, ymm5, ymm14
	vpmovmskb rdi, ymm5	
	tzcnt	rdi, rdi
	
	cmp	rsi, rdi	; If ':' is above whitespace => label init not on current line => skip	
	ja	.False
	mov	rsi, 1
	movq	xmm10, rsi	; Set LabelFlag1
	ret
	.False:
	xor	rsi, rsi
	movq	xmm10, rsi
	ret
; --------------------------------------------------------------------
AbiCleanString:	
	vmovdqu	ymm4, [rsi]
		
	vpmaxub	ymm5, ymm4, ymm14 ; Check whitespace range
	vpcmpeqb ymm5, ymm5, ymm14
	vpcmpeqb ymm6, ymm4, ymm13 ; Check for semicolon
	vpor	ymm5, ymm5, ymm6
	
	vpmovmskb rdi, ymm5
	tzcnt	rdi, rdi	; Put number of trailing zeros in rdi
	mov	rsi, 32
	sub	rsi, rdi	; Count number of invalid bits
	vmovdqu	ymm5, [OffsetMaskAVX2 + rsi]
	vpand	ymm4, ymm4, ymm5 ; Keep only ascii characters
	ret
; --------------------------------------------------------------------
AbiFindCharS:
	movq 	xmm5, rdi
	vpbroadcastb ymm5, xmm5
	.Loop:
	cmp	rsi, rbp
	ja	.Done
	vmovdqu	ymm4, [rsi]
	vpcmpeqb ymm6, ymm4, ymm5
	vpmovmskb rdi, ymm6
	test	rdi, rdi
	jz	.Next
	
	tzcnt	rdi, rdi
	add	rsi, rdi
	.Done:
	ret
	.Next:
	add	rsi, 32
	jmp 	.Loop
; --------------------------------------------------------------------
; ################################### S E E 2   A B I   F U N C T I O N S ###################################
; --------------------------------------------------------------------
AbiLoopToTerminatorSSE2:
	.Loop:
	cmp	byte [rsi], 0	; If NULL => end of file
	jz	.Done
	movdqu	xmm4, [rsi]
	pcmpeqb	xmm4, xmm12 ; Check if '\n' present
	pmovmskb rdi, xmm4
	test	rdi, rdi
	jnz	.Done
	add	rsi, 16
	jmp	.Loop
	.Done:
	xor	rbp, rbp
	bsf	rbp, rdi
	add	rsi, rbp
	ret
; --------------------------------------------------------------------
AbiSkipCharactersSSE2:
	mov	edi, 0x2C2C2C2C	; Ascii ',' character
	movd	xmm7, edi
	pshufd	xmm7, xmm7, 0
	.Loop:
	movdqu	xmm4, [rsi]
	movups	xmm5, xmm4
	movups	xmm6, xmm4
	
	pmaxub	xmm4, xmm14	; Check whitespace range
	pcmpeqb	xmm4, xmm14
	pcmpeqb	xmm5, xmm13	; Check for semicolon
	pcmpeqb xmm6, xmm7	; Check for comma
	por	xmm4, xmm5
	por	xmm4, xmm6
	
	pmovmskb edi, xmm4
	cmp	edi, 0xFFFFFF	; If all character, loop until whitespace is found
	jz	.Next
	xor	rbp, rbp
	bsf	rbp, rdi
	add	rsi, rbp
	ret
	.Next:
	add	rsi, 16
	jmp	.Loop
; --------------------------------------------------------------------
AbiSkipWhitespaceExSSE2:
	mov	edi, 0x2C2C2C2C	; Ascii ',' character
	movd	xmm7, edi
	pshufd	xmm7, xmm7, 0
	.Loop:
	movdqu	xmm4, [rsi]
	movups	xmm5, xmm4
	movups	xmm6, xmm4
	
	pmaxub	xmm4, xmm14	; Check whitespace range
	pcmpeqb	xmm4, xmm14
	pcmpeqb	xmm5, xmm7	; Check for comma
	pcmpeqb	xmm6, xmm12	; Check for line feed
	por	xmm4, xmm5
	por	xmm4, xmm6
	
	pmovmskb edi, xmm4
	cmp	edi, 0x000000	; If all whitespace, loop until character is found
	jz	.Next
	not	edi
	xor	rbp, rbp
	bsf	rbp, rdi
	add	rsi, rbp
	ret
	.Next:
	add	rsi, 16
	jmp	.Loop
; --------------------------------------------------------------------
AbiSkipWhitespaceSSE2:
	.Loop:
	movdqu	xmm4, [rsi]
	pminub	xmm4, xmm14	; Check whitespace range
	pcmpeqb	xmm4, xmm14
	
	pmovmskb edi, xmm4
	cmp	edi, 0xFFFFFF	; If all whitespace, loop until character is found
	jz	.Next
	xor	rbp, rbp
	bsf	rbp, rdi
	add	rsi, rbp
	ret
	.Next:
	add	rsi, 16
	jmp	.Loop
; --------------------------------------------------------------------
AbiCheckLabelSSE2:
	movdqu	xmm4, [rsi]
	movups	xmm5, xmm4
	
	pcmpeqb	xmm4, xmm11	; Check for ':'
	pmovmskb rsi, xmm4
	test	rsi, rsi
	jz	.False
	xor	rdi, rdi
	bsf	rdi, rsi
	pmaxub	xmm5, xmm14	; Check for whitespace
	pcmpeqb xmm5, xmm14
	pmovmskb rsi, xmm5	
	xor	rbp, rbp
	bsf	rbp, rsi
	
	cmp	rdi, rbp	; If ':' is above whitespace => label init not on current line => skip	
	ja	.False
	mov	rsi, 1
	movq	xmm10, rsi	; Set LabelFlag1
	ret
	.False:
	xor	rsi, rsi
	movq	xmm10, rsi
	ret
; --------------------------------------------------------------------
AbiCleanStringSSE2:	
	movdqu	xmm4, [rsi]
	movdqu	xmm5, xmm4
	pmaxub	xmm5, xmm14	; Check whitespace range
	pcmpeqb	xmm5, xmm14
	movdqu	xmm6, xmm4
	pcmpeqb xmm6, xmm13 	; Check for semicolon
	por	xmm5, xmm6
	
	pmovmskb rsi, xmm5
	xor	rdi, rdi
	bsf	rdi, rsi	; Put number of trailing zeros in rdi
	mov	rsi, 16
	sub	rsi, rdi	; Count number of invalid bits
	movdqu	xmm5, [OffsetMask + rsi]
	pand	xmm4, xmm5	; Keep only ascii characters
	ret
; --------------------------------------------------------------------
; ################################### W I N D O W S   A P I   F U N C T I O N S ###################################
; --------------------------------------------------------------------
NtCreateFile:
	sub 	rsp, 40 + 56
	
	mov 	r10, rax
	mov 	edx, MAXIMUM_ALLOWED or SYNCHRONIZE
	mov 	r8, OBJECT_ATTRIBUTES
	mov 	r9, IO_STATUS_BLOCK
	mov 	qword [rsp + 40], 0 
	mov 	qword [rsp + 48], 0
	mov 	qword [rsp + 56], 0 
	mov 	qword [rsp + 64], rbx
	mov 	qword [rsp + 72], 32 
	mov 	qword [rsp + 80], 0 
	mov 	qword [rsp + 88], 0 
	
	mov	eax, 85
	syscall
	add 	rsp, 40 + 56
	ret
; --------------------------------------------------------------------
NtAllocateVirtualMemory:
	sub 	rsp, 40 + 16
	
	mov 	r10, -1
	mov 	rdx, rax 
	xor 	r8d, r8d 
	mov 	r9, rbx
	mov 	qword [rsp + 40], MEM_RESERVE or MEM_COMMIT
	mov 	qword [rsp + 48], PAGE_READWRITE
	
	mov	eax, 24
	syscall
	add 	rsp, 40 + 16
	ret
; --------------------------------------------------------------------
; Gets handle in [rax], pointer in (rbx) and size in (rcx)
NtWriteFile:
	sub 	rsp, 40 + 40
	
	mov 	r10, rax
	xor 	edx, edx 
	xor 	r8d, r8d 
	xor 	r9d, r9d 
	mov 	qword [rsp + 40], IO_STATUS_BLOCK 
	mov 	qword [rsp + 48], rbx
	mov 	qword [rsp + 56], rcx 
	mov 	qword [rsp + 64], 0 
	mov 	qword [rsp + 72], 0 
	
	mov	eax, 8
	syscall
	add 	rsp, 40 + 40
	ret
; --------------------------------------------------------------------
NtReadFile:
	sub 	rsp, 40 + 40
	
	mov 	r10, rax
	xor 	edx, edx 
	xor 	r8d, r8d 
	xor 	r9d, r9d 
	mov 	qword [rsp + 40], IO_STATUS_BLOCK 
	mov 	qword [rsp + 48], rbx
	mov 	qword [rsp + 56], rcx
	mov 	qword [rsp + 64], 0 
	mov 	qword [rsp + 72], 0 
	
	mov	eax, 6
	syscall
	add 	rsp, 40 + 40
	ret
; --------------------------------------------------------------------
NtTerminateProcess:
	xor 	r10d, r10d
	xor 	edx, edx
	
	mov 	eax, 44
	syscall
	ret
; --------------------------------------------------------------------
; ====================================================
; ################################### D A T A ###################################
section '.data' data readable writeable

MsgErrInFile:	db "Error: Input file not found.",10
MsgErrOutFile:	db "Error: Cannot create output file.",10
MsgHelp:	db "Usage: LASM (source) [output]",10
		db "Examples:",10  
		db "  LASM.exe Main.asm Main.bin",10
		db "  LASM.exe C:\Main.asm D:\Main.bin",10
		db '  LASM.exe "C:\A Folder\Main.asm" "D:\B Folder\Main.bin"',10
MsgErrLabel:	db "Error: Label not defined.",10
MsgVersion:	db "Light RISC Assembler v3.0",10
MsgError:	db "Error: Illegal instruction.",10

BaseAddr	dq ValBaseAddr
BaseAddrSize	dq ValBaseAddrSize
; _________________Structures_________________
align 8
OffsetMask:
	.Positive:			db 16 dup (0xFF)
	.Zero:				db 16 dup (0)

OffsetMaskAVX2:
	.Positive:			db 32 dup (0xFF)
	.Zero:				db 32 dup (0)
	
EncodingTable:
	dd "jns"
	dw 10011_100_00000010b
	dw 0
	dd "mul"
	dw 01110_000_00000000b
	dw 0
	rq 12
	dd "and"
	dw 10111_000_00000000b
	dw 0
	dd "add"
	dw 01100_000_00000000b
	dw 0
	rq 11
	dd "shl"
	dw 11110_001_00000001b
	dw 0
	rq 1
	dd "rol"
	dw 11101_000_00000000b
	dw 0
	rq 11
	dd "call"
	dw 11011_000_00000010b
	dw 0
	rq 5
	dd "mov"
	dw 00011_000_00000001b
	dw 0
	rq 20
	dd "mov"
	dw 00010_000_00000001b
	dw 0
	rq 8
	dd "div"
	dw 10000_011_00000001b
	dw 0
	rq 8
	dd "mov"
	dw 01001_000_00000000b
	dw 0
	rq 14
	dd "jz"
	dw 10011_001_00000010b
	dw 0
	rq 9
	dd "mov"
	dw 01000_000_00000001b
	dw 0
	rq 17
	dd "jz"
	dw 10100_001_00000011b
	dw 0
	rq 3
	dd "or"
	dw 11000_000_00000000b
	dw 0
	rq 4
	dd "cmp"
	dw 10001_000_00000001b
	dw 0
	rq 57
	dd "mov"
	dw 01010_000_00000000b
	dw 0
	rq 1
	dd "mov"
	dw 00110_000_00000000b
	dw 0
	rq 10
	dd "xor"
	dw 11010_010_00000001b
	dw 0
	rq 6
	dd "sub"
	dw 10000_001_00000001b
	dw 0
	rq 2
	dd "ror"
	dw 11110_010_00000001b
	dw 0
	rq 1
	dd "shr"
	dw 10101_000_00000000b
	dw 0
	rq 4
	dd "hlt"
	dw 11111_111_00000100b
	dw 0
	rq 1
	dd "jns"
	dw 10100_100_00000011b
	dw 0
	rq 33
	dd "mul"
	dw 10000_010_00000001b
	dw 0
	rq 1
	dd "add"
	dw 10000_000_00000001b
	dw 0
	dd "and"
	dw 11010_000_00000001b
	dw 0
	rq 16
	dd "rol"
	dw 11110_011_00000001b
	dw 0
	rq 1
	dd "shl"
	dw 11100_000_00000000b
	dw 0
	rq 3
	dd "jnz"
	dw 10011_010_00000010b
	dw 0
	rq 7
	dd "mov"
	dw 00100_000_00000000b
	dw 0
	rq 26
	dd "mov"
	dw 00001_000_00000000b
	dw 0
	rq 6
	dd "div"
	dw 01111_000_00000000b
	dw 0
	rq 21
	dd "jmp"
	dw 10011_000_00000010b
	dw 0
	rq 3
	dd "js"
	dw 10011_011_00000010b
	dw 0
	dd "jno"
	dw 10100_110_00000011b
	dw 0
	rq 1
	dd "jo"
	dw 10011_101_00000010b
	dw 0
	dd "mov"
	dw 00111_000_00000000b
	dw 0
	rq 20
	dd "push"
	dw 11011_010_00000011b
	dw 0
	rq 2
	dd "js"
	dw 10100_011_00000011b
	dw 0
	dd "jno"
	dw 10011_110_00000010b
	dw 0
	dd "or"
	dw 11010_001_00000001b
	dw 0
	dd "jo"
	dw 10100_101_00000011b
	dw 0
	dd "jmp"
	dw 10100_000_00000011b
	dw 0
	rq 8
	dd "cmp"
	dw 10010_000_00000000b
	dw 0
	rq 16
	dd "pop"
	dw 11011_011_00000011b
	dw 0
	rq 37
	dd "jnz"
	dw 10100_010_00000011b
	dw 0
	rq 17
	dd "xor"
	dw 11001_000_00000000b
	dw 0
	rq 3
	dd "shr"
	dw 11110_000_00000001b
	dw 0
	rq 1
	dd "ror"
	dw 10110_000_00000000b
	dw 0
	rq 2
	dd "sub"
	dw 01101_000_00000000b
	dw 0
	rq 4
	dd "mov"
	dw 01011_000_00000001b
	dw 0
	rq 1
	dd "mov"
	dw 00101_000_00000001b
	dw 0
	rq 18
	dd "ret"
	dw 11011_001_00000100b
	dw 0
	; 54 Entries
	
; Windows API Structures 
align 8
UNICODE_STRING:
	.Length:			dw 0
	.MaximumLength:			dw 0
					dd 0
	.Buffer:			dq 0
	
OBJECT_ATTRIBUTES:
	.Length:			dd 48
					dd 0
	.RootDirectory:			dq 0
	.ObjectName:			dq UNICODE_STRING
	.Attributes:			dd 0
					dd 0
	.SecurityDescriptor:		dq 0
	.SecurityQualityOfService:	dq 0
	
IO_STATUS_BLOCK:
	.Status:			dq 0
	.Information:			dq 0
	
; _________________Macros_________________
; Subtract the addr of the next variable defined
ValMsgErrInFileSize	= MsgErrOutFile - MsgErrInFile
ValMsgErrOutFileSize	= MsgHelp - MsgErrOutFile
ValMsgHelpSize		= MsgErrLabel - MsgHelp
ValMsgErrLabelSize	= MsgVersion - MsgErrLabel
ValMsgVersionSize	= MsgError - MsgVersion 
ValMsgErrorSize		= BaseAddr - MsgError 

ValBaseAddr		= 0x20000000
ValBaseAddrSize		= ValReadAddrSize + ValWriteAddrSize + ValScratchAddrSize
ValReadAddr		= ValBaseAddr
ValReadAddrSize		= 0x1000
ValWriteAddr		= ValBaseAddr + ValReadAddrSize  
ValWriteAddrSize	= 0x100
ValScratchAddr		= ValBaseAddr + ValReadAddrSize + ValWriteAddrSize
ValScratchAddrSize	= 0x500

ValMask		= 511
ValShift1	= 11
ValShift2	= 21
ValShift3	= 41

; Windows API Macros
MEM_RESERVE		= 0x2000
MEM_COMMIT		= 0x1000
PAGE_READWRITE		= 4

FILE_OPEN		= 1
FILE_OVERWRITE_IF	= 5
MAXIMUM_ALLOWED 	= 0x02000000
SYNCHRONIZE		= 0x00100000

THREAD_ALL_ACCESS	= 0x1FFFFF
; _________________Uninitialized_________________
PEB:		rq 1
FileHandle: 	rq 1
RelativePath: 	rw 256
HandleStdOut:	rq 1
InputFileName:	rw 64
OutputFileName:	rw 64
; ######################################################################