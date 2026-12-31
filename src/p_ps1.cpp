/* p_ps1.cpp --

   This file is part of the UPX executable compressor.

   Copyright (C) Markus Franz Xaver Johannes Oberhumer
   Copyright (C) Laszlo Molnar
   Copyright (C) Jens Medoch
   All Rights Reserved.

   UPX and the UCL library are free software; you can redistribute them
   and/or modify them under the terms of the GNU General Public License as
   published by the Free Software Foundation; either version 2 of
   the License, or (at your option) any later version.

   This program is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this program; see the file COPYING.
   If not, write to the Free Software Foundation, Inc.,
   59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.

   Markus F.X.J. Oberhumer              Laszlo Molnar
   <markus@oberhumer.com>               <ezerotven+github@gmail.com>

   Jens Medoch
   <375371103+b8ander@users.noreply.github.com>
 */

#include "conf.h"
#include "file.h"
#include "filter.h"
#include "packer.h"
#include "p_ps1.h"
#define WANT_EHDR_ENUM 1
#include "p_elf_enum.h"
#include "linker.h"
#include "compress/compress.h"

static const CLANG_FORMAT_DUMMY_STATEMENT
#include "stub/mipsel.r3000-ps1.h"

#define CD_SEC 2048
#define PS_HDR_SIZE CD_SEC
#define PS_RAM_SIZE ram_size
#define PS_MIN_SIZE (PS_HDR_SIZE * 3)
#define PS_MAX_SIZE ((PS_RAM_SIZE * 95) / 100)
#define PS_STACK_SIZE (PS_RAM_SIZE / 256)

#define SZ_EL(st, m) (sizeof(((st *) nullptr)->m))
#define OS_OF(st, m) ((unsigned) offsetof(st, m))

#define SZ_IH_BKUP (sizeof(ps1_exe_hb_t))
#define EL_IH_BKUP (SZ_EL(ps1_exe_hb_t,ih_bkup[0]))
#define HD_CODE_OFS (sizeof(ps1_exe_t) + sz_cbh)

#define K0_BS (0x80000000)
#define K1_BS (0xa0000000)
#define GET_E_BS(epc) ((epc) &0xff000000)
#define EXE_BS GET_E_BS(ih.epc)
#define FIX_HDR_OFS (0u-(EXE_BS + (PS_HDR_SIZE - HD_CODE_OFS)))


#if 0
// lui / addiu
#define MIPS_HI(a) (((a) >> 16) + (((a) &0x8000) >> 15))
#define MIPS_LO(a) ((a) &0xffff)
#define MIPS_PC16(a) ((a) >> 2)
#define MIPS_PC26(a) (((a) &0x0fffffff) >> 2)
#endif

/*************************************************************************
// ps1 exe looks like this:
// 1. <header>  2048 bytes
// 2. <body>    plain binary
//
// header:  contains the ps1_exe_t structure 188 bytes at offset zero
//          rest is filled with zeros to reach the required
//          cd mode 2 data sector size of 2048 bytes
// body:    contains the binary data / code of the executable
//          reqiures: executable code must be aligned to 4
//                    must be aligned to 2048 to run from a CD
//          optional: not aligned to 2048 (for console run only)
**************************************************************************/

PackPs1::PackPs1(InputFile *f)
    : super(f), isCon(!opt->ps1_exe.boot_only), is32Bit(!opt->ps1_exe.do_8bit) {
    bele = &N_BELE_RTP::le_policy;

    COMPILE_TIME_ASSERT(sizeof(ps1_exe_t) == 134)
    COMPILE_TIME_ASSERT(sizeof(ps1_exe_hb_t) == 40)
    COMPILE_TIME_ASSERT(sizeof(ps1_exe_chb_t) == 4)
    COMPILE_TIME_ASSERT_ALIGNED1(ps1_exe_t)
    COMPILE_TIME_ASSERT_ALIGNED1(ps1_exe_hb_t)
    COMPILE_TIME_ASSERT_ALIGNED1(ps1_exe_chb_t)

    COMPILE_TIME_ASSERT(PS_HDR_SIZE > sizeof(ps1_exe_t))
    COMPILE_TIME_ASSERT(SZ_IH_BKUP == 40)

    fdata_size = file_size - PS_HDR_SIZE;
    ram_size = !opt->ps1_exe.do_8mib ? 0x200000 : 0x800000;
}

const int *PackPs1::getCompressionMethods(int method, int level) const {
    if (is32Bit)
        return Packer::getDefaultCompressionMethods_le32(method, level);
    else
        return Packer::getDefaultCompressionMethods_8(method, level);
}

