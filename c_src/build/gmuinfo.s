	.code16
	.file	"gmuinfo.c"
	.text
	.globl	gmu_main                        # -- Begin function gmu_main
	.type	gmu_main,@function
gmu_main:                               # @gmu_main
# %bb.0:
	pushl	%ebp
	pushl	%ebx
	pushl	%edi
	pushl	%esi
	subl	$1156, %esp                     # imm = 0x484
	#APP
	movw	$9, %bx
	callw	*%bx
	#NO_APP
	leal	108(%esp), %eax
	movw	%ax, 86(%esp)
	#APP
	movw	86(%esp), %bx
	movw	$84, %dx
	callw	*%dx
	#NO_APP
	leal	116(%esp), %eax
	movw	%ax, 84(%esp)
	#APP
	movw	84(%esp), %bx
	movw	$93, %dx
	callw	*%dx
	#NO_APP
	#APP
	movw	$87, %bx
	callw	*%bx
	#NO_APP
	movw	%ax, (%esp)                     # 2-byte Spill
	movl	$.L.str, %ebp
	movw	%bp, 82(%esp)
	#APP
	movw	82(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.1, %eax
	movw	%ax, 80(%esp)
	#APP
	movw	80(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.2, %eax
	movw	%ax, 78(%esp)
	#APP
	movw	78(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movw	%bp, 76(%esp)
	#APP
	movw	76(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.3, %eax
	movw	%ax, 74(%esp)
	#APP
	movw	74(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.4, %eax
	movw	%ax, 72(%esp)
	#APP
	movw	72(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.5, %eax
	movw	%ax, 70(%esp)
	#APP
	movw	70(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.6, %eax
	movw	%ax, 68(%esp)
	#APP
	movw	68(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.7, %eax
	movw	%ax, 66(%esp)
	#APP
	movw	66(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	cmpb	$18, (%esp)                     # 1-byte Folded Reload
	jne	.LBB0_2
# %bb.1:
	movl	$.L.str.8, %eax
	movw	%ax, 62(%esp)
	#APP
	movw	62(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	jmp	.LBB0_3
.LBB0_2:
	movl	$.L.str.9, %eax
	movw	%ax, 64(%esp)
	#APP
	movw	64(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
.LBB0_3:
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.10, %eax
	movw	%ax, 60(%esp)
	#APP
	movw	60(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	leal	108(%esp), %eax
	movw	%ax, 58(%esp)
	#APP
	movw	58(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.11, %eax
	movw	%ax, 56(%esp)
	#APP
	movw	56(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	leal	116(%esp), %eax
	movw	%ax, 54(%esp)
	#APP
	movw	54(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.12, %eax
	movw	%ax, 52(%esp)
	#APP
	movw	52(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.13, %eax
	movw	%ax, 50(%esp)
	#APP
	movw	50(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.14, %eax
	movw	%ax, 48(%esp)
	#APP
	movw	48(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.15, %eax
	movw	%ax, 46(%esp)
	#APP
	movw	46(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.16, %eax
	movw	%ax, 44(%esp)
	#APP
	movw	44(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.17, %eax
	movw	%ax, 42(%esp)
	#APP
	movw	42(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.18, %eax
	movw	%ax, 40(%esp)
	#APP
	movw	40(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.19, %eax
	movw	%ax, 38(%esp)
	#APP
	movw	38(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$18, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$9, %bx
	callw	*%bx
	#NO_APP
	movw	%bp, 36(%esp)
	#APP
	movw	36(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.20, %eax
	movw	%ax, 34(%esp)
	#APP
	movw	34(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movw	%bp, 32(%esp)
	#APP
	movw	32(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.21, %eax
	movw	%ax, 30(%esp)
	#APP
	movw	30(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.22, %eax
	movw	%ax, 28(%esp)
	#APP
	movw	28(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.23, %eax
	movw	%ax, 26(%esp)
	#APP
	movw	26(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	leal	132(%esp), %eax
                                        # kill: def $ax killed $ax killed $eax
	#APP
	movw	$66, %bx
	callw	*%bx
	setb	95(%esp)
	#NO_APP
	cmpb	$0, 95(%esp)
	je	.LBB0_5
# %bb.4:
	movl	$.L.str.24, %eax
	movw	%ax, 24(%esp)
	#APP
	movw	24(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	jmp	.LBB0_26
.LBB0_5:
	movb	132(%esp), %cl
	testb	%cl, %cl
	je	.LBB0_6
# %bb.7:
	leal	133(%esp), %edi
	xorl	%esi, %esi
	xorl	%eax, %eax
	xorl	%ebx, %ebx
.LBB0_8:                                # =>This Inner Loop Header: Depth=1
	cmpb	$44, %cl
	je	.LBB0_12
# %bb.9:                                #   in Loop: Header=BB0_8 Depth=1
	movzbl	%cl, %edx
	testl	%edx, %edx
	je	.LBB0_17
# %bb.10:                               #   in Loop: Header=BB0_8 Depth=1
	cmpb	$11, %al
	ja	.LBB0_16
# %bb.11:                               #   in Loop: Header=BB0_8 Depth=1
	movzbl	%al, %edx
	incb	%al
	movb	%cl, 95(%esp,%edx)
	jmp	.LBB0_16
.LBB0_12:                               #   in Loop: Header=BB0_8 Depth=1
	movl	%edi, 88(%esp)                  # 4-byte Spill
	movzbl	%al, %eax
	movb	$0, 95(%esp,%eax)
	movl	$.L.str.29, %eax
	movw	%ax, 22(%esp)
	movl	%esi, (%esp)                    # 4-byte Spill
	movl	%ebx, %ebp
	#APP
	movw	22(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	leal	95(%esp), %eax
	movw	%ax, 20(%esp)
	#APP
	movw	20(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	movl	%ebp, %ebx
	movl	(%esp), %esi                    # 4-byte Reload
	incl	%esi
	incb	%bl
	cmpb	$4, %bl
	je	.LBB0_14
# %bb.13:                               #   in Loop: Header=BB0_8 Depth=1
	xorl	%eax, %eax
	jmp	.LBB0_15
.LBB0_14:                               #   in Loop: Header=BB0_8 Depth=1
	movl	%esi, %ebp
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	%ebp, %esi
	xorl	%eax, %eax
	xorl	%ebx, %ebx
.LBB0_15:                               #   in Loop: Header=BB0_8 Depth=1
	movl	88(%esp), %edi                  # 4-byte Reload
.LBB0_16:                               #   in Loop: Header=BB0_8 Depth=1
	movb	(%edi), %cl
	incl	%edi
	jmp	.LBB0_8
.LBB0_17:
	movl	%esi, (%esp)                    # 4-byte Spill
	testb	%al, %al
	je	.LBB0_19
# %bb.18:
	movzbl	%al, %eax
	movb	$0, 95(%esp,%eax)
	movl	$.L.str.29, %eax
	movw	%ax, 18(%esp)
	movl	%ebx, %ebp
	#APP
	movw	18(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	leal	95(%esp), %eax
	movw	%ax, 16(%esp)
	#APP
	movw	16(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	movl	%ebp, %ebx
	incl	(%esp)                          # 4-byte Folded Spill
	incb	%bl
.LBB0_19:
	testb	%bl, %bl
	je	.LBB0_21
# %bb.20:
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	jmp	.LBB0_21
.LBB0_6:
	movl	$.L.str.25, %eax
	movw	%ax, 14(%esp)
	#APP
	movw	14(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$0, (%esp)                      # 4-byte Folded Spill
.LBB0_21:
	movl	$.L.str.26, %eax
	movw	%ax, 12(%esp)
	#APP
	movw	12(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	xorl	%ebp, %ebp
	movl	(%esp), %esi                    # 4-byte Reload
.LBB0_22:                               # =>This Inner Loop Header: Depth=1
	movzwl	%si, %eax
	imull	$52429, %eax, %eax              # imm = 0xCCCD
	shrl	$19, %eax
	leal	(%eax,%eax), %ecx
	leal	(%ecx,%ecx,4), %ecx
	movl	%esi, %edx
	subl	%ecx, %edx
	orb	$48, %dl
	movb	%dl, 95(%esp,%ebp)
	cmpl	$3, %ebp
	leal	1(%ebp), %ebp
	ja	.LBB0_24
# %bb.23:                               #   in Loop: Header=BB0_22 Depth=1
	cmpw	$9, %si
	movl	%eax, %esi
	ja	.LBB0_22
.LBB0_24:                               # =>This Inner Loop Header: Depth=1
	movb	94(%esp,%ebp), %al
	movb	%al, 4(%esp)
	movb	$0, 5(%esp)
	leal	4(%esp), %eax
	movw	%ax, 10(%esp)
	#APP
	movw	10(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	decl	%ebp
	jne	.LBB0_24
# %bb.25:
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
.LBB0_26:
	movl	$.L.str.27, %eax
	movw	%ax, 8(%esp)
	#APP
	movw	8(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	movl	$.L.str.28, %eax
	movw	%ax, 6(%esp)
	#APP
	movw	6(%esp), %si
	movw	$3, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$15, %bx
	callw	*%bx
	#NO_APP
	#APP
	movw	$18, %bx
	callw	*%bx
	#NO_APP
	addl	$1156, %esp                     # imm = 0x484
	popl	%esi
	popl	%edi
	popl	%ebx
	popl	%ebp
	retl
.Lfunc_end0:
	.size	gmu_main, .Lfunc_end0-gmu_main
                                        # -- End function
	.section	.text.start,"ax",@progbits
	.globl	_start                          # -- Begin function _start
	.type	_start,@function
_start:                                 # @_start
# %bb.0:
	#APP
	movl	$65520, %esp                    # imm = 0xFFF0
	calll	gmu_main
	retw

	#NO_APP
.Lfunc_end1:
	.size	_start, .Lfunc_end1-_start
                                        # -- End function
	.type	.L.str,@object                  # @.str
	.section	.rodata.str1.1,"aMS",@progbits,1
.L.str:
	.asciz	"========================================"
	.size	.L.str, 41

	.type	.L.str.1,@object                # @.str.1
.L.str.1:
	.asciz	"          RUTHWIN OS - SYSINFO"
	.size	.L.str.1, 31

	.type	.L.str.2,@object                # @.str.2
.L.str.2:
	.asciz	"             WEEK 6 C APP"
	.size	.L.str.2, 26

	.type	.L.str.3,@object                # @.str.3
.L.str.3:
	.asciz	"OS Name      : RUTHWIN OS"
	.size	.L.str.3, 26

	.type	.L.str.4,@object                # @.str.4
.L.str.4:
	.asciz	"Base OS      : MikeOS 4.7.0"
	.size	.L.str.4, 28

	.type	.L.str.5,@object                # @.str.5
.L.str.5:
	.asciz	"Architecture : 16-bit x86"
	.size	.L.str.5, 26

	.type	.L.str.6,@object                # @.str.6
.L.str.6:
	.asciz	"Load Offset  : 0x8000"
	.size	.L.str.6, 22

	.type	.L.str.7,@object                # @.str.7
.L.str.7:
	.asciz	"API Version  : "
	.size	.L.str.7, 16

	.type	.L.str.8,@object                # @.str.8
.L.str.8:
	.asciz	"18"
	.size	.L.str.8, 3

	.type	.L.str.9,@object                # @.str.9
.L.str.9:
	.asciz	"UNKNOWN"
	.size	.L.str.9, 8

	.type	.L.str.10,@object               # @.str.10
.L.str.10:
	.asciz	"Time         : "
	.size	.L.str.10, 16

	.type	.L.str.11,@object               # @.str.11
.L.str.11:
	.asciz	"Date         : "
	.size	.L.str.11, 16

	.type	.L.str.12,@object               # @.str.12
.L.str.12:
	.asciz	"C API -> OS SERVICE"
	.size	.L.str.12, 20

	.type	.L.str.13,@object               # @.str.13
.L.str.13:
	.asciz	"print ->0003 clear ->0009"
	.size	.L.str.13, 26

	.type	.L.str.14,@object               # @.str.14
.L.str.14:
	.asciz	"newline->000F wait ->0012"
	.size	.L.str.14, 26

	.type	.L.str.15,@object               # @.str.15
.L.str.15:
	.asciz	"time ->0054 api ->0057"
	.size	.L.str.15, 23

	.type	.L.str.16,@object               # @.str.16
.L.str.16:
	.asciz	"date ->005D"
	.size	.L.str.16, 12

	.type	.L.str.17,@object               # @.str.17
.L.str.17:
	.asciz	"Week 6: runtime OS API info"
	.size	.L.str.17, 28

	.type	.L.str.18,@object               # @.str.18
.L.str.18:
	.asciz	"read successfully from C."
	.size	.L.str.18, 26

	.type	.L.str.19,@object               # @.str.19
.L.str.19:
	.asciz	"Press any key for Week 8 API demo..."
	.size	.L.str.19, 37

	.type	.L.str.20,@object               # @.str.20
.L.str.20:
	.asciz	"       RUTHWIN OS - WEEK 8 C API"
	.size	.L.str.20, 33

	.type	.L.str.21,@object               # @.str.21
.L.str.21:
	.asciz	"C wrapper: gmu_get_file_list()"
	.size	.L.str.21, 31

	.type	.L.str.22,@object               # @.str.22
.L.str.22:
	.asciz	"OS service: os_get_file_list (0x0042)"
	.size	.L.str.22, 38

	.type	.L.str.23,@object               # @.str.23
.L.str.23:
	.asciz	"Directory entries from the kernel:"
	.size	.L.str.23, 35

	.type	.L.str.24,@object               # @.str.24
.L.str.24:
	.asciz	"ERROR: kernel could not read directory."
	.size	.L.str.24, 40

	.type	.L.str.25,@object               # @.str.25
.L.str.25:
	.asciz	"(No files found)"
	.size	.L.str.25, 17

	.type	.L.str.26,@object               # @.str.26
.L.str.26:
	.asciz	"File count: "
	.size	.L.str.26, 13

	.type	.L.str.27,@object               # @.str.27
.L.str.27:
	.asciz	"API 0x0042 returned the disk file list to C."
	.size	.L.str.27, 45

	.type	.L.str.28,@object               # @.str.28
.L.str.28:
	.asciz	"Press any key to return..."
	.size	.L.str.28, 27

	.type	.L.str.29,@object               # @.str.29
.L.str.29:
	.asciz	"  "
	.size	.L.str.29, 3

	.ident	"clang version 22.1.7 (https://github.com/msys2/MINGW-packages b8f306ad57e0c8f3f15aed0dc809d7e3e8e2eee9)"
	.section	".note.GNU-stack","",@progbits
	.addrsig
	.addrsig_sym gmu_main
	.addrsig_sym _start
