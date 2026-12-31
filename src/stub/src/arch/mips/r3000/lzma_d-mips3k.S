// In LZMA SDK 4.63 file lzma.txt (2008-12-30):
//      LZMA SDK is written and placed in the public domain by Igor Pavlov.
// The creative expression of this hand compilation into assembly language,
// including (but not limited to) code organization and register assignment,
// remains copyright by John F. Reiser and licensed under GNU Lesser General
// Public License (GNU LGPL).

// Hand compiled Copyright (c) John F. Reiser  (2007-06-18)
// from modified LzmaDecode.c.
// LZMA SDK 4.40 Copyright (c) Igor Pavlov (2006-05-01)
//
// This file is licensed under either of these two licenses:
//   1) GNU Lesser General Public License (GNU LGPL)
//   2) Common Public License (CPL)
// See files LGPL.txt and CPL.html for the text of the licenses.
//
// Modified 2024-2026 by Jens Medoch: register assignment for mips r3000, see "920".

kLzmaStreamWasFinishedId= (-1)

kNumTopBits= 24
kTopValue= 1<<kNumTopBits

kNumBitModelTotalBits= 11
kBitModelTotal= (1 << kNumBitModelTotalBits)
kNumMoveBits= 5

kNumPosBitsMax= 4
kNumPosStatesMax= (1 << kNumPosBitsMax)

kLenNumLowBits= 3
kLenNumLowSymbols= (1 << kLenNumLowBits)
kLenNumMidBits= 3
kLenNumMidSymbols= (1 << kLenNumMidBits)
kLenNumHighBits= 8
kLenNumHighSymbols= (1 << kLenNumHighBits)

LenChoice= 0
LenChoice2= (LenChoice + 1)
LenLow= (LenChoice2 + 1)
LenMid= (LenLow + (kNumPosStatesMax << kLenNumLowBits))
LenHigh= (LenMid + (kNumPosStatesMax << kLenNumMidBits))
kNumLenProbs= (LenHigh + kLenNumHighSymbols)

kNumStates= 12
kNumLitStates= 7

kStartPosModelIndex= 4
kEndPosModelIndex= 14
kNumFullDistances= (1 << (kEndPosModelIndex >> 1))

kNumPosSlotBits= 6
kNumLenToPosStates= 4

kNumAlignBits= 4
kAlignTableSize= (1 << kNumAlignBits)

kMatchMinLen= 2

IsMatch= 0
IsRep= (IsMatch + (kNumStates << kNumPosBitsMax))
IsRepG0= (IsRep + kNumStates)
IsRepG1= (IsRepG0 + kNumStates)
IsRepG2= (IsRepG1 + kNumStates)
IsRep0Long= (IsRepG2 + kNumStates)
PosSlot= (IsRep0Long + (kNumStates << kNumPosBitsMax))
SpecPos= (PosSlot + (kNumLenToPosStates << kNumPosSlotBits))
Align= (SpecPos + kNumFullDistances - kEndPosModelIndex)
LenCoder= (Align + kAlignTableSize)
RepLenCoder= (LenCoder + kNumLenProbs)
Literal= (RepLenCoder + kNumLenProbs)

LZMA_BASE_SIZE= Literal  // 1846
LZMA_LIT_SIZE =  768

#ifndef DEBUG  /*{*/
#define DEBUG 0
#endif  /*}*/

#define zero    $0
#define at      $1
#define v0      $2
#define v1      $3
#define a0      $4
#define a1      $5
#define a2      $6
#define a3      $7
#define t0      $8
#define t1      $9
#define t2      $10
#define t3      $11
#define t4      $12
#define t5      $13
#define t6      $14
#define t7      $15
#define s0      $16
#define s1      $17
#define s2      $18
#define s3      $19
#define s4      $20
#define s5      $21
#define s6      $22
#define s7      $23
#define t8      $24
#define t9      $25
#define jp      $25
#define k0      $26
#define k1      $27
#define gp      $28
#define sp      $29
#define fp      $30
#define s8      $30
#define ra      $31