const int *PackPs1::getFilters() const { return nullptr; }

Linker *PackPs1::newLinker() const { return new ElfLinkerMipsLE; }

/*************************************************************************
// util
//   readFileHeader() reads ih and checks for illegal values
//   checkFileHeader() checks ih for legal but unsupported values
**************************************************************************/

int PackPs1::readFileHeader() {
    fi->seek(0, SEEK_SET);
    fi->readx(&ih, sizeof(ih));
    if (memcmp(&ih.id[0], "PS-X EXE", 8) != 0 && memcmp(&ih.id[0], "EXE X-SP", 8) != 0)
        return 0;
    if (ih.text != 0 || ih.data != 0)
        return 0;
    return UPX_F_PS1_EXE;
}

bool PackPs1::readBkupHeader() {
    byte buf[sizeof(hb)];

    if (ph.version < 14)
        return readBkupHeaderV13();
    fi->seek(sizeof(ps1_exe_t), SEEK_SET);
    fi->readx(buf, sizeof(hb));
    if (!getBkupHeader(buf, (byte *) &hb))
        return false;
    else
        return true;
}

// format 13 (UPX up to 5.x): ps1_exe_t was 136 bytes, followed by either the
// uncompressed backup + adler32 or the NRV2E compressed backup with id '1'
bool PackPs1::readBkupHeaderV13() {
    struct alignas(1) chb13_t {
        byte id;
        byte len;
        LE16 ih_csum;
        byte ih_bkup;
    };
    COMPILE_TIME_ASSERT(sizeof(chb13_t) == 5)
    const unsigned hdr13 = 136;
    byte buf[SZ_IH_BKUP + 4];
    LE32 csum;

    fi->seek(hdr13 + 8, SEEK_SET);
    fi->readx(buf, sizeof(buf));
    memcpy(&csum, buf + SZ_IH_BKUP, 4);
    if (csum == upx_adler32(buf, SZ_IH_BKUP)) {
        memcpy(&hb, buf, SZ_IH_BKUP);
        return true;
    }
    fi->seek(hdr13, SEEK_SET);
    fi->readx(buf, sizeof(buf));
    const chb13_t *src = (const chb13_t *) buf;
    if (src->id != '1' || src->len >= SZ_IH_BKUP)
        return false;
    MemBuffer unc(MemBuffer::getSizeForDecompression(SZ_IH_BKUP));
    unsigned sz = SZ_IH_BKUP;
    int r = upx_decompress(&src->ih_bkup, src->len, unc, &sz, M_NRV2E_8, nullptr);
    if (r == UPX_E_OUT_OF_MEMORY)
        throwOutOfMemoryException();
    if (r != UPX_E_OK || sz != SZ_IH_BKUP)
        throwInternalError("header decompression failed");
    const unsigned ad = upx_adler32(unc, SZ_IH_BKUP);
    const unsigned ch = src->ih_csum;
    if (ad != (((((ad) &0xffff) ^ ch) << 16) | (((ad) >> 16) ^ ch)))
        throwInternalError("backup header damaged");
    memcpy(&hb, unc, SZ_IH_BKUP);
    return true;
}

#if (0) && !(WITH_ZLIB)
#define CNT_CHK_0 ,c = 1
#else
#define CNT_CHK_0
#endif

#define CPR_AD16(a) (((a) >> 16) ^ ((a) &0xffff))
#define CPR_AD8(a) (((CPR_AD16(a)) >> 8) ^ ((CPR_AD16(a)) &0xff))

#define BK_ID_DEFLATE '2'
#define BK_ID_NRV '1'

