import torch
import triton
import triton.language as tl
from sash import engine
from sash.kernels import sm120_fmha

PAGE = 128
HEAD = 128
K_GAIN = 4.0
V_GAIN = 8.0


@triton.jit
def _biased_halves(qkv, bias, row_base, bias_base, d1, d2, m):
    lo = tl.load(qkv + row_base + d1, mask=m, other=0.0).to(tl.float32)
    lo += tl.load(bias + bias_base + d1, mask=m, other=0.0).to(tl.float32)
    hi = tl.load(qkv + row_base + d2, mask=m, other=0.0).to(tl.float32)
    hi += tl.load(bias + bias_base + d2, mask=m, other=0.0).to(tl.float32)
    return lo.to(tl.bfloat16).to(tl.float32), hi.to(tl.bfloat16).to(tl.float32)


@triton.jit
def _qkv_rope_fp8(
    qkv,
    bias,
    cos,
    sin,
    q_out,
    k_pool,
    v_pool,
    stride_qkv,
    stride_cos,
    H: tl.constexpr,
    HD: tl.constexpr,
    HALF: tl.constexpr,
    BLOCK: tl.constexpr,
    PAGE: tl.constexpr,
    HEAD: tl.constexpr,
    K_GAIN: tl.constexpr,
    V_GAIN: tl.constexpr,
):
    row = tl.program_id(0).to(tl.int64)
    h = tl.program_id(1)
    d1 = tl.arange(0, BLOCK)
    m = d1 < HALF
    d2 = HALF + d1
    base = row * stride_qkv + h * HD
    c = tl.load(cos + row * stride_cos + d1, mask=m, other=0.0).to(tl.float32)
    s = tl.load(sin + row * stride_cos + d1, mask=m, other=0.0).to(tl.float32)

    q1, q2 = _biased_halves(qkv, bias, base, h * HD, d1, d2, m)
    q_row = q_out + (row * H + h) * HEAD
    tl.store(q_row + d1, (q1 * c - q2 * s).to(tl.float8e4nv), mask=m)
    tl.store(q_row + d2, (q2 * c + q1 * s).to(tl.float8e4nv), mask=m)

    kv_row = ((row // PAGE) * H + h) * (PAGE * HEAD) + (row % PAGE) * HEAD
    k1, k2 = _biased_halves(qkv, bias, base + H * HD, h * HD + H * HD, d1, d2, m)
    tl.store(
        k_pool + kv_row + d1, ((k1 * c - k2 * s) * K_GAIN).to(tl.float8e4nv), mask=m
    )
    tl.store(
        k_pool + kv_row + d2, ((k2 * c + k1 * s) * K_GAIN).to(tl.float8e4nv), mask=m
    )

    v1, v2 = _biased_halves(
        qkv, bias, base + 2 * H * HD, h * HD + 2 * H * HD, d1, d2, m
    )
    tl.store(v_pool + kv_row + d1, (v1 * V_GAIN).to(tl.float8e4nv), mask=m)
    tl.store(v_pool + kv_row + d2, (v2 * V_GAIN).to(tl.float8e4nv), mask=m)


_workspaces = {}


def _workspace(n, heads, device):
    key = (n, heads, device)
    if key not in _workspaces:
        pages = -(-n // PAGE)
        fp8 = torch.float8_e4m3fn
        _workspaces[key] = (
            torch.zeros(n, heads, HEAD, dtype=fp8, device=device),
            torch.zeros(pages, heads, PAGE, HEAD, dtype=fp8, device=device),
            torch.zeros(pages, heads, PAGE, HEAD, dtype=fp8, device=device),
            torch.empty(n, heads, HEAD, dtype=torch.bfloat16, device=device),
            torch.arange(pages, dtype=torch.int32, device=device).unsqueeze(0),
            torch.tensor([n], dtype=torch.int32, device=device),
            torch.tensor([0, n], dtype=torch.int32, device=device),
        )
    return _workspaces[key]


def attention(qkv, bias, cos, sin, heads):
    n = qkv.shape[0]
    hd = qkv.shape[1] // (3 * heads)
    q, k_pool, v_pool, out, tables, lengths, offsets = _workspace(n, heads, qkv.device)
    _qkv_rope_fp8[(n, heads)](
        qkv,
        bias,
        cos,
        sin,
        q,
        k_pool,
        v_pool,
        qkv.stride(0),
        cos.stride(0),
        H=heads,
        HD=hd,
        HALF=hd // 2,
        BLOCK=triton.next_power_of_2(hd // 2),
        PAGE=PAGE,
        HEAD=HEAD,
        K_GAIN=K_GAIN,
        V_GAIN=V_GAIN,
        num_warps=2,
    )
    sm120_fmha.sm120_fmha_fp8_paged_prefill(
        q,
        k_pool,
        v_pool,
        out,
        block_tables=tables,
        seqlens_kv=lengths,
        cu_seqlens_q=offsets,
        is_causal=False,
        sm_scale=hd**-0.5 / K_GAIN,
        max_seqlen_q=n,
        v_scale=1 / V_GAIN,
    )
    return out[:, :, :hd].reshape(n, heads * hd)


def vit_block(x, vb, cos, sin, vit_w):
    h_fp8, sa = engine.fused_layer_norm_fp8_tensor(x, vb.n1w, vb.n1b)
    qkv_raw = engine.fp8_linear_tensor(h_fp8, sa, vb.qkv_fp8, vb.qkv_s)
    attn_fp8, sa2 = engine.fp8_quant_tensor(
        attention(qkv_raw, vb.qkv_b, cos, sin, vit_w.heads)
    )
    engine.fused_add_bias_(
        x, engine.fp8_linear_tensor(attn_fp8, sa2, vb.proj_fp8, vb.proj_s), vb.proj_b
    )
    h_fp8, sa = engine.fused_layer_norm_fp8_tensor(x, vb.n2w, vb.n2b)
    fc1_fp8, sa2 = engine.fused_bias_gelu_fp8q(
        engine.fp8_linear_tensor(h_fp8, sa, vb.fc1_fp8, vb.fc1_s),
        vb.fc1_b,
        pad_to=vb.fc2_fp8.shape[1],
    )
    engine.fused_add_bias_(
        x, engine.fp8_linear_tensor(fc1_fp8, sa2, vb.fc2_fp8, vb.fc2_s), vb.fc2_b
    )
    return x


def install():
    engine._vit_block = vit_block
