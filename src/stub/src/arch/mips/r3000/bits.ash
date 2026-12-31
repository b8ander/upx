/*
;  bits.ash -- bit access for decompression
;
;  This file is part of the UCL data compression library.
;
;  Copyright (C) Markus Franz Xaver Johannes Oberhumer
;  All Rights Reserved.
;
;  The UCL library is free software; you can redistribute it and/or
;  modify it under the terms of the GNU General Public License as
;  published by the Free Software Foundation; either version 2 of
;  the License, or (at your option) any later version.
;
;  The UCL library is distributed in the hope that it will be useful,
;  but WITHOUT ANY WARRANTY; without even the implied warranty of
;  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;  GNU General Public License for more details.
;
;  You should have received a copy of the GNU General Public License
;  along with the UCL library; see the file COPYING.
;  If not, write to the Free Software Foundation, Inc.,
;  59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
;
;  Markus F.X.J. Oberhumer
;  <markus@oberhumer.com>
;  http://www.oberhumer.com/opensource/ucl/
;
;  Jens Medoch
;  <375371103+b8ander@users.noreply.github.com>
;
 */


#ifndef _MR3K_STD_CONF_
#define _MR3K_STD_CONF_ 1


;//////////////////////////////////////
;// register defines
;//////////////////////////////////////

#if defined(PS1)  /*{*/

#define pXhdr       s0
#define pc          a0
#define cnt         a2

#define tmp         at

#define dst         t0
#define src         a1
#define src_ilen    src
//#define ilen        src

#define var         t1

#define bb          t2
#define bc          t3
#define last_m_off  t4
#define m_len       t5

#define m_off       t6
#define m_pos       a3

#elif defined(_TARGET_LINUX_)  /*}{*/

#define pc          v1

#define tmp         at

/* decompress(src, src_len, dst, &dst_len, method); */
#define src         a0
#define dst         a2
#define src_ilen    src
//#define ilen        src

#define var         t0

#define bb          t1
#define bc          t2
#define last_m_off  t3
#define m_len       t4

#define m_off       t5
#define m_pos       t6

#else  /*}{*/

.print "\nwarning redefined src / dst\n"

#define pc          a3
#define cnt         a2

#define tmp         v1

#define src         a0
#define dst         a1
#define src_ilen    src
//#define ilen        src

#define var         t0

#define bb          t1
#define bc          t2
#define last_m_off  t3
#define m_len       t4

#define m_off       t5
#define m_pos       t6

#endif  /*}*/


DEBUG_NRV= 0
.if DEBUG_NRV  //{ registers used
LEN_ROV= 0x100000
#define dst0   s0
#define src0   s1
#define hi_rov s2
#define prov   s3
.endif  //} DEBUG_NRV


;//////////////////////////////////////
;// UCL init configuration
;//////////////////////////////////////

.macro  UCL_init    bsz,opt,fmcpy

            .if ((\bsz != 32) && (\bsz != 8))
                .error "UCL_init: bit buffer size must be 8 or 32"
            .else
            .if ((\opt < 0) || (\opt > 2))
                // 0 = full unroll, 1 = smaller ver, 2 = smallest ver
                .error "UCL_init: small level must be 0, 1 or 2"
            .endif
            .endif

            PRINT ("\bsz bit, small = \opt, fast memcpy = \fmcpy")

            UCL_NRV_BB = \bsz
            UCL_SMALL = \opt
            UCL_FAST = \fmcpy

.endm


;//////////////////////////////////////
;// init for all nrv2 variants
;//////////////////////////////////////

.macro  init    ret

            local   n0

.if DEBUG_NRV  //{ initialize the data pointers
        PUSH4 s0,s1,s2,s3
        move dst0,dst
        move src0,src_ilen
        move hi_rov,sp
        li prov,LEN_ROV
        sub prov,sp,prov
        move sp,prov
