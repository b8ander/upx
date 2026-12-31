/*
;  nrv2e_d.ash -- NRV2E decompressor in Mips R3000 assembly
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
; On entry$: (regs are defined)
;   src compressed data pointer
;   dst store uncompressed data pointer
*/

.macro  nrv2e done

            local   n2e_1, n2e_2, n2e_3, n2e_4
            local   n2e_5, n2e_6, n2e_7, n2e_ret

            init    n2e_ret
n2e_1:
            GETBIT
n2e_ret:
            li      m_off,1
            beqz    var,n2e_2
            lbu     var,0(src_ilen)
            addiu   dst,1
            addiu   src_ilen,1
            b       n2e_1
            sb      var,-1(dst)
n2e_2:
            GETBIT
            sll     m_off,1
        .if (UCL_SMALL == 2)
            GETBIT
            addu    m_off,var
        .else
            addu    m_off,var
            GETBIT
        .endif
            bnez    var,n2e_3
            addiu   var,m_off,-2
        .if (UCL_SMALL == 2)
            GETBIT
            addu    m_off,var
        .else
            addu    m_off,var
            GETBIT
        .endif
            b       n2e_2
            addu    m_off,var
n2e_3:
            beqz    var,n2e_4
            addiu   m_off,-3
            lbu     var,0(src_ilen)
            sll     m_off,8
            addu    m_off,var
            addiu   var,m_off,1
            beqz    var,\done
            addiu   src_ilen,1
            srl     m_off,1
            addiu   m_off,1
            b       n2e_5
            move    last_m_off,m_off
n2e_4:
            GETBIT
            move    m_off,last_m_off
n2e_5:
        .if (UCL_SMALL == 2)
            GETBIT
            andi    m_len,var,0x0001
        .else
            andi    m_len,var,0x0001
            GETBIT
        .endif
            bnez    m_len,n2e_7
            addiu   m_len,var,3-5
        .if (UCL_SMALL == 2)
            GETBIT                  // delay slot does't need nop here
            move    m_len,var           // m_len as tmp storage
            beqz    m_len,1f            // check prev content of var
            li      m_len,1 << 1        // m_len = 2 / skip later sll m_len
            b       n2e_7
            move    m_len,var
        .else
            beqz    var,n2e_6
            li      m_len,1
            GETBIT
            b       n2e_7
            move    m_len,var
        .endif
n2e_6:
            GETBIT
            sll     m_len,1
1:
        .if (UCL_SMALL == 2)
            GETBIT
            addu    m_len,var
        .else
            addu    m_len,var
            GETBIT
        .endif
            beqz    var,n2e_6
n2e_7:
            sltiu   var,m_off,0x0501
            addiu   m_len,5
            subu    m_len,var
            UCLMCPY n2e_1
            B_LOOP  n2e_1

.endm