void PackPs1::putBkupHeader(byte *dst, unsigned *len, OutputFile *fo) {

    if (dst && len && fo) {
        // fixme size for zlib compression?
        unsigned int sz_chb = MemBuffer::getSizeForCompression(SZ_IH_BKUP);
        MemBuffer cpr_hb(sz_chb);
        MemBuffer dec_hb(SZ_IH_BKUP);

        cpr_hb.clear(); // the alignment gap after the compressed backup is written too
        dec_hb.clear();
        const ps1_exe_hb_t *p_ih = (const ps1_exe_hb_t *) &ih.epc;
        const ps1_exe_hb_t *p_oh = (const ps1_exe_hb_t *) &oh.epc;

        ps1_exe_hb_t *p_dh = (ps1_exe_hb_t *) dec_hb.getVoidPtr();
        ps1_exe_chb_t *p_ch = (ps1_exe_chb_t *) cpr_hb.getVoidPtr();

#if 1
        /* save only diff of orig and new header */
        for (int i = (SZ_IH_BKUP / EL_IH_BKUP) - 1 CNT_CHK_0; i >= 0; i--)
            p_dh->ih_bkup[i] = p_ih->ih_bkup[i] ^ p_oh->ih_bkup[i];
#endif
        int r = UPX_E_ERROR;
#if (WITH_ZLIB)
        p_ch->id = BK_ID_DEFLATE;
        upx_compress_result_t cresult_buffer;
        cresult_buffer.reset();
        r = upx_zlib_compress(dec_hb, SZ_IH_BKUP, &p_ch->ih_bkup, &sz_chb, nullptr, M_DEFLATE, 10,
                              nullptr, &cresult_buffer);
#else
        p_ch->id = BK_ID_NRV;
        r = upx_compress(dec_hb, SZ_IH_BKUP, &p_ch->ih_bkup, &sz_chb, nullptr, M_NRV2E_8, 10, nullptr,
                         nullptr);
#endif
        if (r != UPX_E_OK || sz_chb >= SZ_IH_BKUP)
            throwInternalError("header compression failed");

        p_ch->len = sz_chb;
        p_ch->ih_csum = CPR_AD8(upx_adler32(p_ih, SZ_IH_BKUP));
        sz_chb += OS_OF(ps1_exe_chb_t, ih_bkup);
        *len = sz_chb + ALIGN_UP_GAP(usizeof(ps1_exe_t) + sz_chb, 4u);
        assert(*len <= sizeof(hb));
        memcpy(dst, p_ch, *len);
    } else
        throwInternalError("header compression failed");
}

#if (1)
#define AD8_HI(a,b) ((((a) &0xff) ^ (b)) << 8)
#define AD8_LO(a,b) (((a) >> 8) ^ (b))
#define AD16_HI(a,b) ((((a) &0xffff) ^ (b)) << 16)
#define AD16_LO(a,b) (((a) >> 16) ^ (b))

#define EXP_AD8(a,c) (AD8_HI(CPR_AD16((a)),(c)) | AD8_LO(CPR_AD16((a)),(c)))
#define EXP_AD16(a,b) (AD16_HI(a,b) | AD16_LO(a,b))
#define EXP_AD(a,b) (EXP_AD16(a,EXP_AD8(a, b)))
#endif

bool PackPs1::getBkupHeader(byte *p, byte *dst) {

    ps1_exe_chb_t *src = (ps1_exe_chb_t *) p;

    if (src && src->len <= SZ_IH_BKUP && dst) {
#if !(WITH_ZLIB)
        if (src->id == BK_ID_DEFLATE)
            throwInternalError("M_DEFLATE header decompression failed");
#endif
        if (src->id == BK_ID_NRV || src->id == BK_ID_DEFLATE) {
            MemBuffer dec_hb(MemBuffer::getSizeForDecompression(SZ_IH_BKUP));
            unsigned M_ID = src->id == BK_ID_DEFLATE ? M_DEFLATE : M_NRV2E_8;
            unsigned sz_hb = SZ_IH_BKUP;

            int r = upx_decompress((const byte *) &src->ih_bkup, src->len, dec_hb, &sz_hb,
                                   M_ID, nullptr);
            if (r == UPX_E_OUT_OF_MEMORY)
                throwOutOfMemoryException();
            if (r != UPX_E_OK || sz_hb != SZ_IH_BKUP)
                throwInternalError("header decompression failed");

            const ps1_exe_hb_t *p_ih = (const ps1_exe_hb_t *)&ih.epc;
            ps1_exe_hb_t *p_oh = (ps1_exe_hb_t *)dec_hb.getVoidPtr();
#if 1
            /* save only diff of orig and new header */
            for (int i = (SZ_IH_BKUP / EL_IH_BKUP) - 1 /*, c = 0*/; i >= 0; i--)
                p_oh->ih_bkup[i] ^= p_ih->ih_bkup[i];
#endif
#if 0
            unsigned ad = upx_adler32(dec_hb, SZ_IH_BKUP);
            unsigned ac = src->ih_csum;
            if (ad != EXP_AD16(ad,EXP_AD8(ad, ch)))
                if (src->ih_csum != AD8(upx_adler32(dec_hb, SZ_IH_BKUP)))
#endif
            unsigned ad = upx_adler32(dec_hb, SZ_IH_BKUP);
            unsigned ac = EXP_AD(ad,src->ih_csum);
            if (ac != ad)
                throwInternalError("backup header damaged");
            memcpy(dst, dec_hb, SZ_IH_BKUP);
        }
    } else
        return false;
    return true;
}