.endif  // DEBUG_NRV

    .if (UCL_SMALL == 2)
        .ifb ret
        /*
        // calc a ret adr for the first call to GETBIT.sub
        // and save this in "pc" reg. "pc" is used after uclmcpy
        // and saves 2 branches per loop and need 1 inst.
        */
            .error "init: need return address for pc"
        .endif
    .endif
            // first instruction: must not be a branch, it can be in a delay slot
            // (method check in mips.r3000-expand.S)
            lui     bc,1 << (31 - 16)
    .if (UCL_SMALL == 2)
            bal     n0
    .endif
            move    bb,bc
    n0:
            li      last_m_off,1
    .if (src != src_ilen)
            move    src_ilen,src
    .endif
    .if (UCL_SMALL == 2)
            addiu   pc,ra,(\ret - n0)
    .endif

.endm


;//////////////////////////////////////
;// getbit macro
;//////////////////////////////////////

#if defined(__MIPSEB__)
# define LOAD_F   lwl
# define LOAD_R   lwr
# define STORE_F  swl
# define STORE_R  swr
#elif defined(__MIPSEL__)
# define LOAD_F   lwr
# define LOAD_R   lwl
# define STORE_F  swr
# define STORE_R  swl
#else
#  error "MIPS, but neither __MIPSEB__, nor __MIPSEL__???"
#endif

.macro  TO_LE32 reg

#if defined(__MIPSEB__)
            .if ((\reg == var) || (\reg == tmp))
                .error "need \reg for endian swap!"
            .endif
            li      tmp,0x00ff00ff
            srl     var,\reg,8
            and     var,tmp
            and     \reg,tmp
            sll     \reg,8
            or      \reg,var
            srl     var,\reg,16
            sll     \reg,16
            or      \reg,var
#endif

.endm

.macro  FILLBYTES_8

            lbu     bb,0(src_ilen)
            addiu   src_ilen,1

.endm

.macro  FILLBYTES_32

            LOAD_F  bb,0(src_ilen)
            LOAD_R  bb,3(src_ilen)
            TO_LE32 bb
            addiu   src_ilen,4

.endm

.macro  FILLBITS_DONE

    .if (UCL_NRV_BB == 8)
            sll     bb,1
            addiu   bb,1        # the flag bit
            srl     var,bb,8    # var= most significant bit of bb
    .if (UCL_SMALL >= 1)
            jr      ra
    .endif
            sll     bb,24       # left-justify in register
    .else
            srl     var,bb,31   # var= most significant bit of bb
            sll     bb,1
    .if (UCL_SMALL >= 1)
            jr      ra
    .endif
            addiu   bb,1
    .endif

.endm

.macro  FILLBITS

    .if (UCL_NRV_BB == 8)
            FILLBYTES_8
    .else // (UCL_NRV_BB == 32)
            FILLBYTES_32
    .endif
            FILLBITS_DONE

.endm

.macro  ADDBITS

    .if (UCL_SMALL == 2)
            beq     bc,bb,1f    # detect flag bit [empty]
            srl     var,bb,31   # var= most significant bit of bb
            jr      ra
            sll     bb,1
    .else
    .if (UCL_SMALL == 1)
            bne     bc,bb,3f    # detect flag bit [empty]
            srl     var,bb,31   # var= most significant bit of bb
            C_GBIT
        3:
            sll     bb,1
     .else   // (UCL_SMALL == 0) full unroll
            srl     var,bb,31   # var= most significant bit of bb
            bne     bc,bb,2f    # detect flag bit [empty]
            sll     bb,1
    .endif
    .endif

.endm

.macro  GBIT    label

    .ifnb label
        \label:
    .endif
        0:
    .if ((UCL_SMALL == 2) && (UCL_NRV_BB == 8))
            bne     bc,bb,1f    # detect flag bit [empty]
            srl     var,bb,31   # var= most significant bit of bb
            FILLBYTES_8
            sll     bb,1
            addiu   bb,1        # the flag bit
            sll     bb,23       # left-justify in register
            srl     var,bb,31
        1:
            jr      ra
            sll     bb,1
    .else
    .if (UCL_SMALL != 1)
            ADDBITS
        1:
    .endif
            FILLBITS
    .endif
        2:

