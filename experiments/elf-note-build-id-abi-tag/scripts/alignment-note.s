/* Two private notes whose descriptor lengths are not multiples of four. */
.section .note.demo,"a",@note
.balign 4

/* First note: namesz=4, descsz=3, type=0x4242. */
.long 4
.long 3
.long 0x4242
.ascii "XYZ\0"
.byte 0x01, 0x02, 0x03
.balign 4

/* Second note starts at file-offset relative 20 within the section. */
.long 4
.long 1
.long 0x4243
.ascii "XYZ\0"
.byte 0xaa
.balign 4