#define mo      mi  /* mask out,  mask in */
#define symbol  mi
#define offset  len  /* forward to only use */

/* Registers $5..$14 match up with incoming arguments. */
#define starp   $2  /* v0 */
#define bound   $3  /* v1 */
#define mi      $4  /* a0 */
#define inPtr   $5  /* a1 */
#define inLim   $6  /* a2 */
#define p_in    $7  /* a3 */

#define outBuf  $8  /* t0 */
#define outLim  $9  /* t1 */
#define outPtr  $10  /* t2 */
#define lc      $11  /* t3 */
#define litPosMask    $12  /* t4 */
#define posStateMask  $13  /* t5 */
#define posState      $14  /* t6 */

#if 0

#define state   $15  /* t7 */

#define Range   $16  /* s0 */
#define Code    $17  /* s1 */
#define len     $18  /* s2 */
#define prob    $19  /* s3 */
#define rep0    $20  /* s4 */
#define rep1    $21  /* s5 */
#define rep2    $22  /* s6 */
//#define Floor $23  /* s7 */
#define rep3    $23  /* s7 */

#define bit     $24  /* t8 */
#define i       $25  /* t9 */
/*              $26     k0  kernel reserved */
/*              $27     k1  kernel reserved */
#define p       $28  /* gp */
/*              $29     sp  builtin stack pointer */
#define tmpGB   $30  /* fp */
/*              $31     ra  builtin return address register */

#elif 1 // 920

#define state   $17  /* s1 */

#define Range   $28  /* gp */
#define Code    $21  /* s5 */
#define len     $22  /* s6 */
#define prob    $25  /* t9 */
#define rep0    $24  /* t8 */
#define rep1    $18  /* s2 */
#define rep2    $30  /* fp */
#define rep3    $19  /* s3 */

#define bit     $16  /* s0 */
#define i       $20  /* s4 */
#define p       $15  /* t7 */
#define tmpGB   $23  /* s7 */

#else

#endif
#define prevB         bit
#define distance      bit  /* exclusive */
#define numDirectBits bit  /* exclusive */
#define hibit         bit  /* exclusive */
#define r_nowPos      i
#define matchB        i    /* exclusive */
#define probLen       i    /* exclusive */
#define probLit       i    /* exclusive */
#define posSlot   posState  /* exclusive */

        .set noat  # all register use is explicit
        .set noreorder  # all delay slots are explicit and indented

.macro  bltiu reg,imm,dst
        sltiu at,\reg,\imm
        bnez at,\dst
.endm
.macro  bgeiu reg,imm,dst
        sltiu at,\reg,\imm
        beqz at,\dst
.endm
.macro bltu reg1,reg2,dst
        sltu at,\reg1,\reg2
        bnez at,\dst
.endm
.macro bgeu reg1,reg2,dst
        sltu at,\reg1,\reg2
        beqz at,\dst
.endm
.macro bgtu reg1,reg2,dst
        sltu at,\reg2,\reg1
        bnez at,\dst
.endm

frame=  60
inSizeProcessed= frame-56
outSizeProcessed=frame-52
inStream=        frame-48
outStream=       frame-44
save_s0=         frame-40
save_s1=         frame-36
save_s2=         frame-32
save_s3=         frame-28
save_s4=         frame-24
save_s5=         frame-20
save_s6=         frame-16
save_s7=         frame-12
save_gp=         frame- 8
save_fp=         frame- 4
save_ra=         frame-frame

  #define  PARAMETER_STYLE 3
#if !defined(PARAMETER_STYLE)  /*{*/
  #define  PARAMETER_STYLE 1
//  Possible choices:
//      1  /* 1348 bytes [- 0];  1-byte encoding of pb,lp,lc  [default] */
//      2  /* 1332 bytes [-16];  2-byte encoding requires no division */
//      3  /* 1316 bytes [-32];  separate bytes beginning at -4+ probs */
#endif  /*}*/
#define vs      $4
#define nProbs  $14