.endm

.macro  C_GBIT

        .if (WITHOUT_SUB == 1)
            t = gb_e
        .else
            t = 0f
        .endif
            bal     t         // gb_sub
.endm




;//////////////////////////////////////
;// getbit expand macro
;//////////////////////////////////////

.macro  GETBIT

    .if (UCL_SMALL == 2)
        C_GBIT
    .else
    .if (UCL_SMALL == 1)
        ADDBITS
    .else   // UCL_SMALL == 0
        GBIT
    .endif
    .endif

.endm


;//////////////////////////////////////
;// build config macro
;//////////////////////////////////////

.macro  build   type, option, label

.ifc "\option", "full"

    .ifnb label
            .globl \label
            \label:
    .endif
            \type   decomp_done
    .if (UCL_SMALL >= 1)
            GBIT
    .endif

.else

.ifc "\option", "sub_only"

    .ifnb label
            .global \label
            GBIT    \label
    .else
            GBIT
    .endif

.else

    .ifc "\option", "without_sub"
        .if (UCL_SMALL == 2)
            // B_LOOP falls through into the GBIT subroutine: the section
            // built with "sub_only" must directly follow this one
            PRINT ("[NOTE] \type without_sub: put the sub_only section right after it")
        .endif
        .if (UCL_SMALL >= 1)
            PRINT ("[WARNING] building \type with UCL_SMALL = 1 without subroutine")
            WITHOUT_SUB = 1
            \type   decomp_done
            WITHOUT_SUB = 0
        .else
            .error "cannot build \"without_sub\" if UCL_SMALL = 0"
        .endif
    .else
        .error "use \"full\", \"sub_only\" or \"without_sub\" for build"
    .endif

.endif
.endif

.endm


;//////////////////////////////////////
;// ucl memcpy / tail
;//////////////////////////////////////

.macro  B_LOOP ret

    .if (UCL_SMALL == 2)

            move    ra,pc

    .else
    .if (UCL_SMALL == 1)

            b       \ret
            nop

    .else   // UCL_SMALL == 0

            b       \ret + 4
            srl     var,bb,31   # var = most significant bit of bb

   .endif
   .endif

.endm

.macro  UCLMCPY ret

            local   wchk, pbcpy
            local   bcpy

.if DEBUG_NRV  //{ store the params to memcpy
    beq prov,hi_rov,0f
    sub at,dst,dst0
    sw  at,     2*4(prov)
    sb m_len,3+ 2*4(prov)
    neg at,m_off
    sw at,      3*4(prov)
    addiu prov,prov,4*4
0:
.endif  // DEBUG_NRV }
.if (UCL_FAST == 1)
            slti    var,m_off,4
            bnez    var,pbcpy
            subu    m_pos,dst,m_off
    wchk:
            slti    var,m_len,4
            bnez    var,pbcpy
            LOAD_F  var,0(m_pos)
            LOAD_R  var,3(m_pos)
            addiu   m_len,-4
            STORE_F var,0(dst)
            STORE_R var,3(dst)
            addiu   m_pos,4
            bnez    m_len,wchk
            addiu   dst,4
            b       \ret
    pbcpy:
            addu    tmp,dst,m_len
.else
            subu    m_pos,dst,m_off
            addu    tmp,dst,m_len
.endif
    bcpy:
            addiu   m_pos,1
            addiu   dst,1
            lbu     var,-1(m_pos)
            bne     tmp,dst,bcpy
            sb      var,-1(dst)

.endm


#endif  //_MR3K_STD_CONF_

/* vim:set ts=8 sw=8 et: */
