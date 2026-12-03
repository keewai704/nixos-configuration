import hashlib
from pathlib import Path

import cutlass
from cutlass import cute
from cutlass.experimental import primitives as prims
from sash.kernels import sm120_fmha
from sash.kernels import sm120_fmha_prefill_fp8_tma as base

QK_GROUP = 4
TAG = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:12]


@cute.jit
def mma_f16(
    a0: cutlass.Int32,
    a1: cutlass.Int32,
    a2: cutlass.Int32,
    a3: cutlass.Int32,
    b0: cutlass.Int32,
    b1: cutlass.Int32,
    c0: cutlass.Int32,
    c1: cutlass.Int32,
) -> tuple[cutlass.Int32, cutlass.Int32]:
    return cute.arch.inline_ptx(
        "mma.sync.aligned.m16n8k32.row.col.f16.e4m3.e4m3.f16"
        " {$0,$1}, {$2,$3,$4,$5}, {$6,$7}, {$8,$9};",
        write_only_types=[cutlass.Int32, cutlass.Int32],
        read_only_args=[a0, a1, a2, a3, b0, b1, c0, c1],
    )


@cute.jit
def zero_f16x2() -> cutlass.Int32:
    return cute.arch.inline_ptx(
        "mov.b32 $0, 0;",
        write_only_types=[cutlass.Int32],
        read_only_args=[],
    )


@cute.jit
def unpack_f16x2(packed: cutlass.Int32) -> tuple[cutlass.Float32, cutlass.Float32]:
    return cute.arch.inline_ptx(
        "{\n"
        "  .reg .b16 lo;\n"
        "  .reg .b16 hi;\n"
        "  mov.b32 {lo, hi}, $2;\n"
        "  cvt.f32.f16 $0, lo;\n"
        "  cvt.f32.f16 $1, hi;\n"
        "}",
        write_only_types=[cutlass.Float32, cutlass.Float32],
        read_only_args=[packed],
    )


Base = base.SM120FusedMultiHeadAttentionFP8ForwardTMA


class F16AccumulateFMHA(Base):
    @cute.jit
    def mma_qk(self, basic_params, mma_params, q_regs, sK):
        s_regs = cutlass.Array(cutlass.Float32, self.qk_k_frags * 4, alignment=16)
        for i in cutlass.range_constexpr(self.qk_k_frags * 4):
            s_regs[i] = cutlass.Float32(0.0)
        partial = cutlass.Array(cutlass.Int32, self.qk_k_frags * 2, alignment=16)
        for i in cutlass.range_constexpr(self.qk_k_frags * 2):
            partial[i] = zero_f16x2()

        k_row_in_frag_pair = (basic_params.lane_div8 // 2) * 8 + basic_params.lane_mod8
        k_col_in_frag_pair = (basic_params.lane_div8 % 2) * 16

        def load_k_fragments(dst, d_offset: cutlass.Constexpr[int]):
            for k_pair in cutlass.range_constexpr(self.qk_k_frags // 2):
                k_row = k_pair * 16 + k_row_in_frag_pair
                k_col = d_offset + k_col_in_frag_pair
                k_chunk = k_col // self.tma_copy_head_per_iter
                k_col_in_chunk = k_col % self.tma_copy_head_per_iter
                sK_ptr = (
                    sK
                    + k_chunk * self.tma_copy_elems_per_iter
                    + k_row * self.tma_copy_head_per_iter
                    + self._get_swizzled_col(k_row, k_col_in_chunk)
                )
                k_vec = prims.ldmatrix(sK_ptr, 4, prims.MMALayout.ROW)
                dst[k_pair * 2] = k_vec[0:2]
                dst[k_pair * 2 + 1] = k_vec[2:4]

        k_cur = [None] * self.qk_k_frags
        load_k_fragments(k_cur, 0)

        for d_frag in cutlass.range_constexpr(self.qk_d_frags):
            d_next = ((d_frag + 1) % self.qk_d_frags) * self.MMA_TILER[2]
            k_next = [None] * self.qk_k_frags
            load_k_fragments(k_next, d_next)
            q_off = d_frag * 4
            for k_frag in cutlass.range_constexpr(self.qk_k_frags):
                p_off = k_frag * 2
                partial[p_off], partial[p_off + 1] = mma_f16(
                    q_regs[q_off + 0],
                    q_regs[q_off + 1],
                    q_regs[q_off + 2],
                    q_regs[q_off + 3],
                    k_cur[k_frag][0],
                    k_cur[k_frag][1],
                    partial[p_off],
                    partial[p_off + 1],
                )
            if cutlass.const_expr(
                (d_frag + 1) % QK_GROUP == 0 or d_frag + 1 == self.qk_d_frags
            ):
                for k_frag in cutlass.range_constexpr(self.qk_k_frags):
                    for half in cutlass.range_constexpr(2):
                        lo, hi = unpack_f16x2(partial[k_frag * 2 + half])
                        s_off = k_frag * 4 + half * 2
                        s_regs[s_off] = s_regs[s_off] + lo
                        s_regs[s_off + 1] = s_regs[s_off + 1] + hi
                        partial[k_frag * 2 + half] = zero_f16x2()
            k_cur = k_next

        return s_regs


_load_or_compile_kernel = sm120_fmha._load_or_compile_kernel


def _tagged_load(kernel_name, device, compile_fn):
    return _load_or_compile_kernel(f"{kernel_name}_f16acc_{TAG}", device, compile_fn)


def install():
    base.SM120FusedMultiHeadAttentionFP8ForwardTMA = F16AccumulateFMHA
    sm120_fmha._load_or_compile_kernel = _tagged_load