/*
        .section .textLzmaDecode,"ax",@progbits
        .align  2
        .globl  LzmaDecode
        .ent    LzmaDecode
        .type   LzmaDecode, @function
LzmaDecode:
*/
/*
        lw  $8,0x10(sp)
        lw  $9,0x14(sp)
        lw $10,0x18(sp)
LzmaDecode_eABI:  # all parameters passed in registers
        LzmaDecode_eABI($4=vs, $5=inStream, $6=inSize, $7= &inSizeProcessed,
                $8= outStream, $9= outSize, $10= &outSizeProcessed)
*/

#if 3==PARAMETER_STYLE  /*{*/
vs_probs= 4
vs_ps= 2
vs_lp= 1
vs_lc= 0
        li at,~0
        lbu $3,vs_ps(vs);       lbu $2,vs_lp(vs)
        sll posStateMask,at,$3; sll litPosMask,at,$2  # $2 is live
        not posStateMask;       not litPosMask
        lbu lc,vs_lc(vs)
        li at,LZMA_LIT_SIZE; addu $3,$2,lc  # lp + lc
        sll   nProbs,at,$3
        addiu nProbs,LZMA_BASE_SIZE
#endif  /*}*/

LzmaDecode_UPX:
/* LzmaDecode_UPX($4=vs, $5=inStream, $6=inSize, $7= &inSizeProcessed,
        $8=outStream, $9=outSize, $10=&outSizeProcessed,
        $11=lc, $12=litPosMask, $13=posStateMask, $14=nProbs)
   Save several instructions by entering at LzmaDecode_UPX
   if $11..$14 can be set via 'li' etc.
*/
        addiu sp,-frame
        sw s0,save_s0(sp)
        sw s1,save_s1(sp)
        sw s2,save_s2(sp)
        sw s3,save_s3(sp)
        sw s4,save_s4(sp)
        sw s5,save_s5(sp)
        sw s6,save_s6(sp)
        sw s7,save_s7(sp)
        sw gp,save_gp(sp)
        sw fp,save_fp(sp)
        sw ra,save_ra(sp)

#if 3==PARAMETER_STYLE  /*{*/
        addiu p,vs,vs_probs  # &Probs
#undef vs
#else  /*}{*/
        move p,a0
#endif  /*}*/

// We always set inSizeProcessed, outSizeProcessed (even for failure),
// so no need to zero them now.
        /*sw $0,($7);*/  sw $7,  inSizeProcessed(sp)
        /*sw $0,($10);*/ sw $10,outSizeProcessed(sp)
        sw inPtr,inStream(sp)
        addu inLim,inPtr
        sw outBuf,outStream(sp)
        addu outLim,outBuf
        move outPtr,outBuf

#if 1==PARAMETER_STYLE  /*{ [0]: pb*45 + lp*9 + lc */
        lbu $11,0(inPtr); addiu inPtr,1
        bal divu_r11_at
          li at,45
        move posStateMask,$12  # pb

        bal divu_r11_at
          li at, 9
        // litPosMask= $12; lc= $11;
#endif  /*}*/

#if 2==PARAMETER_STYLE  /*{ [0]= ((lc + lp)<<3) | pb;  [1]= (lp<<4) | lc */
        lbu $13,0(inPtr)
        lbu $11,1(inPtr)
          addiu inPtr,2
        andi posStateMask,7
        srl litPosMask,$11,4
        andi lc,0xf
#endif  /*}*/

#if 1==PARAMETER_STYLE | PSTYLE2  /*{*/
        li at,LZMA_LIT_SIZE
                  addu  nProbs,litPosMask,lc  # lp + lc
        sll   nProbs,at,nProbs
        li at,~0
        addiu nProbs,LZMA_BASE_SIZE
        sll posStateMask,at,posStateMask
        sll litPosMask,  at,litPosMask
        not posStateMask
        not litPosMask
#endif  /*}*/

        li at,((kBitModelTotal>>1)<<16)|(kBitModelTotal>>1)
        move $2,p
        addiu nProbs,-2