bool PackPs1::checkFileHeader() {
    if (fdata_size != ih.tx_len || (ih.tx_len & 3)) {
        if (!opt->force)
            throwCantPack("file size entry damaged (try --force)");
        else {
            opt->info_mode += !opt->info_mode ? 1 : 0;
            infoWarning("fixing damaged header, keeping backup file");
            opt->backup = 1;
            ih.tx_len = fdata_size;
        }
    }
    if (!opt->force && (ih.da_ptr != 0 || ih.da_len != 0 || ih.bs_ptr != 0 || ih.bs_len != 0)) {
        infoWarning("unsupported header field entry");
        return false;
    }
    if (ih.is_ptr < (EXE_BS | (PS_RAM_SIZE - PS_STACK_SIZE))) {
        if (!opt->force)
            return false;
        else
            infoWarning("%s: stack pointer offset low", fi->getName());
    }
    return true;
}

/*************************************************************************
//
**************************************************************************/

tribool PackPs1::canPack() {
    byte buf[PS_HDR_SIZE - sizeof(ps1_exe_t)];

    if (!readFileHeader())
        return false;

    fi->readx(buf, sizeof(buf));
    checkAlreadyPacked(buf, sizeof(buf));

    for (size_t i = 0; i < sizeof(buf); i++)
        if (buf[i] != 0) {
            if (!opt->force)
                throwCantPack("unknown data in header (try --force)");
            else {
                opt->info_mode += !opt->info_mode ? 1 : 0;
                infoWarning("clearing header, keeping backup file");
                opt->backup = 1;
                break;
            }
        }
    if (!checkFileHeader())
        throwCantPack("unsupported header flags (try --force)");
    if (file_size < PS_MIN_SIZE)
        throwCantPack("file is too small");
    if (!opt->force && file_size_u > PS_MAX_SIZE)
        throwCantPack("file is too big (try --force)");
    return true;
}

/*************************************************************************
//
**************************************************************************/

// cd-boot LZMA: false = the LZMA decoder runs uncompressed from the header,
// true = folded: NRV2B compressed in the header and unpacked to the stack
// (cdb.entry.lzma.fold, lzma_cpr) like the console loader
static constexpr bool CDB_LZMA_FOLD = false;

