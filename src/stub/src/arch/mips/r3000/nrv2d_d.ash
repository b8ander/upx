/*
;  nrv2d_d.ash -- NRV2D decompressor in Mips R3000 assembly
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


/*
; ------------- DECOMPRESSION -------------
; On entry: (regs are defined)
;   src compressed data pointer
;   dst store uncompressed data pointer
*/

.macro  nrv2d done

            local   n2d_1, n2d_2, n2d_3, n2d_4
            local   n2d_5, n2d_6, n2d_7, n2d_ret

            init    n2d_ret
n2d_1:
            GETBIT
n2d_ret:
            li      m_off,1
            beqz    var,n2d_2
            lbu     var,0(src_ilen)
            addiu   dst,1
            addiu   src_ilen,1
            b       n2d_1
            sb      var,-1(dst)
n2d_2:
            GETBIT
            sll     m_off,1
        .if (UCL_SMALL == 2)
            GETBIT
            addu    m_off,var
        .else
            addu    m_off,var
            GETBIT
        .endif
            bnez    var,n2d_3
            addiu   var,m_off,-2
        .if (UCL_SMALL == 2)
            GETBIT
            addu    m_off,var,m_off
        .else
            addu    m_off,var,m_off
            GETBIT
        .endif
            b       n2d_2
            addu    m_off,var
n2d_3:
            beqz    var,n2d_4
            addiu   m_off,-3
            lbu     var,0(src_ilen)
            sll     m_off,8
            addu    m_off,var
            addiu   var,m_off,1
            beqz    var,\done
            addiu   src_ilen,1
            srl     m_off,1
            addiu   m_off,1
            b       n2d_5
            move    last_m_off,m_off
n2d_4:
            GETBIT
            move    m_off,last_m_off
n2d_5:
        .if (UCL_SMALL == 2)
            GETBIT
            andi    m_len,var,0x0001
        .else
            andi    m_len,var,0x0001
            GETBIT
        .endif
            sll     m_len,1
            addu    m_len,var
            bnez    m_len,n2d_7
            addiu   m_len,2-4
            li      m_len,1
n2d_6:
            GETBIT
            sll     m_len,1
        .if (UCL_SMALL == 2)
            GETBIT
            addu    m_len,var
        .else
            addu    m_len,var
            GETBIT
        .endif
            beqz    var,n2d_6
n2d_7:
            sltiu   var,m_off,0x0501
            addiu   m_len,4
            subu    m_len,var
            UCLMCPY n2d_1
            B_LOOP  n2d_1

.endm