L10:
        sw at,($2); addiu $2,2*2  # two ushorts
        bgtz nProbs,L10
          addiu nProbs,-2
#undef nProbs

        addiu rep0,inPtr,5  # sentinel
L20:
        bal rcInit2
          li prevB,0  # hoisted to save space
        bne rep0,inPtr,L20
          li state,0  # hoisted to save space

//      li Floor,kTopValue
        li Range,~0
        li rep0,1
        li rep1,1
        li rep2,1
//      sw rep0,rep3(sp)
        li rep3,1

L200:  # main loop
        subu r_nowPos,outPtr,outBuf  # nowPos
        and posState,r_nowPos,posStateMask
        sll at,state,kNumPosBitsMax
        addu mi,at,posState
        bal rcGetBit_mi0
          addiu p_in,p,IsMatch<<1
        bnez mo,L270
          li at,8

        subu at,lc
        srlv $2,prevB,at  # last read of prevB
          and at,r_nowPos,litPosMask  # last read of r_nowPos
        sllv at,at,lc
          li symbol,1
        addu $2,at
        sll  at,$2,1    # at= $2 *2
        addiu prob,p,LZMA_BASE_SIZE<<1
        addu at,$2      # at= $2 *3
        sll $2,at,1+ 8  # $2= $2 *768 *2;  768==LZMA_LIT_SIZE
        bltiu state,kNumLitStates,L240
          addu prob,$2

        subu at,outPtr,rep0
        lbu matchB,(at)
L210:  # symbol === mi === mo
        addiu p_in,prob,0x100<<1  # FORWARDED
        sll matchB,1
        andi bit,matchB,0x100
        sll at,bit,1
        bal rcGetBit_mi
          addu p_in,at

//          if (0==(1& symbol)) {
//            if (bit != 0) break;
//          }
//          else
//          {
//            if (bit == 0) break;
//          }
        andi at,symbol,1
        sll at,8  # position 0x100 as in 'bit'
        bne at,bit,L243  # break

          bltiu symbol,0x100,4+ L210
            addiu p_in,prob,0x100<<1  # HOISTED
//      b L245
//        nop
        b 4+ L245  # HOISTED
          sb symbol,(outPtr)
L240:  # symbol === mi === mo
        bal rcGetBit_mi
          move p_in,prob
L243:
        bltiu symbol,0x100,L240
          nop
L245:
        sb symbol,(outPtr); addiu outPtr,1
        addiu prevB,symbol,-0x100
        bltiu state,4,L249
          move at,state
        li $2,3<<1
        slti at,state,10
        srlv at,$2,at
L249:
        b L520
          subu state,at  # state -= {state, 3, 6}
L270:
        bal rcGetBit_state
          addiu p_in,p,IsRep<<1
        bnez mo,L290
          slti at,state,kNumLitStates
//      sw rep2,rep3(sp)
        move rep3,rep2
        move rep2,rep1
        move rep1,rep0
        addi at,-1
        andi state,at,3
        b L350
          addiu prob,p,LenCoder<<1
L290:
        bal rcGetBit_state
          addiu p_in,p,IsRepG0<<1
        bnez mo,L300
          sll at,state,kNumPosBitsMax
        addu mi,at,posState
        bal rcGetBit_mi0
          addiu p_in,p,IsRep0Long<<1
        bnez mo,L340
        bltiu state,kNumLitStates,L297
          li state,9
        li state,11
L297:
        beq outBuf,outPtr,lzmaDataError
          subu at,outPtr,rep0
        addiu outPtr,1  # early ADD saves a NOP
        lbu prevB,(at)
        b L520
          sb prevB,-1(outPtr)
L300:
        bal rcGetBit_state
          addiu p_in,p,IsRepG1<<1
        beqz mo,L330
          move distance,rep1  # fallthrough does not care
L310:
        bal rcGetBit_state
          addiu p_in,p,IsRepG2<<1
        beqz mo,L325
          move distance,rep2  # fallthrough does not care