void PackPs1::buildLoader(const Filter *) {
    const char *method = nullptr;

    if (ph.method == M_NRV2B_8)
        method = isCon ? "nrv.start,nrv2b.small,8bit.sub,nrv.done" : "nrv.start,nrv2b.8bit,nrv.done";
    else if (ph.method == M_NRV2D_8)
        method = isCon ? "nrv.start,nrv2d.small,8bit.sub,nrv.done" : "nrv.start,nrv2d.8bit,nrv.done";
    else if (ph.method == M_NRV2E_8)
        method = isCon ? "nrv.start,nrv2e.small,8bit.sub,nrv.done" : "nrv.start,nrv2e.8bit,nrv.done";
    else if (ph.method == M_NRV2B_LE32)
        method = isCon ? "nrv.start,nrv2b.small,32bit.sub,nrv.done" : "nrv.start,nrv2b.32bit,nrv.done";
    else if (ph.method == M_NRV2D_LE32)
        method = isCon ? "nrv.start,nrv2d.small,32bit.sub,nrv.done" : "nrv.start,nrv2d.32bit,nrv.done";
    else if (ph.method == M_NRV2E_LE32)
        method = isCon ? "nrv.start,nrv2e.small,32bit.sub,nrv.done" : "nrv.start,nrv2e.32bit,nrv.done";
    else if (M_IS_LZMA(ph.method)) {
        // console (and cd-boot with CDB_LZMA_FOLD): the LZMA decoder (part 1)
        // is NRV2B compressed in the loader; else it runs from the header
        method = (isCon || CDB_LZMA_FOLD) ? "nrv2b.small,32bit.sub,nrv.done,lzma.prep" : "";
        is32Bit = true;
    } else
        throwInternalError("unknown compression method");

    unsigned sa_tmp = sa_cnt;

    if (!buildPart2) {
        if (ph.overlap_overhead > sa_cnt)
            sa_tmp += overlap = ALIGN_UP((ph.overlap_overhead - sa_cnt), 4u);
        else
            overlap = 0;
    }

    /* nrv cd-boot method doesn't use bss section */
    useBss = isCon || M_IS_LZMA(ph.method) ? foundBss : false;

    const char *szMemset = !sa_tmp ? "" : "mset.sc_cnt";
    const bool lzmaFold = M_IS_LZMA(ph.method) && (isCon || CDB_LZMA_FOLD);
    const char *szDecPtr = (!isCon && !lzmaFold) ?
                            ih.tx_ptr & 0xffff ? "cdb.dec.ptr" : "cdb.dec.ptr.hi" :
                            ih.tx_ptr & 0xffff ? "dec.ptr" : "dec.ptr.hi";

    const char *conStart = !useBss ? "con.start" : "bss.con.start";
    const char *conExit  = !useBss ? "con.exit"  : "bss.exit";

    if (lzmaFold && !buildPart2) {
        initLoader(EM_MIPS_RS3_LE, stub_mipsel_r3000_ps1, sizeof(stub_mipsel_r3000_ps1));
        // LZMA_DEC10: hand compiled asm decoder
        addLoader("lzma.decode", "LZMA_DEC10", "lzma.init",
                  szMemset,
                  conExit, nullptr);
    } else {
        if (M_IS_LZMA(ph.method) && buildPart2) {
            sz_lcpr = MemBuffer::getSizeForCompression(sz_lunc);
            mb_cprLoader.dealloc();
            mb_cprLoader.alloc(sz_lcpr);
            unsigned M_ID = is32Bit ? M_NRV2B_LE32 : M_NRV2B_8;
            int r = upx_compress(getLoader(), sz_lunc, mb_cprLoader, &sz_lcpr, nullptr, M_ID, 10,
                                 nullptr, nullptr);
            if (r != UPX_E_OK || sz_lcpr >= sz_lunc)
                throwInternalError("loader compression failed");
            initLoader(EM_MIPS_RS3_LE, stub_mipsel_r3000_ps1, sizeof(stub_mipsel_r3000_ps1),
                       isCon ? 0 : 1);
            linker->addSection("lzma.cpr_ldr", mb_cprLoader, sz_lcpr, 0);
        } else if (M_IS_LZMA(ph.method)) // cd-boot: short IDENTSTR, header space
            initLoader(EM_MIPS_RS3_LE, stub_mipsel_r3000_ps1, sizeof(stub_mipsel_r3000_ps1), 1);
        else
            initLoader(EM_MIPS_RS3_LE, stub_mipsel_r3000_ps1, sizeof(stub_mipsel_r3000_ps1));

        pad_code = ALIGN_UP_GAP((ph.c_len + (isCon ? sz_lcpr : 0)), 4u);
        assert(pad_code < 4);
        static const byte pad_buffer[4] = {0, 0, 0, 0};
        linker->addSection("pad.code", pad_buffer, pad_code, 0);

        if (isCon) {
            if (M_IS_LZMA(ph.method)) {
                addLoader(conStart, method, szDecPtr, "entry.marker,pad.code,lzma.cpr_ldr", nullptr);
            } else {
                addLoader(conStart, "con.mcpy", ph.c_len & 3 ? "con.padcd" : "",
                          szDecPtr, "entry.marker", method, szMemset, conExit, "pad.code", nullptr);
            }
        }
        else
        {
            if (lzmaFold) {
                addLoader(!useBss ? "cdb.start.lzma" : "bss.cdb.start.lzma", "pad.code", "entry.marker",
                          !useBss ? "cdb.entry.lzma.fold" : "bss.cdb.entry.lzma.fold", method, "cdb.lzma.cpr",
                          szDecPtr, "lzma.cpr_ldr", nullptr);
            } else if (M_IS_LZMA(ph.method)) {
                addLoader(!useBss ? "cdb.start.lzma" : "bss.cdb.start.lzma", "pad.code", "entry.marker",
                          !useBss ? "cdb.entry.lzma" : "bss.cdb.entry.lzma", "cdb.lzma.cpr", szDecPtr,
                          nullptr);
                addLoader("lzma.init", szMemset, conExit, "lzma.decode", "LZMA_DEC10", nullptr);
            } else {
                assert(useBss != true);
                addLoader("cdb.start,pad.code,entry.marker,cdb.entry", szDecPtr, method, szMemset, "cdb.exit",
                          nullptr);
            }
        }
        addLoader("UPX1HEAD", "IDENTSTR", nullptr);
    }
}

#define OPTYPE(x) (((x) >> 13) & 0x7)
#define OPCODE(x) (((x) >> 10) & 0x7)
#define REG1(x) (((x) >> 5) & 0x1f)
#define REG2(x) ((x) &0x1f)

#define MIPS_IMM(a, b) ((((a) - (((b) &0x8000) >> 15)) << 16) | (b))

// Type
#define REGIMM 1
#define STORE 5
// Op
#define LUI 7
#define ADDIU 1
#define SW 3

#define IS_LUI(a) ((OPTYPE(a) == REGIMM && OPCODE(a) == LUI))
#define IS_ADDIU(a) ((OPTYPE(a) == REGIMM && OPCODE(a) == ADDIU))
#define IS_SW_ZERO(a) ((OPTYPE(a) == STORE && OPCODE(a) == SW) && REG2(a) == 0)

