/*
;  mipsel.r3000-ps1.asm -- ps1/exe program entry & decompressor
;
;  This file is part of the UPX executable compressor.
;
;  Copyright (C) Markus Franz Xaver Johannes Oberhumer
;  Copyright (C) Laszlo Molnar
;  Copyright (C) Jens Medoch
;  All Rights Reserved.
;
;  UPX and the UCL library are free software; you can redistribute them
;  and/or modify them under the terms of the GNU General Public License as
;  published by the Free Software Foundation; either version 2 of
;  the License, or (at your option) any later version.
;
;  This program is distributed in the hope that it will be useful,
;  but WITHOUT ANY WARRANTY; without even the implied warranty of
;  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;  GNU General Public License for more details.
;
;  You should have received a copy of the GNU General Public License
;  along with this program; see the file COPYING.
;  If not, write to the Free Software Foundation, Inc.,
;  59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
;
;  Markus F.X.J. Oberhumer              Laszlo Molnar
;  <markus@oberhumer.com>               <ezerotven+github@gmail.com>
;
;  Jens Medoch
;  <375371103+b8ander@users.noreply.github.com>
;
*/

            .set    mips1
            .set    noreorder
            .set    noat
            .altmacro


#include "arch/mips/r3000/macros.ash"
#include "arch/mips/r3000/bits.ash"


/*
=============
============= lzma decompressor
=============
*/

#define CLzmaDecoderState   a0   /* CLzmaDecoderState */
#define inStream            a1
#define inSize              a2
#define pinSizeprocessed    a3  /*  *inSizeprocessed */

#define outStream           t0
#define outSize             t1
#define poutSizeProcessed   t2

#define dst_save            0*SZ_REG
#define outSizeProcessed    1*SZ_REG
#define inSizeProcessed     2*SZ_REG
#define src_end             3*SZ_REG    /* end of the compressed data (mset.sc_cnt) */

            lzma_args_sz =  4*SZ_REG

/*
=============
============= none
=============
*/

.if (PS1)
    SZ_REG = 4
.else
    SZ_REG = 8
.endif

.macro mCDBOOT s
    .if (\s == 1)
        REG_SZ = (5*SZ_REG)
        CDBOOT = 1
    .else
        REG_SZ = (6*SZ_REG)
        CDBOOT = 0
    .endif
.endm

.macro  regs    _w, sz, reg
             \_w     pc,SZ_REG*0(\reg)
             \_w     src,SZ_REG*1(\reg)
             \_w     cnt,SZ_REG*2(\reg)
             \_w     pinSizeprocessed,SZ_REG*3(\reg)
             \_w     ra,SZ_REG*4(\reg)
            REG_SZ = (5*SZ_REG)
    .if (\sz == 1)
             \_w     tmp,SZ_REG*5(\reg)
            REG_SZ = (6*SZ_REG)
    .endif
.endm

.macro  push    sz = 0, reg = sp
    .if (PS1)
             regs    sw,\sz,\reg
    .else
             regs    sd,\sz,\reg
    .endif
.endm

.macro  pop     ok = 0, reg = sp
    .if (PS1)
             regs    lw,\ok,\reg
    .else
             regs    ld,\ok,\reg
    .endif
.endm

.macro  SysFlushCache
    .if (PS1)
            PRINT ("SYSCALL PS1")
            li      t2,160
            jalr    ra,t2
            li      t1,68
    .else
            PRINT ("SYSCALL PS2")
            move    a0, zero
            li      v1, 100
            syscall
    .endif
.endm

/*
.macro  EnterCriticalSection
            li      a0, 1
            syscall
.endm


.macro  ExitCriticalSection
            li      a0, 2
            syscall
.endm
*/


/*
=============
============= ENTRY POINT cd-boot
=============
*/
            mCDBOOT 1

section     cdb.start
            la      tmp,hdr_ofs    // prepare to compute value
            sll     dst,pXhdr,4    // get header in ih.epc seg
            sra     dst,4
            addu    dst,tmp        // prepare to compute value
            jr      dst
            subiu   sp,REG_SZ      // prep to adjust stack

section     cdb.entry
            push                   // push used regs
            la      src,cpr_addr   // load compressed data offset

section     cdb.start.lzma
            la      tmp,hdr_ofs    // prepare to compute value
            sll     dst,pXhdr,4    // get header in ih.epc seg
            sra     dst,4
            addu    dst,tmp        // prepare to compute value
            li      tmp,%lo(ldr_sz+REG_SZ)  // size of decomp. routine
            jr      dst
            subu    sp,tmp         // adjust the stack with this size

// LZMA, folded: the NRV2B compressed decoder is unpacked to the stack
section     cdb.entry.lzma.fold
            push    1              // push used regs
            addiu   src,t0,lzma_cpr // load compressed data offset
            addiu   dst,sp,REG_SZ

// LZMA: the decoder runs uncompressed from the header
section     cdb.entry.lzma
            push    1              // push used regs

section     cdb.lzma.cpr
            la      src,cpr_addr   // load compressed data offset

section     cdb.dec.ptr
            la      dst,unc_addr   // load decompression data offset

section     cdb.dec.ptr.hi
            lui     dst,%hi(unc_addr)