L320:
//      lw distance,rep3(sp)
//        sw rep2,rep3(sp)
        move distance,rep3
        move rep3,rep2
L325:
        move rep2,rep1
L330:
        move rep1,rep0
        move rep0,distance
L340:
        bltiu state,kNumLitStates,L345
          li state,8
        li state,11
L345:
        addiu prob,p,RepLenCoder<<1
L350:
        bal rcGetBit_0  # 0==LenChoice
          move p_in,prob
        bnez mo,L360
          sll at,posState,1+ kLenNumLowBits
        addiu at,LenLow<<1
        addu probLen,at,prob
        li offset,0
        b L390
          li hibit,1<<kLenNumLowBits
L360:
        bal rcGetBit_0
          addiu p_in,prob,LenChoice2<<1
        bnez mo,L370
          sll at,posState,1+ kLenNumMidBits
        addiu at,LenMid<<1
        addu probLen,at,prob
        li offset,kLenNumLowSymbols
        b L390
          li hibit,1<<kLenNumMidBits
L370:
        addiu probLen,prob,LenHigh<<1
        li offset,kLenNumLowSymbols + kLenNumMidSymbols
        li hibit,1<<kLenNumHighBits
L390:
        li mi,1
1:  # RangeDecoderBitTreeDecode
        bal rcGetBit_mi
          move p_in,probLen
        subu at,mo,hibit
        bltz at,1b
          nop
        addu len,at,offset  # len === offset
L395:
        bgeiu state,4,L500
          li hibit,1<<kNumPosSlotBits
L400:
        addiu state,kNumLitStates
        bltiu len,kNumLenToPosStates,0f
          sll at,                   len,   1+ kNumPosSlotBits
        li    at,(kNumLenToPosStates -1)<<(1+ kNumPosSlotBits)
0:
        addiu at,PosSlot<<1
          li mi,1
        addu probLit,p,at
1:  # RangeDecoderBitTreeDecode
        bal rcGetBit_mi
          move p_in,probLit
        subu posSlot,mo,hibit
        bltz posSlot,1b
          bltiu posSlot,kStartPosModelIndex,L460
L405:
            srl at,posSlot,1
        addiu numDirectBits,at,-1
        andi $2,posSlot,1
        bgeiu posSlot,kEndPosModelIndex,L410  # DESTROYS at
          ori rep0,$2,2
L407:
        sll rep0,numDirectBits
        subu at,rep0,posSlot
        addiu at,SpecPos -1
        sll at,1
        b L438
          addu prob,at,p
L410:
        addiu numDirectBits,-kNumAlignBits
L420:
        bal rcNormalize
          sll rep0,1
        srl Range,1
        bltu Code,Range,L430
          addiu numDirectBits,-1
        subu Code,Range
        ori rep0,1
L430:
        bnez numDirectBits,L420
          addiu prob,p,Align<<1  # loop continue does not care
        sll rep0,kNumAlignBits
        li numDirectBits,kNumAlignBits
L438:
        li i,1
        li mi,1
L440:
        bal rcGetBit_mi
          move p_in,prob
        andi at,mo,1
        beqz at,L445
          addiu numDirectBits,-1
        or rep0,i
L445:
        bnez numDirectBits,L440
          sll i,1
        b 4+ L465
          addiu rep0,1  # HOISTED
L450:
L460:
        move rep0,posSlot
L465:
        addiu rep0,1  # FORWARDED
        bnez rep0,4+ L470
          subu at,outPtr,outBuf  # nowPos  HOISTED
        b L530
          li len,kLzmaStreamWasFinishedId
L470:
L500:
        subu at,outPtr,outBuf  # nowPos  FORWARDED
        bgtu rep0,at,lzmaDataError
          addiu len,kMatchMinLen
L510:
        subu at,outPtr,rep0  # FORWARDED
        lbu prevB,(at)
        addiu len,-1
        sb prevB,(outPtr)
        beqz len,L520
          addiu outPtr,1
        bne outPtr,outLim,4+ L510
          subu at,outPtr,rep0  # HOISTED