#define BSS_CHK_LIMIT (18)

bool PackPs1::findBssSection() {
    byte reg = 0;
    const LE32 *const p1 = ACC_CCAST(const LE32 *, ibuf + (ih.epc - ih.tx_ptr));

    if ((ih.epc - ih.tx_ptr + (BSS_CHK_LIMIT * 4) + sizeof(bss_nfo)) > fdata_size)
        return false;

    int i = BSS_CHK_LIMIT;

    // check 18 opcodes for sw zero,0(x)
    for (; i >= 0; i--) {
        upx_uint16_t op = p1[i] >> 16;
        if (IS_SW_ZERO(op)) {
            // found! get reg (x) for bss_start
            reg = REG1(op);
            break;
        }
    }

    for (; i >= 0; i--)
    {
        const bss_nfo * const p = ACC_CCAST(const bss_nfo *, &p1[i]);
        upx_uint16_t op1 = p->op1, op2 = p->op2;

        // check for la (x),bss_start
        if ((IS_LUI(op1) && REG2(op1) == reg) && (IS_ADDIU(op2) && REG1(op2) == reg))
        {
            op1 = p->op3, op2 = p->op4;

            // check for la (y),bss_end
            if (IS_LUI(op1) && IS_ADDIU(op2))
            {
                // bss section info found!
                bss_start = MIPS_IMM(p->hi1, p->lo1);
                bss_end = MIPS_IMM(p->hi2, p->lo2);
                break;
            }
        }
    }

    if (0 < ALIGN_DOWN(bss_end - bss_start, 4u))
    {
        unsigned wkmem_sz = M_IS_LZMA(ph.method) ? 32768 : 800;
        unsigned end_offs = ih.tx_ptr + fdata_size + overlap;
        if (bss_end > (end_offs + wkmem_sz))
            return true;
    }
    return false;
}

/*************************************************************************
//
**************************************************************************/