section     cdb.exit
            SysFlushCache
            pop                    // pop used regs with marker for entry
            j       entry
            addiu   sp,REG_SZ


/*
=============
============= ENTRY POINT console
=============
*/
            mCDBOOT 0

section     con.start
            li      tmp,%lo(ldr_sz+REG_SZ)  // size of decomp. routine
            subu    sp,tmp          // adjust the stack with this size
            push    1               // push used regs
            addiu   pc,sp,REG_SZ    // get offset for decomp. routine
            move    dst,pc
            la      src,pdcrt       // load decompression routine's offset

section     con.mcpy
            addiu   cnt,dst,%lo(ldr_sz)    // amount of removed zero's at eof
1:          addiu   src,4
            addiu   dst,4
            lw      var,-4(src)
            bne     cnt,dst,1b
            sw      var,-4(dst)

section     lzma.prep
            addiu   pc,dst,%lo(lzma_init_off)

section     con.padcd
            addiu   src,%lo(PAD)    // adjust pointer to compressed data

section     dec.ptr
            lui     dst,%hi(unc_addr)    // load decompress data offset
            jr      pc
            addiu   dst,%lo(unc_addr)

section     dec.ptr.hi
            jr      pc
            lui     dst,%hi(unc_addr)

section     con.exit
            SysFlushCache
            pop     1               // pop used regs with marker for entry
            j       entry
            addu    sp,tmp


/*
=============
============= ENTRY POINT bss
=============
*/
            mCDBOOT 0

section     bss.cdb.start.lzma
            la      tmp,hdr_ofs    // prepare to compute value
            sll     dst,pXhdr,4    // get header in ih.epc seg
            sra     dst,4
            addu    dst,tmp        // prepare to compute value
            jr      dst
            move    tmp,sp

section     bss.cdb.entry.lzma.fold
            la      sp,wrkmem-REG_SZ
            push    1                // push used regs
            addiu   src,t0,lzma_cpr  // compressed lzma decoder offset
            addiu   dst,sp,REG_SZ

section     bss.cdb.entry.lzma
            la      sp,wrkmem-REG_SZ
            push    1                // push used regs

section     bss.con.start
            move    tmp,sp
            la      sp,wrkmem-REG_SZ
            push    1                // push used regs
            addiu   pc,sp,REG_SZ     // get offset for decomp. routine
            move    dst,pc
            la      src,pdcrt        // load decompression routine's offset

section     bss.exit
            SysFlushCache
            pop     1                // pop used regs with marker for entry
            j       entry
            move    sp,tmp


// =============
            // check src / dst delta for removed zero's
section     mset.sc_cnt
1:          addiu   dst,4
            bne     src,dst,1b
            sw      zero,-4(dst)

/*
=============
============= DECOMPRESSION
=============
*/

#include "arch/mips/r3000/nrv2b_d.ash"
#include "arch/mips/r3000/nrv2d_d.ash"
#include "arch/mips/r3000/nrv2e_d.ash"

// ========== cd-boot

            UCL_init    8,1,1
section     nrv2b.8bit
            build nrv2b, full
section     nrv2d.8bit
            build nrv2d, full
section     nrv2e.8bit
            build nrv2e, full

            UCL_init   32,1,1
section     nrv2b.32bit
            build nrv2b, full
section     nrv2d.32bit
            build nrv2d, full
section     nrv2e.32bit
            build nrv2e, full

// ========== console-run

            UCL_init    8,2,0
section     8bit.sub
            build 0, sub_only, gb8_e

            UCL_init   32,2,0
section     32bit.sub
            build 0, sub_only, gb32_e

section     nrv2b.small
            build nrv2b, without_sub
section     nrv2d.small
            build nrv2d, without_sub
section     nrv2e.small
            build nrv2e, without_sub


section     entry.marker            // calc marker for ldr offset

section     nrv.start

section     nrv.done
decomp_done:

section     lzma.decode
decompressor:

section     lzma.init
lzma_init:
            addiu   sp,%lo(lzma_stack_adjust-lzma_args_sz)
/*
            move    var,sp
1:
            sw      zero,0(var)
            addiu   tmp,4
            bnez    tmp,1b
            addiu   var,4
*/
            addiu   src,2
            la      inSize,lzma_c_len
            addu    pinSizeprocessed,src,inSize     // end of the compressed data
            sw      pinSizeprocessed,src_end(sp)    // a1..a3 do not survive the call
            la      outSize,lzma_u_len

            addu    poutSizeProcessed,sp,outSizeProcessed
            addiu   pinSizeprocessed,sp,inSizeProcessed

            la      tmp,lzma_properties
            addiu   CLzmaDecoderState,sp,lzma_args_sz
            sw      dst,dst_save(sp)
            bal     decompressor
            sw      tmp,0(CLzmaDecoderState)
            lw      dst,dst_save(sp)
            lw      outSize,outSizeProcessed(sp)
            lw      src,src_end(sp)
            li      tmp,%lo(lzma_stack_adjust-lzma_args_sz)
            subu    sp,tmp
            addu    dst,outSize

#include    "arch/mips/r3000/lzma_d.S"

#include    "include/header.S"

/* vim:set ts=8 sw=8 et: */
