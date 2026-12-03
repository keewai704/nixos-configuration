import torch
import torch.nn.functional as F
import triton
import triton.language as tl
from torch.nn.functional import ScalingType, SwizzleType

FP4_MAX = 6.0
FP8_MAX = 448.0
GROUP = 16
GROUPS_PER_PROGRAM = 8
SCALES = [ScalingType.BlockWise1x16, ScalingType.TensorWise]
SWIZZLES = [SwizzleType.SWIZZLE_32_4_4, SwizzleType.NO_SWIZZLE]


def _padded_scale_count(rows, cols):
    return -(-rows // 128) * 128 * (-(-cols // 4) * 4)


def _swizzle(scales):
    rows, cols = scales.shape
    row_blocks, col_blocks = -(-rows // 128), -(-cols // 4)
    padded = torch.zeros(
        (row_blocks * 128, col_blocks * 4), dtype=torch.uint8, device=scales.device
    )
    padded[:rows, :cols] = scales.view(torch.uint8)
    blocks = padded.view(row_blocks, 128, col_blocks, 4).permute(0, 2, 1, 3)
    swizzled = blocks.reshape(-1, 4, 32, 4).transpose(1, 2).reshape(-1)
    return swizzled.contiguous().view(torch.float8_e4m3fn)


def _encode(values):
    magnitude = values.abs()
    code = (
        (magnitude > 0.25).to(torch.uint8)
        + (magnitude >= 0.75)
        + (magnitude > 1.25)
        + (magnitude >= 1.75)
        + (magnitude > 2.5)
        + (magnitude >= 3.5)
        + (magnitude > 5.0)
    )
    return code | ((values < 0).to(torch.uint8) << 3)


LEVELS = (0.0, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0)
SEARCH = (1.0, 0.95, 0.9, 0.85, 0.8, 0.75, 0.7)


def _decode(codes):
    table = torch.tensor(LEVELS, device=codes.device)
    values = table[(codes & 7).long()]
    return torch.where((codes & 8) > 0, -values, values)


class Weight:
    def __init__(self, data, scales, global_scale, shape):
        self.data = data
        self.scales = scales
        self.global_scale = global_scale
        self.shape = shape

    def nbytes(self):
        return sum(
            t.numel() * t.element_size()
            for t in (self.data, self.scales, self.global_scale)
        )


def _quantize_groups(groups, global_scale, factor):
    block = (groups.abs().amax(-1) * factor / FP4_MAX / global_scale).clamp(max=FP8_MAX)
    block = block.to(torch.float8_e4m3fn)
    divisor = block.float().unsqueeze(-1) * global_scale
    scaled = torch.where(
        divisor > 0, groups / divisor.clamp(min=1e-30), torch.zeros_like(groups)
    )
    codes = _encode(scaled.clamp(-FP4_MAX, FP4_MAX))
    return block, codes, divisor


def quantize_weight(weight):
    rows, cols = weight.shape
    values = weight.float()
    global_scale = (values.abs().amax() / (FP4_MAX * FP8_MAX)).clamp(min=1e-12)
    groups = values.view(rows, cols // GROUP, GROUP)
    block, codes, divisor = _quantize_groups(groups, global_scale, SEARCH[0])
    error = ((_decode(codes) * divisor - groups) ** 2).sum(-1)
    for factor in SEARCH[1:]:
        candidate, candidate_codes, candidate_divisor = _quantize_groups(
            groups, global_scale, factor
        )
        candidate_error = (
            (_decode(candidate_codes) * candidate_divisor - groups) ** 2
        ).sum(-1)
        better = candidate_error < error
        block = torch.where(better, candidate, block)
        codes = torch.where(better.unsqueeze(-1), candidate_codes, codes)
        error = torch.minimum(error, candidate_error)
        del candidate, candidate_codes, candidate_divisor, candidate_error
    codes = codes.view(rows, cols)
    del values, groups, divisor
    packed = (codes[:, 1::2] << 4) | codes[:, ::2]
    return Weight(
        packed.contiguous().view(torch.float4_e2m1fn_x2),
        _swizzle(block),
        global_scale.reshape(1).float(),
        (rows, cols),
    )


@triton.jit
def _quantize_rows(
    x,
    amax,
    out,
    scales,
    cols: tl.constexpr,
    col_blocks: tl.constexpr,
    groups: tl.constexpr,
):
    row = tl.program_id(0).to(tl.int64)
    group_ids = tl.program_id(1) * groups + tl.arange(0, groups)
    offsets = group_ids[:, None] * 16 + tl.arange(0, 16)[None, :]
    values = tl.load(x + row * cols + offsets).to(tl.float32)
    global_scale = tl.maximum(tl.load(amax) / (6.0 * 448.0), 1e-12)
    block = tl.minimum(tl.max(tl.abs(values), axis=1) / 6.0 / global_scale, 448.0)
    block = block.to(tl.float8e4nv)
    divisor = block.to(tl.float32)[:, None] * global_scale
    scaled = tl.where(divisor > 0, values / tl.maximum(divisor, 1e-30), 0.0)
    magnitude = tl.abs(scaled)
    code = (
        (magnitude > 0.25).to(tl.int32)
        + (magnitude >= 0.75).to(tl.int32)
        + (magnitude > 1.25).to(tl.int32)
        + (magnitude >= 1.75).to(tl.int32)
        + (magnitude > 2.5).to(tl.int32)
        + (magnitude >= 3.5).to(tl.int32)
        + (magnitude > 5.0).to(tl.int32)
    )
    code = code | ((scaled < 0).to(tl.int32) << 3)
    low, high = tl.split(tl.reshape(code, (groups, 8, 2)))
    packed = (low | (high << 4)).to(tl.uint8)
    byte_offsets = group_ids[:, None] * 8 + tl.arange(0, 8)[None, :]
    tl.store(out + row * (cols // 2) + byte_offsets, packed)
    swizzled = (
        ((row // 128) * col_blocks + group_ids // 4) * 512
        + (row % 32) * 16
        + ((row % 128) // 32) * 4
        + group_ids % 4
    )
    tl.store(scales + swizzled, block)


def quantize_activation(x):
    rows, cols = x.shape
    groups = cols // GROUP
    amax = torch.linalg.vector_norm(x, float("inf"), dtype=torch.float32).reshape(1)
    out = torch.empty((rows, cols // 2), dtype=torch.uint8, device=x.device)
    scales = torch.empty(
        _padded_scale_count(rows, groups), dtype=torch.float8_e4m3fn, device=x.device
    )
    _quantize_rows[(rows, groups // GROUPS_PER_PROGRAM)](
        x,
        amax,
        out,
        scales,
        cols=cols,
        col_blocks=-(-groups // 4),
        groups=GROUPS_PER_PROGRAM,
        num_warps=1,
    )
    return out.view(torch.float4_e2m1fn_x2), scales, amax / (FP4_MAX * FP8_MAX)


def linear(x, weight):
    shape = x.shape
    rows = x.reshape(-1, shape[-1])
    if not rows.is_contiguous():
        rows = rows.contiguous()
    data, scales, global_scale = quantize_activation(rows)
    out = F.scaled_mm(
        data,
        weight.data.t(),
        [scales, global_scale],
        SCALES,
        [weight.scales, weight.global_scale],
        SCALES,
        swizzle_a=SWIZZLES,
        swizzle_b=SWIZZLES,
        output_dtype=torch.bfloat16,
    )
    return out.view(*shape[:-1], weight.shape[0])