void PackPs1::pack(OutputFile *fo) {
    ibuf.alloc(fdata_size);
    obuf.allocForCompression(fdata_size);
    const byte *p_scan = ibuf + fdata_size;

    // read file
    fi->seek(PS_HDR_SIZE, SEEK_SET);
    fi->readx(ibuf, fdata_size);

    // scan EOF for 2048 bytes sector alignment
    // the removed space will secure in-place decompression
    while (!(*--p_scan)) { if (sa_cnt++ >= fdata_size - 32) break; }
    sa_cnt = ALIGN_DOWN(sa_cnt, 4u);

    foundBss = findBssSection();
    // prepare packheader
    ph.u_len = (fdata_size - sa_cnt);
    ph.filter = 0;
    Filter ft(ph.level);

    // compress (max_match = 65535)
    upx_compress_config_t cconf;
    cconf.reset();
    cconf.conf_ucl.max_match = 65535;
    cconf.conf_lzma.max_num_probs = 1846 + (768 << 4); // ushort: ~28 KiB stack
    if (ph.level == 10 && (M_IS_LZMA(ph.method) || opt->all_methods_use_lzma == 1)) {
        // --best: lc=0 lp=2 is better for mips code and needs less stack, lc=3 lp=0
        // is better for sound and graphics: try both. --crp-lzma-lc/lp override this.
        static const byte lclp[2][2] = {{3, 0}, {0, 2}};
        unsigned best_len = 0;
        upx_compress_config_t best_conf = cconf;
        for (const byte *p : lclp) {
            unsigned c_len = obuf.getSize();
            cconf.conf_lzma.lit_context_bits = p[0];
            cconf.conf_lzma.lit_pos_bits = p[1];
            int r = upx_compress(ibuf, ph.u_len, obuf, &c_len, nullptr, M_LZMA, ph.level, &cconf,
                                 nullptr);
            if (r == UPX_E_OK && (best_len == 0 || c_len < best_len)) {
                best_len = c_len;
                best_conf = cconf;
            }
        }
        cconf = best_conf;
    }
    compressWithFilters(&ft, sa_cnt, &cconf);

    if (overlap) {
        if (!opt->force)
        {
            infoWarning("not in-place decompressible");
            throwCantPack("packed data overlap (try --force)");
        }
        opt->info_mode += !opt->info_mode ? 1 : 0;
        infoWarning("overlap - relocating load address (+%d bytes)", overlap);
    }

/*
    if (bss_start && bss_end && !foundBss)
        infoWarning("%s: .bss section too small - use stack", fi->getName());
*/

    if (M_IS_LZMA(ph.method) && !isCon && !CDB_LZMA_FOLD) {
        defineDecompressorSymbols(); // single loader, the decoder runs from the header
    } else if (M_IS_LZMA(ph.method)) {
        sz_lunc = getLoaderSize();

        unsigned lzma_init = 0u - (sz_lunc - linker->getSymbolOffset("lzma.init"));
        defineDecompressorSymbols();
        linker->defineSymbol("entry", ih.epc);
        relocateLoader();

        buildPart2 = true;
        buildLoader(&ft);

        linker->defineSymbol("lzma_init_off", lzma_init);
    }

    memcpy(&oh, &ih, sizeof(ih));

    const int lsize = getLoaderSize();

    unsigned filelen = ALIGN_UP(ih.tx_len, 4u);
    const unsigned dec_addr = ih.tx_ptr;
    const unsigned cpr_addr = (dec_addr + filelen + overlap) - ph.c_len;
    const int h_len = lsize - getLoaderSectionStart("UPX1HEAD");
    int d_len = 0;
    int e_len = 0;

    if (isCon) {
        e_len = lsize - h_len;
        d_len = e_len - getLoaderSectionStart("entry.marker");
    } else {
        d_len = (lsize - h_len) - getLoaderSectionStart("entry.marker");
        e_len = (lsize - d_len) - h_len;
    }
    const int ldr_sz = M_IS_LZMA(ph.method) ? sz_lunc + 16 : (d_len - pad_code);

    linker->defineSymbol("entry", ih.epc);
    //linker->defineSymbol("sa_cnt", sa_cnt);
    linker->defineSymbol("unc_addr", dec_addr);
    linker->defineSymbol("ldr_sz", ldr_sz);
    //linker->defineSymbol("nldr_sz", (0u - ldr_sz));

    if (useBss) {
        unsigned wrkmem = bss_end - ldr_sz;
        // LZMA: the stub reserves the work memory itself (lzma.init)
        linker->defineSymbol("wrkmem", wrkmem - (M_IS_LZMA(ph.method) ? 160 : 16));
    }

    unsigned sec_pad = 0, sz_cbh = 0;
    const unsigned entry = cpr_addr - e_len;
    oh.epc = oh.tx_ptr = entry;
    oh.tx_len = ph.c_len + e_len;

    if (!opt->ps1_exe.no_align || !isCon)
    {
        sec_pad = oh.tx_len;
        oh.tx_len = ALIGN_UP(oh.tx_len, CD_SEC + 0u);
        sec_pad = oh.tx_len - sec_pad;
        oh.tx_ptr -= sec_pad;
    }

    if (ih.is_ptr < (EXE_BS | (PS_RAM_SIZE - PS_STACK_SIZE)))
        oh.is_ptr = (EXE_BS | (PS_RAM_SIZE - 16));

    if (ih.da_ptr != 0 || ih.da_len != 0 || ih.bs_ptr != 0 || ih.bs_len != 0)
        oh.da_ptr = oh.da_len = oh.bs_ptr = oh.bs_len = 0;

    putBkupHeader((byte *) &hb, &sz_cbh, fo);

    if (isCon) {
        linker->defineSymbol("PAD", pad_code);
        if (M_IS_LZMA(ph.method))
            linker->defineSymbol("pdcrt", (entry + getLoaderSectionStart("lzma.cpr_ldr")));
        else
            linker->defineSymbol("pdcrt", (entry + getLoaderSectionStart("nrv.start")));
    } else {
        linker->defineSymbol("hdr_ofs", FIX_HDR_OFS);
        linker->defineSymbol("cpr_addr", cpr_addr);
        if (M_IS_LZMA(ph.method) && CDB_LZMA_FOLD)
            linker->defineSymbol("lzma_cpr", getLoaderSectionStart("lzma.cpr_ldr") -
                                             getLoaderSectionStart("entry.marker"));
    }

    if (isCon || (M_IS_LZMA(ph.method) && CDB_LZMA_FOLD)) { // the .small NRV decoders
        linker->defineSymbol("gb_e", linker->getSymbolOffset(is32Bit ? "gb32_e" : "gb8_e"));
    }

    relocateLoader();
    // linker->dumpSymbols();
    MemBuffer loader(lsize);
    assert(lsize == getLoaderSize());
    memcpy(loader, getLoader(), lsize);
    patchPackHeader(loader, lsize);
    // cd-boot: the BIOS reads only the 2048 bytes header, sec_pad is not there
    if (!isCon && ((HD_CODE_OFS + d_len + h_len) > PS_HDR_SIZE))
        throwInternalError("--boot-only loader > 2048 bytes");
    // ps1_exe_t structure
    fo->write(&oh, sizeof(oh));
    fo->write(&hb, sz_cbh);
    // decompressor
    fo->write(loader + e_len, isCon ? h_len : (d_len + h_len));

    ibuf.clear(0, fdata_size);
    byte *pad_data = ibuf;

    // header size is 2048 bytes + sector alignment
    fo->write(pad_data, (sec_pad + PS_HDR_SIZE) - fo->getBytesWritten());
    // entry
    fo->write(loader, e_len);
    // compressed body
    fo->write(obuf, ph.c_len);

    verifyOverlappingDecompression();
    if (!checkFinalCompressionRatio(fo))
        throwNotCompressible();

    if (opt->debug.debug_level) {
        const int hdr_used = (int) (HD_CODE_OFS + (isCon ? h_len : (d_len + h_len)));
        printf("%-13s: hdr space used: %8d bytes\n", getName(), hdr_used);
        printf("%-13s: hdr/body gap  : %8d bytes\n", getName(),
               (int) (sec_pad + PS_HDR_SIZE) - hdr_used);
        printf("%-13s: uncompressed  : %8d bytes\n", getName(), (int) ph.u_len);
        printf("%-13s: compressed    : %8d bytes\n", getName(), (int) ph.c_len);
        printf("%-13s: decompressor  : %8d bytes\n", getName(), (int) lsize - h_len - pad_code);
        printf("%-13s: header comp   : %8d bytes\n", getName(), (int) sz_cbh);
        printf("%-13s: 0s @eof IF    : %8d bytes\n", getName(), (int) sa_cnt);
        printf("%-13s: overlap       : %8d bytes\n", getName(), (int) overlap);
        printf("%-13s: load address  : %08X bytes\n", getName(), (unsigned) oh.tx_ptr);
        printf("%-13s: code entry    : %08X bytes\n", getName(), (unsigned) oh.epc);
        printf("%-13s: bbs start     : %08X bytes\n", getName(), (unsigned) bss_start);
        printf("%-13s: bbs end       : %08X bytes\n", getName(), (unsigned) bss_end);
        printf("%-13s: eof in mem IF : %08X bytes\n", getName(), (unsigned) ih.tx_ptr + ih.tx_len);
        printf("%-13s: eof in mem OF : %08X bytes\n", getName(), (unsigned) oh.tx_ptr + oh.tx_len);
        byte i = 0;
        if (isCon) {
            if (foundBss)
                i = 1;
        } else {
            i = 2;
            if (M_IS_LZMA(ph.method))
                i = !foundBss ? 3 : 4;
        }
        const char *const loader_method[] = {"con/stack", "con/bss", "cdb", "cdb/stack", "cdb/bss"};
        char method_name[32 + 1];
        set_method_name(method_name, sizeof(method_name), ph.method, ph.level);
        printf("%-13s: methods       : %s, %s\n", getName(), method_name, loader_method[i]);
    }
}