L520:
        bne outPtr,outLim,L200
          nop
L530:
//      bal rcNormalize
//        nop
        bal 4+ rcNormalize
          srl at,Range,kNumTopBits  # HOISTED
        li $2,0  # success
lzmaExit:
        lw at,inStream(sp)
        lw $3,inSizeProcessed(sp)
        subu at,inPtr,at
        sw at,($3)
        lw at,outStream(sp)
        lw $3,outSizeProcessed(sp)
        subu at,outPtr,at
        sw at,($3)

        lw s0,save_s0(sp)
        lw s1,save_s1(sp)
        lw s2,save_s2(sp)
        lw s3,save_s3(sp)
        lw s4,save_s4(sp)
        lw s5,save_s5(sp)
        lw s6,save_s6(sp)
        lw s7,save_s7(sp)
        lw ra,save_ra(sp)
        lw fp,save_fp(sp)
        lw gp,save_gp(sp)
        jr ra
          addiu sp,frame
lzmaDataError:
        b lzmaExit
          li $2,1  # failure

rcNormalize:
//      sltu at,Range,Floor
//      beqz at,in_range  # Range >= kTopValue
//        nop
        srl at,Range,kNumTopBits
        bnez at,in_range  # Range >= kTopValue
          move at,zero
        sll Range,8
rcInit2:
        beq inLim,inPtr,lzmaDataError
          sll Code,8
        lbu at,(inPtr); addiu inPtr,1
in_range:  # at= 0 if already in range, else byte of input
        jr ra
          or Code,at

rcGetBit_state:  # rcGetBit(0, state + p_in)
        move mi,state
rcGetBit_mi0:  # rcGetBit(0, mi + p_in)
        sll at,mi,1
        addu p_in,at
rcGetBit_0:  # rcGetBit(0, p_in)
        li mi,0
rcGetBit_mi:  # rcGetBit(mi, mi + p_in)
        sll at,mi,1
        addu p_in,at
rcGetBit:  # mo= $4= (*)($4=mi, $7=p_in); clobbers $1,$2,$3,tmpGB
//      sltu at,Range,Floor
//      beqz at,1f  # Range >= kTopValue
        srl at,Range,kNumTopBits
        bnez at,1f  # Range >= kTopValue
          lhu starp,(p_in)
        sll Range,8
        beq inLim,inPtr,lzmaDataError
          sll Code,8
        lbu at,(inPtr); addiu inPtr,1
          or Code,at
1:
        srl at,Range,kNumBitModelTotalBits
        multu at,starp
          li at,kBitModelTotal
          sll mi,1
#define y0 tmpGB
          subu y0,at,starp  # kBitModelTotal - *p_in
        mflo bound  # *p_in * (Range >>kNumBitModelTotalBits)
        bgeu Code,bound,rcGetBit1
          srl at,y0,kNumMoveBits  # (kBitModelTotal - *p_in)>>kNumMoveBits
#undef y0

rcGetBit0:
        move Range,bound
#if DEBUG  /*{*/
      b rcTail
#endif  /*}*/
        addu at,starp,at
        jr ra
          sh at,(p_in)
rcGetBit1:
        subu Code,bound  # if CPU has Carry: combine with "bgeu Code,bound,..."
        ori mi,1  # addiu; if CPU has Carry: combine with "sll mi,1"
        srl at,starp,kNumMoveBits
        subu Range,bound
        subu at,starp,at
#if DEBUG  /*{*/
    rcTail: .globl rcTail
#endif  /*}*/
        jr ra
          sh at,(p_in)

#if 1==PARAMETER_STYLE  /*{*/
divu_r11_at:  # In: $11= dividend; $at= divisor; Out: $12= quo; $11= rem;
        li $12,-1
0:
        subu $11,$11,at
        bgez $11,0b
          addiu $12,1
        j ra
          addu $11,$11,at
#endif  /*}*/
/*
        .set    macro
        .set    reorder
        .end    LzmaDecode
*/