/*************************************************************************
//
**************************************************************************/

tribool PackPs1::canUnpack() {
    if (!readFileHeader())
        return false;
    if (!readPackHeader(CD_SEC))
        return false;
    // check header as set by packer
    if (!readBkupHeader() || ph.c_len >= fdata_size)
        throwCantUnpack("header damaged");
    // generic check
    if (!checkFileHeader())
        throwCantUnpack("unsupported header flags");
    return true;
}

/*************************************************************************
//
**************************************************************************/

void PackPs1::unpack(OutputFile *fo) {
    // restore orig exec hdr
    memcpy(&oh, &ih, sizeof(ih));
    memcpy((void *) &oh.epc, &hb, SZ_IH_BKUP);

    // check for removed sector alignment
    assert(oh.tx_len >= ph.u_len);
    const unsigned pad = oh.tx_len - ph.u_len;

    ibuf.alloc(fdata_size > PS_HDR_SIZE ? fdata_size : PS_HDR_SIZE);
    obuf.allocForDecompression(ph.u_len, pad);

    fi->seek(PS_HDR_SIZE, SEEK_SET);
    fi->readx(ibuf, fdata_size);

    // decompress
    decompress(ibuf + (fdata_size - ph.c_len), obuf);

    // write decompressed file
    if (fo) {
        // write header
        fo->write(&oh, sizeof(oh));
        // align the ps exe header (mode 2 sector data size)
        ibuf.clear();
        fo->write(ibuf, PS_HDR_SIZE - fo->getBytesWritten());
        // write uncompressed data + pad
        obuf.clear(ph.u_len, pad);
        fo->write(obuf, ph.u_len + pad);
    }
}

/* vim:set ts=4 sw=4 et: */
